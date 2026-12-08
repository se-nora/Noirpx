#!/usr/bin/env python3
"""
Game music with ACE-Step 1.5 (MIT license, commercial use OK), with seamless loops
and variations of existing tracks.

ACE-Step generates full-length tracks in one pass (no 30 s window), 48 kHz stereo.
Run it through generate-music-ace.ps1 (same folder), which uses ACE-Step's own Python.
ACE-Step lives outside the repo, in $ACE_STEP_ROOT (default
%LOCALAPPDATA%\\Noirpx\\ACE-Step-1.5); setup-ace.ps1 installs it there.
See docs/audio-generation.md.

  New track:
    .\\scripts\\audio-gen\\generate-music-ace.ps1 ^
        --prompt "slow mysterious fantasy cave music, celtic harp, soft flute" ^
        --seconds 60 --bpm 70 --loop --output output/mines_loop.wav

  Variations of an existing track (cover: same structure/timing, new style):
    ... generate_music_ace.py --source output/mines_loop.raw.wav ^
        --prompt "dark sinister cave music, ominous low strings, dissonant" ^
        --strength 0.7 --variations 3 --loop --output output/mines_dark.wav

  Change only one section (repaint):
    ... generate_music_ace.py --source output/mines_loop.wav --repaint 20 35 ^
        --prompt "tense, threatening, deep drums" --output output/mines_tense.wav

Loops and sync: every --loop output writes <name>.raw.wav (untouched track incl. loop
tail) and <name>.loop.json (cut point, prompt, seed, ...). A cover of a .raw.wav reuses
that cut point, so calm and dark versions loop at the same length, beat for beat.
A cover of a finished loop (no .loop.json) is treated as a loop too: the source is
extended with its own beginning, and the result is cut back to the same length.

Many tracks in one run (models load once instead of once per track):
    ... generate_music_ace.py --jobs jobs.jsonl
  Each line of the jobs file is a JSON list of this script's arguments for one track,
  e.g. ["--prompt", "...", "--seconds", "60", "--output", "out/a.wav"]. Jobs run in
  order, so a cover can use a track made by an earlier job. A failing job is reported
  and the rest go on; the exit code is 1 if any job failed.

Models are downloaded into <ACE_STEP_ROOT>/checkpoints on first use.
"""
import argparse
import gc
import json
import traceback
import os
import random
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ACE_ROOT = os.environ.get("ACE_STEP_ROOT") or os.path.join(
    os.environ.get("LOCALAPPDATA", os.path.expanduser("~")), "Noirpx", "ACE-Step-1.5")
if not os.path.isdir(os.path.join(ACE_ROOT, "acestep")):
    sys.exit(f"ACE-Step not found at {ACE_ROOT}: run scripts/audio-gen/setup-ace.ps1 "
             "or set ACE_STEP_ROOT")
sys.path.insert(0, ACE_ROOT)
sys.path.insert(0, HERE)

import numpy as np  # noqa: E402
import soundfile as sf  # noqa: E402
import torch  # noqa: E402

from audio_loop import apply_loop, best_lag, find_loop_cut, normalize_peak, save_wav, to_mono  # noqa: E402


# --------------------------------------------------------------------------- loop metadata


def stem(path: str) -> str:
    base = os.path.splitext(path)[0]
    return base[:-4] if base.endswith(".raw") else base


def read_loop_info(source: str):
    """The .loop.json that belongs to a source track (X.raw.wav or X.wav), if any."""
    path = stem(source) + ".loop.json"
    if os.path.exists(path):
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    return None


def write_loop_info(output: str, info: dict) -> None:
    with open(stem(output) + ".loop.json", "w", encoding="utf-8") as f:
        json.dump(info, f, indent=2)


# --------------------------------------------------------------------------- main


