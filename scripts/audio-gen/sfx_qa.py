#!/usr/bin/env python3
"""
Quality check for generated sound effects, with automatic re-rolls.

Scores every take under a folder (default .audio-out/sfx) from its sidecar
(<take>.json or <take>.loop.json, written by generate_sfx.py):

  clap      cosine similarity of the take to its prompt (LAION CLAP); a take
            that does not sound like its prompt scores low
  flatness  median spectral flatness of the audible frames (0 = tonal,
            1 = white noise); noisy sounds (fire, steam) are legitimately high,
            so flatness only fails a take whose clap is also weak
  seam      loops only: largest spectral change across the wrap point divided
            by the 99th percentile of the take's own frame-to-frame changes
            (at most 1: the wrap is no bigger a change than the loop's own
            crackles and steps)
  drift     loops only: loudest minus quietest third of the loop in dB; a loop
            that swells or fades pumps on every cycle

A take fails when
  clap < --min-clap, or
  clap < (best take of the same sound) - --max-drop, or
  flatness > --max-flatness and clap < the sound's median clap, or
  seam > --max-seam or drift > --max-drift (loops).

  sfx_qa.py                       # report only (qa.tsv in the folder)
  sfx_qa.py --fix --rounds 4      # re-roll failing takes with new seeds, up to 4 rounds

Re-rolled takes keep their file name; the seed moves by --seed-step per round
and lands in the sidecar, so every take stays reproducible. Run with the Python
of the stable-audio-3 checkout (see generate-sfx.ps1).
"""
import argparse
import glob
import json
import os
import re
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import numpy as np  # noqa: E402
import soundfile as sf  # noqa: E402
import torch  # noqa: E402

from audio_loop import to_mono  # noqa: E402

CLAP_MODEL = "laion/larger_clap_general"
CLAP_SR = 48000


class Clap:
    def __init__(self, name=CLAP_MODEL):
        from transformers import ClapModel, ClapProcessor
        print(f"[qa] loading {name} ...", flush=True)
        self.dev = "cuda" if torch.cuda.is_available() else "cpu"
        self.model = ClapModel.from_pretrained(name).to(self.dev).eval()
        self.proc = ClapProcessor.from_pretrained(name)
        self._text = {}

    @torch.no_grad()
    def text(self, prompt):
        if prompt not in self._text:
            t = self.proc(text=[prompt], return_tensors="pt", padding=True).to(self.dev)
            e = self.model.get_text_features(**t)
            e = getattr(e, "pooler_output", e)
            self._text[prompt] = torch.nn.functional.normalize(e, dim=-1)[0]
        return self._text[prompt]

    @torch.no_grad()
    def score(self, mono, sr, prompt):
        import torchaudio.functional as AF
        x = torch.from_numpy(mono.astype(np.float32))
        if sr != CLAP_SR:
            x = AF.resample(x, sr, CLAP_SR)
        a = self.proc(audio=[x.numpy()], sampling_rate=CLAP_SR, return_tensors="pt").to(self.dev)
        e = self.model.get_audio_features(**a)
        e = getattr(e, "pooler_output", e)
        e = torch.nn.functional.normalize(e, dim=-1)[0]
        return float(e @ self.text(prompt))


def flatness(mono, n_fft=2048):
    """Median spectral flatness over frames within 30 dB of the loudest frame."""
    hop = n_fft // 2
    if len(mono) < n_fft:
        mono = np.pad(mono, (0, n_fft - len(mono)))
    frames = np.lib.stride_tricks.sliding_window_view(mono, n_fft)[::hop]
    p = np.abs(np.fft.rfft(frames * np.hanning(n_fft), axis=1)) ** 2 + 1e-12
    energy = p.mean(axis=1)
    keep = energy > energy.max() * 1e-3
    f = np.exp(np.log(p[keep]).mean(axis=1)) / p[keep].mean(axis=1)
    return float(np.median(f))


def _spec_frames(x, n=2048, hop=1024):
    if len(x) < n:
        x = np.pad(x, (0, n - len(x)))
    fr = np.lib.stride_tricks.sliding_window_view(x, n)[::hop]
    return np.log(np.abs(np.fft.rfft(fr * np.hanning(n), axis=1)) + 1e-6)


