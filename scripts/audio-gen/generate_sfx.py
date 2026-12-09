#!/usr/bin/env python3
"""
Game sound effects with Stable Audio 3 Medium, several takes per sound.

Run it with the Python of a stable-audio-3 checkout (scripts/audio-gen/setup-sfx.ps1;
generate-sfx.ps1 finds it). The weights are gated on Hugging Face: accept the licence
on https://huggingface.co/stabilityai/stable-audio-3-medium (and on its autoencoder,
https://huggingface.co/stabilityai/SAME-L, if asked) and log in once (`hf auth login`).
Licence: Stability AI Community License (free under USD 1 M annual revenue,
commercial use needs a free registration; see docs/audio-licences.md).

  One sound, 4 takes (out/hit_1.wav .. out/hit_4.wav):
    generate_sfx.py --prompt "wooden crate hit, close, dry" --seconds 1.5 ^
        --seed 100 --takes 4 --output out/hit.wav

  A loop (crossfaded like the music):
    generate_sfx.py --prompt "crackling campfire" --seconds 8 --loop --output out/fire.wav

  Many sounds, model loaded once:
    generate_sfx.py --jobs jobs.jsonl
  Each line is a JSON list of this script's arguments for one sound. A failing job
  is reported and the rest go on; the exit code is 1 if any job failed.

Take n uses seed + n - 1, so any single take can be reproduced on its own.
One-shots are trimmed (leading and trailing silence) and faded out; every take is
levelled to -20 dBFS RMS (--level) with peaks at most -1 dBFS, so noisy
and tonal sounds play at a similar loudness.
"""
import argparse
import gc
import json
import math
import os
import sys
import time
import traceback

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import numpy as np  # noqa: E402
import torch  # noqa: E402

from audio_loop import apply_loop, find_loop_cut, save_wav, to_mono  # noqa: E402

MAX_SECONDS = 120.0         # Stable Audio 3's longest output
DEFAULT_NEGATIVE = ("music, melody, singing, speech, voice, talking, low quality, "
                    "distorted, clipping, muffled")


class ModelLoadError(Exception):
    """The model cannot be loaded: no job can run, so a batch stops."""


def _prefer_chunked_attention():
    """Without Triton (Windows) and Flash Attention (pre-Ampere GPUs), Medium's
    SAME-L decoder runs its sliding-window attention through un-compiled
    flex_attention, about 17 s for a 5 s take on an RTX 2080 Ti. stable-audio-3's
    own chunked SDPA fallback computes the same attention in under 1 s (45 s of
    audio in 1.3 s; differences are fp16 rounding), so use it when Triton is missing."""
    try:
        import triton  # noqa: F401
        return
    except ImportError:
        pass
    try:
        import stable_audio_3.models.transformer as t
        t.flex_attention_compiled = None
    except Exception:
        pass


class Models:
    """The Stable Audio 3 model, loaded on the first job and kept for the rest."""

    def __init__(self):
        self.model, self.name = None, None

    def get(self, name: str):
        if self.name != name:
            try:
                from stable_audio_3 import StableAudioModel
            except ImportError as e:
                raise ModelLoadError("stable_audio_3 is not importable: run this with the Python "
                                     "of a stable-audio-3 checkout (setup-sfx.ps1)") from e
            _prefer_chunked_attention()
            self.model = None
            gc.collect()
            if torch.cuda.is_available():
                torch.cuda.empty_cache()
            print(f"[model] loading {name} (downloads on first run) ...", flush=True)
            t0 = time.time()
            try:
                model = StableAudioModel.from_pretrained(
                    name, device="cuda" if torch.cuda.is_available() else "cpu")
            except Exception as e:
                raise ModelLoadError(f"{name} could not be loaded: {type(e).__name__}: {e}. "
                                     "Gated on Hugging Face: accept the licence on the model "
                                     "page and log in (hf auth login).") from e
            self.model, self.name = model, name
            print(f"  -> ready in {time.time() - t0:.0f}s", flush=True)
        return self.model