class Models:
    """DiT and planner LM, loaded on first use and kept for later jobs."""

    def __init__(self):
        self.dit, self.dit_name = None, None
        self.lms = {}
        self.blank_llm = None

    def get_dit(self, name: str):
        from acestep.handler import AceStepHandler
        if self.dit_name != name:
            self.dit, self.dit_name = None, None
            gc.collect()
            if torch.cuda.is_available():
                torch.cuda.empty_cache()
            print(f"[1/3] Loading DiT {name} (downloads on first run) ...")
            t0 = time.time()
            dit = AceStepHandler()
            msg, ok = dit.initialize_service(project_root=ACE_ROOT, config_path=name,
                                             device="auto", offload_to_cpu=False)
            if not ok:
                sys.exit(f"DiT init failed: {msg}")
            self.dit, self.dit_name = dit, name
            print(f"  -> ready in {time.time() - t0:.0f}s")
        else:
            print(f"[1/3] DiT {name} already loaded")
        return self.dit

    def get_llm(self, name: str, use: bool):
        from acestep.llm_inference import LLMHandler
        from acestep.model_downloader import ensure_lm_model
        if not use:
            if self.blank_llm is None:
                self.blank_llm = LLMHandler()
            return self.blank_llm
        if name not in self.lms:
            print(f"[2/3] Loading planner LM {name} ...")
            checkpoint_dir = os.path.join(ACE_ROOT, "checkpoints")
            ok, msg = ensure_lm_model(name, checkpoints_dir=checkpoint_dir)
            if not ok:
                sys.exit(f"LM download failed: {msg}")
            llm = LLMHandler()
            # "pt" backend: vLLM's kernels (flash-attn) need Ampere+, this also works on RTX 20xx
            msg, ok = llm.initialize(checkpoint_dir=checkpoint_dir, lm_model_path=name,
                                     backend="pt", device="auto", offload_to_cpu=False)
            if not ok:
                sys.exit(f"LM init failed: {msg}")
            self.lms[name] = llm
        else:
            print(f"[2/3] Planner LM {name} already loaded")
        return self.lms[name]


def build_parser():
    p = argparse.ArgumentParser(description="ACE-Step 1.5 music CLI: text2music, covers, "
                                            "repaint, variations, seamless loops.")
    p.add_argument("--jobs", default=None,
                   help="Run many tracks with the models loaded once: a file with one JSON "
                        "list of arguments per line (see the module docstring)")
    p.add_argument("--prompt", default=None,
                   help="Music description: genre, instruments, mood, tempo feel. With "
                        "--source: the style the new version should have")
    p.add_argument("--output", default=None,
                   help="Output WAV path (with --variations N: name_v1.wav ... name_vN.wav)")
    p.add_argument("--seconds", type=float, default=60,
                   help="Length in seconds (text2music; with --source the source sets the length)")
    p.add_argument("--lyrics", default=None,
                   help="Lyrics text (omit for an instrumental track, the default)")
    p.add_argument("--bpm", type=int, default=None, help="Tempo (default: let the model pick)")
    p.add_argument("--key", default="", help='Key/scale, e.g. "D minor" (default: model picks)')
    p.add_argument("--seed", type=int, default=-1,
                   help="Random seed (-1 = random). With --variations, seeds are seed, seed+1, ...")
    p.add_argument("--variations", type=int, default=1, help="How many versions to generate")
    p.add_argument("--model", default="acestep-v15-turbo",
                   help="DiT model: acestep-v15-turbo (fast) or acestep-v15-sft (more steps)")
    p.add_argument("--lm", default="acestep-5Hz-lm-0.6B",
                   help='Planner LM for text2music, or "none" (not used with --source)')
    p.add_argument("--steps", type=int, default=None,
                   help="Diffusion steps (default: 8 for turbo, 50 for sft)")
    p.add_argument("--guidance", type=float, default=None,
                   help="Guidance scale (default: model's own; turbo ignores it)")

    g = p.add_argument_group("variations of an existing track")
    g.add_argument("--source", default=None,
                   help="Existing track to transform (cover mode). Prefer a .raw.wav from a "
                        "--loop run so the loop point can be reused")
    g.add_argument("--strength", type=float, default=0.7,
                   help="How long the source's musical structure guides generation: "
                        "1.0 = whole time, 0.2 = loose style transfer")
    g.add_argument("--noise-strength", type=float, default=0.0,
                   help="How close the result's actual sound stays to the source: 0 = start from "
                        "pure noise (new performance), 0.5 = recognisably the source re-coloured, "
                        "0.8+ = nearly the source")
    g.add_argument("--repaint", type=float, nargs=2, metavar=("START", "END"), default=None,
                   help="Only regenerate this time range of --source (seconds; END -1 = end)")

    lp = p.add_argument_group("looping")
    lp.add_argument("--loop", action="store_true", help="Make the output loop seamlessly")
    lp.add_argument("--loop-crossfade", type=float, default=4.0,
                    help="Length of the end->start blend in loop mode (seconds)")
    lp.add_argument("--loop-search", type=float, default=2.0,
                    help="Loop length may deviate this much from --seconds to hit a matching "
                         "cut point (0 = exact). Not used when a source loop point is reused")
    ch = p.add_argument_group("long sources (cover mode)")
    ch.add_argument("--chunk-seconds", type=float, default=240.0,
                    help="Cover a source longer than this in overlapping windows of about this "
                         "length and join them, so any length works (ACE-Step renders a whole "
                         "track at once, so one call is capped by VRAM). 0 = never chunk")
    ch.add_argument("--chunk-overlap", type=float, default=10.0,
                    help="Seconds two neighbouring windows share; the join crossfades over it")
    return p