def loop_metrics(mono, sr):
    """(seam, drift) of a loop: see the module docstring."""
    def change(x):
        f = _spec_frames(x)
        return np.sqrt(((f[1:] - f[:-1]) ** 2).mean(axis=1))
    half = min(sr // 2, len(mono) // 4)
    base = float(np.percentile(change(mono), 99)) + 1e-9
    seam = float(change(np.concatenate([mono[-half:], mono[:half]])).max()) / base
    db = [20 * np.log10(np.sqrt(np.mean(t ** 2)) + 1e-9) for t in np.array_split(mono, 3)]
    return seam, float(max(db) - min(db))


def sound_of(path):
    return re.sub(r"_\d+$", "", os.path.splitext(path)[0])


def load_takes(root):
    takes = []
    for wav in sorted(glob.glob(os.path.join(root, "**", "*.wav"), recursive=True)):
        base = os.path.splitext(wav)[0]
        # same order as export_sfx.py: a loop's sidecar wins over a stale one-shot one
        side = next((s for s in (base + ".loop.json", base + ".json") if os.path.exists(s)), None)
        if not side:
            continue
        with open(side, encoding="utf-8") as f:
            takes.append({"wav": wav, "side": side, "meta": json.load(f)})
    return takes


def score_all(takes, clap):
    for t in takes:
        audio, sr = sf.read(t["wav"], dtype="float32", always_2d=True)
        mono = to_mono(audio)
        t["clap"] = clap.score(mono, sr, t["meta"]["prompt"])
        t["flat"] = flatness(mono)
        t["secs"] = len(mono) / sr
        t["seam"], t["drift"] = loop_metrics(mono, sr) if t["meta"].get("loop") else (0.0, 0.0)


def judge(takes, a):
    groups = {}
    for t in takes:
        groups.setdefault(sound_of(t["wav"]), []).append(t)
    for g in groups.values():
        best = max(t["clap"] for t in g)
        med = float(np.median([t["clap"] for t in g]))
        for t in g:
            why = []
            if t["clap"] < a.min_clap:
                why.append(f"clap<{a.min_clap}")
            if len(g) > 1 and t["clap"] < best - a.max_drop:
                why.append(f"clap {best - t['clap']:.2f} below best")
            if t["flat"] > a.max_flatness and t["clap"] < med:
                why.append("noise")
            if t["seam"] > a.max_seam:
                why.append(f"seam {t['seam']:.1f}")
            if t["drift"] > a.max_drift:
                why.append(f"drift {t['drift']:.0f} dB")
            t["fail"] = "; ".join(why)
    return [t for t in takes if t["fail"]]


def write_report(takes, root):
    path = os.path.join(root, "qa.tsv")
    with open(path, "w", encoding="utf-8") as f:
        f.write("take\tclap\tflatness\tseconds\tseed\tfail\tseam\tdrift\n")
        for t in takes:
            rel = os.path.relpath(t["wav"], root).replace("\\", "/")
            f.write(f"{rel}\t{t['clap']:.3f}\t{t['flat']:.3f}\t{t['secs']:.2f}\t"
                    f"{t['meta']['seed']}\t{t['fail']}\t{t['seam']:.2f}\t{t['drift']:.1f}\n")
    return path


def reroll(bad, models, seed_step):
    import generate_sfx as g
    p = g.build_parser()
    for t in bad:
        m = t["meta"]
        argv = ["--prompt", m["prompt"], "--negative", m.get("negative", ""),
                "--seconds", str(m["seconds"]), "--seed", str(m["seed"] + seed_step),
                "--takes", "1", "--steps", str(m["steps"]), "--guidance", str(m["guidance"]),
                "--model", m["model"], "--level", str(m.get("level_db", -20.0)),
                "--output", t["wav"]]
        if m.get("loop"):
            argv.append("--loop")
            if m.get("crossfade_seconds") is not None:
                argv += ["--loop-crossfade", str(m["crossfade_seconds"])]
        elif m.get("trim") is False:
            argv.append("--no-trim")
        old_side = t["side"]
        g.run_job(p.parse_args(argv), models)
        # a take that stopped (or started) looping changes sidecar name
        new = os.path.splitext(t["wav"])[0]
        for s in (new + ".json", new + ".loop.json"):
            if s != old_side and os.path.exists(s) and os.path.exists(old_side) \
                    and os.path.getmtime(old_side) < os.path.getmtime(s):
                os.remove(old_side)


def main():
    ap = argparse.ArgumentParser(description="Score generated SFX takes and re-roll the bad ones.")
    default_root = (os.path.join(os.environ["NOIRPX_AUDIO_OUT"], "sfx") if os.environ.get("NOIRPX_AUDIO_OUT")
                    else os.path.join(HERE, "..", "..", ".audio-out", "sfx"))   # as generate-sfx.ps1
    ap.add_argument("root", nargs="?", default=default_root)
    ap.add_argument("--min-clap", type=float, default=0.10)
    ap.add_argument("--max-drop", type=float, default=0.20)
    ap.add_argument("--max-flatness", type=float, default=0.35)
    ap.add_argument("--max-seam", type=float, default=1.2)
    ap.add_argument("--max-drift", type=float, default=6.0)
    ap.add_argument("--fix", action="store_true", help="Re-roll failing takes")
    ap.add_argument("--rounds", type=int, default=3)
    ap.add_argument("--seed-step", type=int, default=1000)
    a = ap.parse_args()
    root = os.path.abspath(a.root)

    takes = load_takes(root)
    if not takes:
        sys.exit(f"no takes with sidecars under {root}")
    clap = Clap()
    score_all(takes, clap)
    bad = judge(takes, a)
    print(f"[qa] {len(takes)} takes, {len(bad)} failing", flush=True)

    if a.fix:
        import generate_sfx as g
        models = g.Models()
        for r in range(1, a.rounds + 1):
            if not bad:
                break
            print(f"[qa] round {r}: re-rolling {len(bad)} take(s)", flush=True)
            t0 = time.time()
            reroll(bad, models, a.seed_step)
            fresh = {t["wav"] for t in bad}
            scores = {t["wav"]: t for t in takes}
            takes = load_takes(root)                  # re-read: re-rolled seeds changed
            for t in takes:
                if t["wav"] in fresh or t["wav"] not in scores:
                    score_all([t], clap)
                else:
                    old = scores[t["wav"]]
                    t.update(clap=old["clap"], flat=old["flat"], secs=old["secs"],
                             seam=old["seam"], drift=old["drift"])
            bad = judge(takes, a)
            print(f"[qa] round {r} done in {time.time() - t0:.0f}s: {len(bad)} still failing", flush=True)

    path = write_report(takes, root)
    for t in bad:
        print(f"  FAIL {os.path.relpath(t['wav'], root)}  clap={t['clap']:.3f} "
              f"flat={t['flat']:.2f}  {t['fail']}")
    print(f"[qa] report: {path}")


if __name__ == "__main__":
    main()