def build_parser():
    p = argparse.ArgumentParser(description="Stable Audio 3 sound effects: takes, loops, batches.")
    p.add_argument("--jobs", default=None, help="File with one JSON argument list per line")
    p.add_argument("--prompt", default=None)
    p.add_argument("--negative", default=DEFAULT_NEGATIVE, help="Negative prompt")
    p.add_argument("--output", default=None,
                   help="WAV path; with --takes > 1 the takes are <name>_1.wav, <name>_2.wav, ...")
    p.add_argument("--seconds", type=float, default=2.0, help="Length of each take (loop length for --loop)")
    p.add_argument("--seed", type=int, default=0, help="Seed of take 1; take n uses seed + n - 1")
    p.add_argument("--takes", type=int, default=1)
    p.add_argument("--loop", action="store_true", help="Make each take loop seamlessly")
    p.add_argument("--loop-crossfade", type=float, default=None,
                   help="Loop crossfade seconds (default: a quarter of --seconds, at most 3)")
    p.add_argument("--steps", type=int, default=8, help="Sampling steps (8 is the model's default)")
    p.add_argument("--guidance", type=float, default=1.0,
                   help="CFG scale (post-trained models ignore it and --negative)")
    p.add_argument("--model", default="medium",
                   help="stable_audio_3 model id (small-sfx renders fractional lengths as noise)")
    p.add_argument("--level", type=float, default=-20.0,
                   help="Target RMS in dBFS (peak stays at most -1 dBFS)")
    p.add_argument("--no-trim", action="store_true", help="Keep one-shots at their full length")
    return p


def take_paths(output: str, takes: int) -> list:
    if takes == 1:
        return [output]
    root, ext = os.path.splitext(output)
    return [f"{root}_{n}{ext or '.wav'}" for n in range(1, takes + 1)]