def run_job(args, models: "Models") -> list:
    """One track (or --variations tracks). Returns the paths written."""
    if not args.prompt or not args.output:
        sys.exit("--prompt and --output are required")
    if args.repaint and not args.source:
        sys.exit("--repaint needs --source")
    if args.source and not os.path.exists(args.source):
        sys.exit(f"Source not found: {args.source}")
    if not 0.0 <= args.strength <= 1.0:
        sys.exit("--strength must be between 0 and 1")
    if not 0.0 <= args.noise_strength <= 1.0:
        sys.exit("--noise-strength must be between 0 and 1")
    from acestep.inference import GenerationConfig, GenerationParams, generate_music

    mode = "repaint" if args.repaint else ("cover" if args.source else "text2music")
    tmpdir = tempfile.TemporaryDirectory()

    # ---------------------------------------------------------------- loop planning
    # cut_s: fixed loop length to reuse (seconds), or None to search for one
    cut_s, src_path, loop_note = None, args.source, ""
    xfade_s = args.loop_crossfade
    if args.source:
        src, src_sr = sf.read(args.source, dtype="float32", always_2d=True)
        src_len_s = len(src) / src_sr
        info = read_loop_info(args.source)
        if args.loop and info and src_len_s >= info["loop_seconds"] + info["crossfade_seconds"]:
            cut_s, xfade_s = info["loop_seconds"], info["crossfade_seconds"]
            loop_note = f"reusing loop point {cut_s:.3f}s from {stem(args.source)}.loop.json"
        elif args.loop and mode == "cover":
            # treat the source as a finished loop: append its own beginning as the tail,
            # so the cover continues musically across the wrap point; cut back afterwards
            tail = int((xfade_s + 1.0) * src_sr)
            if tail * 2 > len(src):
                sys.exit("Source too short to loop with this --loop-crossfade")
            src_path = os.path.join(tmpdir.name, "source_looped.wav")
            sf.write(src_path, np.concatenate([src, src[:tail]]), src_sr)
            cut_s = src_len_s
            loop_note = f"source treated as a loop of {cut_s:.3f}s (extended with its start)"
        elif args.loop:
            loop_note = "no loop info for source; searching a loop point near --seconds"
        print(f"Source: {args.source} ({src_len_s:.1f}s){'; ' + loop_note if loop_note else ''}")
    elif args.loop and args.loop_crossfade * 2 > args.seconds:
        sys.exit("--loop-crossfade must be at most half of --seconds")

    # ---------------------------------------------------------------- models
    dit = models.get_dit(args.model)
    use_lm = mode == "text2music" and args.lm.lower() != "none"
    llm = models.get_llm(args.lm, use_lm)
    if not use_lm:
        print("[2/3] Planner LM not used" + (" (source-based mode)" if args.source else ""))

    # ---------------------------------------------------------------- generation
    base = dict(
        task_type=mode,
        caption=args.prompt,
        lyrics=args.lyrics or "[Instrumental]",
        instrumental=args.lyrics is None,
        bpm=args.bpm,
        keyscale=args.key,
        thinking=use_lm,
    )
    if mode == "text2music":
        extra = args.loop_search + args.loop_crossfade + 1.0 if args.loop else 0.0
        base["duration"] = args.seconds + extra
    else:
        base["src_audio"] = src_path
        base["audio_cover_strength"] = args.strength
        if mode == "cover":
            base["cover_noise_strength"] = args.noise_strength
    if mode == "repaint":
        base["repainting_start"], base["repainting_end"] = args.repaint
        base["chunk_mask_mode"] = "explicit"
    if args.steps is not None:
        base["inference_steps"] = args.steps
    elif "sft" in args.model or "base" in args.model:
        base["inference_steps"] = 50
    if args.guidance is not None:
        base["guidance_scale"] = args.guidance

    def render_once(params_base: dict, seed: int):
        """One ACE-Step call -> (audio (n, ch) float32, sr, used params) or None."""
        result = generate_music(
            dit, llm, params=GenerationParams(**params_base, seed=seed),
            config=GenerationConfig(batch_size=1, audio_format="wav",
                                    use_random_seed=False, seeds=[seed]),
            save_dir=tmpdir.name,
        )
        if not result.success or not result.audios:
            print(f"  !! failed: {result.error or result.status_message}")
            return None
        info = result.audios[0]
        audio, sr = sf.read(info["path"], dtype="float32", always_2d=True)
        return audio, sr, info.get("params") or {}

    # ---------------------------------------------------------------- chunked cover
    # ACE-Step renders the whole track at once, so one call is capped by VRAM. A long
    # source is split into overlapping windows; each is covered with the same prompt and
    # seed, and the results are joined with an equal-power crossfade over the overlap.
    # The source fixes melody and timing, so neighbouring covers line up; the join still
    # searches a small lag (±50 ms) to absorb any shift.
    windows = []  # (start_s, end_s) in source seconds
    if mode == "cover" and args.chunk_seconds > 0:
        full, full_sr = sf.read(src_path, dtype="float32", always_2d=True)
        total_s = len(full) / full_sr
        size, ov = args.chunk_seconds, args.chunk_overlap
        if total_s > size + ov:
            if not 0 < ov < size / 2:
                sys.exit("--chunk-overlap must be positive and under half of --chunk-seconds")
            n = int(np.ceil((total_s - ov) / (size - ov)))
            win = (total_s + (n - 1) * ov) / n          # equal windows covering the source
            windows = [(k * (win - ov), min(total_s, k * (win - ov) + win)) for k in range(n)]
            print(f"Chunking: {total_s:.1f}s source -> {n} windows of {win:.1f}s, "
                  f"{ov:.0f}s overlap")

    def render_chunked(seed: int):
        out, out_sr, used = None, None, {}
        for k, (s0, s1) in enumerate(windows):
            seg_path = os.path.join(tmpdir.name, f"chunk_{k}.wav")
            sf.write(seg_path, full[int(round(s0 * full_sr)):int(round(s1 * full_sr))], full_sr)
            print(f"  chunk {k + 1}/{len(windows)}: {s0:.1f}-{s1:.1f}s")
            got = render_once(dict(base, src_audio=seg_path), seed)
            if got is None:
                return None
            chunk, sr, u = got
            if out is None:
                out, out_sr, used = chunk, sr, u
                continue
            if sr != out_sr:
                sys.exit(f"Chunk sample rate changed ({out_sr} -> {sr})")
            pos = int(round(s0 * sr))                     # where this chunk should start
            lag = int(0.05 * sr)
            xf = len(out) - pos                           # overlap still present in `out`
            if xf <= 2 * lag or xf > len(chunk):
                sys.exit(f"Chunk {k + 1} does not overlap the previous one as expected")
            probe = min(xf - 2 * lag, 2 * sr)             # align on up to 2 s of the overlap
            ref = to_mono(chunk[lag:lag + probe])
            area = to_mono(out[pos:pos + probe + 2 * lag])
            start = pos + best_lag(ref, area) - lag       # aligned chunk start in `out`
            start = max(0, min(start, len(out) - 1))
            xf = len(out) - start
            t = np.linspace(0.0, 1.0, xf, dtype=np.float32)[:, None]
            blend = out[start:] * np.sqrt(1.0 - t) + chunk[:xf] * np.sqrt(t)
            out = np.concatenate([out[:start], blend, chunk[xf:]])
            print(f"    joined at {start / sr:.3f}s (shift {(start - pos) / sr * 1000:+.0f} ms), "
                  f"total {len(out) / sr:.1f}s")
        return out, out_sr, used

    os.makedirs(os.path.dirname(os.path.abspath(args.output)), exist_ok=True)
    first_seed = args.seed if args.seed >= 0 else random.randint(0, 2**31 - 1)
    results = []

    for i in range(args.variations):
        seed = first_seed + i
        out_path = args.output
        if args.variations > 1:
            root, ext = os.path.splitext(args.output)
            out_path = f"{root}_v{i + 1}{ext or '.wav'}"

        print(f"[3/3] {mode} {i + 1}/{args.variations} (seed {seed}) -> {out_path}")
        t0 = time.time()
        if windows:
            rendered = render_chunked(seed)
        else:
            rendered = render_once(base, seed)
        if rendered is None:
            continue
        audio, sr, used = rendered
        print(f"  -> {len(audio) / sr:.1f}s in {time.time() - t0:.0f}s "
              f"(bpm={used.get('bpm', '?')}, key={used.get('keyscale', '?')})")

        if args.loop:
            raw_path = stem(out_path) + ".raw.wav"
            save_wav(raw_path, sr, normalize_peak(audio))
            xf = int(xfade_s * sr)
            if cut_s is not None and len(audio) >= int(cut_s * sr) + xf:
                cut, how = int(round(cut_s * sr)), "reused"
            else:
                if mode == "text2music":
                    target = int(args.seconds * sr)
                else:
                    target = min(int(args.seconds * sr),
                                 len(audio) - int((args.loop_search + args.loop_crossfade) * sr))
                if target < 2 * xf:
                    print("  !! track too short to loop; saved without looping")
                    save_wav(out_path, sr, normalize_peak(audio))
                    continue
                cut, score = find_loop_cut(to_mono(audio), target, xf,
                                           int(args.loop_search * sr), sr)
                how = f"searched, rhythm match {score:.2f}"
            audio = apply_loop(audio, cut, xf)
            print(f"  -> loop {cut / sr:.3f}s ({how}); raw track: {raw_path}")
            write_loop_info(out_path, {
                "loop_seconds": cut / sr, "crossfade_seconds": xfade_s, "sample_rate": sr,
                "raw": os.path.basename(raw_path), "mode": mode, "prompt": args.prompt,
                "seed": seed, "model": args.model, "bpm": used.get("bpm"),
                "key": used.get("keyscale"),
                "source": args.source, "strength": args.strength if args.source else None,
                "noise_strength": args.noise_strength if mode == "cover" else None,
                "repaint": args.repaint,
            })
        elif mode == "text2music":
            audio = audio[: int(args.seconds * sr)]

        save_wav(out_path, sr, normalize_peak(audio))
        results.append(out_path)
        print(f"  -> saved {out_path} ({len(audio) / sr:.2f}s{', loopable' if args.loop else ''})")

    tmpdir.cleanup()
    print(f"Finished: {len(results)}/{args.variations} file(s)")
    for r in results:
        print(f"  {r}")
    return results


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
            if "--jobs" in argv:
                sys.exit(f"{args.jobs}:{n}: --jobs cannot be nested")
            jobs.append((n, argv))
    print(f"Batch: {len(jobs)} job(s) from {args.jobs}")
    failed, t_all = [], time.time()
    for i, (n, argv) in enumerate(jobs, 1):
        print(f"=== job {i}/{len(jobs)} (line {n}) {time.strftime('%H:%M:%S')}", flush=True)
        try:
            job = p.parse_args(argv)
            if not run_job(job, models):
                failed.append(n)
        except SystemExit as e:       # a bad job (argument or validation error)
            print(f"  !! job failed: {e.code}")
            failed.append(n)
        except Exception:             # keep the loaded models for the next job
            traceback.print_exc()
            failed.append(n)
            if torch.cuda.is_available():
                torch.cuda.empty_cache()
    print(f"Batch done: {len(jobs) - len(failed)}/{len(jobs)} ok in {time.time() - t_all:.0f}s"
          + (f"; failed lines: {failed}" if failed else ""))
    if failed:
        sys.exit(1)


if __name__ == "__main__":
    main()