def trim_one_shot(audio: np.ndarray, sr: int) -> np.ndarray:
    """Cut leading/trailing silence (-50 dB below peak), keep 5 ms before the onset, fade out."""
    mono = np.abs(to_mono(audio))
    peak = float(mono.max()) if mono.size else 0.0
    if peak <= 0:
        return audio
    loud = np.nonzero(mono > peak * 10 ** (-50 / 20))[0]
    start = max(0, int(loud[0]) - int(0.005 * sr))
    end = min(len(audio), int(loud[-1]) + int(0.05 * sr))
    out = audio[start:end].copy()
    fade = min(len(out) // 4, int(0.03 * sr))
    if fade > 0:
        out[-fade:] *= np.linspace(1.0, 0.0, fade, dtype=np.float32)[:, None]
    return out


def to_level(audio: np.ndarray, rms_db: float, peak_db: float = -1.0) -> np.ndarray:
    """Scale to an RMS level (measured over the louder half of 50 ms blocks, so
    silence around a one-shot does not count), never letting the peak pass peak_db.
    Peak normalisation alone makes broadband noise (fire, steam) far louder than
    tonal sounds; matching RMS keeps the set at one perceived level."""
    if not audio.size:
        return audio
    peak = float(np.max(np.abs(audio)))
    if peak <= 0:
        return audio
    mono = to_mono(audio).astype(np.float64)
    block = max(1, int(len(mono) / max(1, len(mono) // 2205)))       # ~50 ms at 44.1 kHz
    n = len(mono) // block
    if n >= 2:
        e = np.sort((mono[: n * block].reshape(n, block) ** 2).mean(axis=1))[n // 2:]
        rms = float(np.sqrt(e.mean()))
    else:
        rms = float(np.sqrt((mono ** 2).mean()))
    gain = 10 ** (rms_db / 20) / rms if rms > 0 else np.inf
    gain = min(gain, 10 ** (peak_db / 20) / peak)
    return audio * gain


def run_job(args, models: Models) -> list:
    if not args.prompt or not args.output:
        sys.exit("--prompt and --output are required")
    if args.takes < 1:
        sys.exit("--takes must be at least 1")
    xfade_s = args.loop_crossfade if args.loop_crossfade is not None else min(3.0, args.seconds / 4)
    search_s = min(1.0, args.seconds / 8)
    # the model often fades or swells in over its first second; a loop built from
    # that stretch pumps on every cycle, so loops skip it
    lead_s = 1.0 if args.loop else 0.0
    # one-shots render at least 1 s and are trimmed to the sound afterwards; loops
    # render extra audio for the crossfade tail. Always a whole number of seconds:
    # Stable Audio 3 Small turns fractional durations (0.5, 1.2, 1.8 s ...) into
    # full-scale noise (measured: crest ~1.5 dB vs ~21 dB at 1, 2, 3, 4 s).
    need = lead_s + args.seconds + (xfade_s + search_s + 0.5) if args.loop else max(1.0, args.seconds)
    gen_s = float(math.ceil(need - 1e-6))
    if gen_s > MAX_SECONDS:
        sys.exit(f"{gen_s:.1f}s needed but the model makes at most {MAX_SECONDS:.0f}s")

    model = models.get(args.model)
    print(f"[sfx] {args.takes} take(s) x {gen_s:.1f}s, seed {args.seed}: {args.prompt}", flush=True)
    t0 = time.time()
    audios = []
    for i in range(args.takes):
        out = model.generate(prompt=args.prompt, negative_prompt=args.negative, duration=gen_s,
                             steps=args.steps, cfg_scale=args.guidance, seed=args.seed + i)
        audios.append(out[0].float().cpu().numpy())    # (channels, samples)
    sr = model.model.sample_rate
    print(f"  -> rendered in {time.time() - t0:.1f}s", flush=True)

    os.makedirs(os.path.dirname(os.path.abspath(args.output)), exist_ok=True)
    written = []
    for n, (path, a) in enumerate(zip(take_paths(args.output, args.takes), audios), 1):
        audio = a.T.astype(np.float32)                 # (samples, channels)
        meta = {"prompt": args.prompt, "negative": args.negative, "seed": args.seed + n - 1,
                "model": args.model, "steps": args.steps, "guidance": args.guidance,
                "sample_rate": sr, "level_db": args.level, "seconds": args.seconds,
                "loop": bool(args.loop), "trim": not args.no_trim}
        if args.loop:
            audio = audio[int(lead_s * sr):]
            xf = int(xfade_s * sr)
            try:
                cut, score = find_loop_cut(to_mono(audio), int(args.seconds * sr), xf,
                                           int(search_s * sr), sr)
            except ValueError as e:
                print(f"  !! take {n}: {e}; saved without looping")
            else:
                audio = apply_loop(audio, cut, xf)
                meta.update(loop_seconds=cut / sr, crossfade_seconds=xfade_s, lead_seconds=lead_s)
        elif not args.no_trim:
            audio = trim_one_shot(audio, sr)
        save_wav(path, sr, to_level(audio, args.level))
        # every take records how it was made (sfx_qa.py re-rolls from this); loops
        # use .loop.json like the music
        side = os.path.splitext(path)[0] + (".loop.json" if "loop_seconds" in meta else ".json")
        with open(side, "w", encoding="utf-8") as f:
            json.dump(meta, f, indent=2)
        written.append(path)
        print(f"  -> saved {path} ({len(audio) / sr:.2f}s{', loop' if args.loop else ''})", flush=True)
    return written


def main():
    p = build_parser()
    args = p.parse_args()
    if not torch.cuda.is_available():
        print("WARNING: CUDA not available, running on CPU (very slow).")
    models = Models()
    if not args.jobs:
        if not run_job(args, models):
            sys.exit(1)
        return

    jobs = []
    with open(args.jobs, encoding="utf-8-sig") as f:
        for n, line in enumerate(f, 1):
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            argv = json.loads(line)
            if not isinstance(argv, list) or not all(isinstance(a, str) for a in argv):
                sys.exit(f"{args.jobs}:{n}: expected a JSON list of strings")
            jobs.append((n, argv))
    print(f"Batch: {len(jobs)} job(s) from {args.jobs}", flush=True)
    failed, t_all = [], time.time()
    for i, (n, argv) in enumerate(jobs, 1):
        print(f"=== job {i}/{len(jobs)} (line {n}) {time.strftime('%H:%M:%S')}", flush=True)
        try:
            if not run_job(p.parse_args(argv), models):
                failed.append(n)
        except SystemExit as e:
            print(f"  !! job failed: {e.code}", flush=True)
            failed.append(n)
        except ModelLoadError as e:
            sys.exit(f"!! {e}\nBatch stopped at job {i}/{len(jobs)}.")
        except Exception:
            traceback.print_exc()
            failed.append(n)
            if torch.cuda.is_available():
                torch.cuda.empty_cache()
    print(f"Batch done: {len(jobs) - len(failed)}/{len(jobs)} ok in {time.time() - t_all:.0f}s"
          + (f"; failed lines: {failed}" if failed else ""), flush=True)
    if failed:
        sys.exit(1)


if __name__ == "__main__":
    main()
