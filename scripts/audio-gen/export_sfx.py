"""Encode the generated sound effects to AAC .m4a in the repo and write a manifest.

usage: python -I export_sfx.py <generated sfx dir> [<Assets/audio/sfx dir>] [--jobs N] [--partial]
       (default destination: this repo's Assets/audio/sfx; Windows only)

Every take with a sidecar (<take>.json or <take>.loop.json, written by
generate_sfx.py) becomes <category>/<take>.m4a under the destination. Only the
category folders are written: the WAVs in the destination's root are left
alone.

The source must hold every take of the catalog (the Gen lines of
generate-sfx.ps1); otherwise nothing is written. A full export rewrites
manifest.json and removes any .m4a in a category folder that the catalog no
longer has. --partial exports only the takes that are present, updates their
manifest entries, keeps every other entry and file, and removes nothing.

Encoding uses Windows' built-in Media Foundation AAC encoder (192 kbps,
44.1 kHz stereo) through mf_transcode.ps1. The encoder softens the first few ms
of a stream, which flattens a sound that starts at once (a click came back at a
quarter of its peak), so every file starts with padding the game skips:

  one-shot  LEAD frames of silence; play from start_frame
  loop      PAD seconds of its own end before it and its own start after it,
            like the music; play the region loop_start_frame + loop_frames
            repeatedly and it wraps seamlessly

manifest.json lists every take with its sound, catalog event, frames, loop
region, prompt, seed and QA score (from qa.tsv, written by sfx_qa.py). Every
file is decoded again and checked against its source.
"""
import argparse
import csv
import glob
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor, as_completed

import numpy as np
import soundfile as sf

HERE = os.path.dirname(os.path.abspath(__file__))
LEAD = 2048        # frames of silence before a one-shot (1024 measured enough)
PAD = 1.0          # seconds of wrap-around padding on each side of a loop
BITRATE = 192000
SAMPLE_RATE = 44100

ap = argparse.ArgumentParser(usage=__doc__)
ap.add_argument("src_root")
ap.add_argument("dst_root", nargs="?",
                default=os.path.join(HERE, "..", "..", "Assets", "audio", "sfx"))
ap.add_argument("--jobs", type=int, default=max(1, min(8, (os.cpu_count() or 2) // 2)))
ap.add_argument("--partial", action="store_true",
                help="export the takes present, keep the rest of the manifest, remove nothing")
args = ap.parse_args()
src_root = os.path.abspath(args.src_root)
dst_root = os.path.abspath(args.dst_root)
mf_script = os.path.join(HERE, "mf_transcode.ps1")

# catalog, from the Gen lines of generate-sfx.ps1: event per sound, expected takes
events, expected = {}, set()
with open(os.path.join(HERE, "..", "generate-sfx.ps1"), encoding="utf-8") as f:
    for line in f:
        m = re.match(r'Gen\s+(\S+)\s+\S+\s+\d+\s+(\d+)\s.*?-Event\s+"([^"]*)"', line)
        if m:
            name, n = m.group(1), int(m.group(2))
            events[name] = m.group(3)
            expected |= {f"{name}_{i}" for i in range(1, n + 1)} if n > 1 else {name}
if not expected:
    sys.exit("no Gen lines found in generate-sfx.ps1")

qa = {}
qa_path = os.path.join(src_root, "qa.tsv")
if os.path.exists(qa_path):
    with open(qa_path, encoding="utf-8") as f:
        for row in csv.DictReader(f, delimiter="\t"):
            qa[row["take"]] = row


class ExportError(Exception):
    pass


def mf(src: str, dst: str, kind: str) -> None:
    r = subprocess.run(["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
                        mf_script, src, dst, kind, str(BITRATE), str(SAMPLE_RATE)],
                       capture_output=True, text=True)
    if r.returncode != 0 or not os.path.exists(dst):
        raise ExportError(f"Media Foundation failed on {src}:\n{r.stdout}\n{r.stderr}")


def export_one(wav: str, side: str) -> dict:
    rel = os.path.relpath(wav, src_root)[:-4].replace(os.sep, "/")
    with open(side, encoding="utf-8") as f:
        meta = json.load(f)
    audio, sr = sf.read(wav, dtype="float32", always_2d=True)
    if sr != SAMPLE_RATE or audio.shape[1] != 2:
        raise ExportError(f"{rel}: {sr} Hz x {audio.shape[1]} ch, expected {SAMPLE_RATE} Hz stereo")
    is_loop = side.endswith(".loop.json")
    n = len(audio)
    if is_loop and n < 2 * int(PAD * sr):
        raise ExportError(f"{rel}: loop of {n / sr:.2f}s is shorter than its padding")
    if is_loop:
        start = int(PAD * sr)
        body = np.concatenate([audio[-start:], audio, audio[:start]])
    else:
        start = LEAD
        body = np.concatenate([np.zeros((LEAD, audio.shape[1]), np.float32), audio])

    out = os.path.join(dst_root, rel.replace("/", os.sep) + ".m4a")
    tmp = tempfile.mkdtemp()          # one folder per take: jobs run side by side
    try:
        tmp_wav = os.path.join(tmp, "in.wav")
        sf.write(tmp_wav, body, sr, subtype="PCM_16")
        os.makedirs(os.path.dirname(out), exist_ok=True)
        mf(tmp_wav, out, "m4a")
        back_path = os.path.join(tmp, "back.wav")
        mf(out, back_path, "wav")
        back, _ = sf.read(back_path, dtype="float32", always_2d=True)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)

    # verify: the playable region decodes to the source. A shifted region or a
    # flattened attack drops the correlation far below 0.95 (a softened click:
    # 0.42); dense high-frequency noise (steam) codes as similar noise, not the
    # same waveform, and lands around 0.96 while sounding the same.
    seg = back[start:start + n]
    if len(seg) < n:
        raise ExportError(f"{rel}: decoded {len(back)} frames, need {start + n}")
    corr = float(np.sum(seg * audio) / (np.linalg.norm(seg) * np.linalg.norm(audio) + 1e-9))
    level = float(20 * np.log10((np.linalg.norm(seg) + 1e-9) / (np.linalg.norm(audio) + 1e-9)))
    if corr < 0.95 or abs(level) > 1.0:
        raise ExportError(f"{rel}: decoded m4a does not match (corr {corr:.3f}, level {level:+.2f} dB)")

    sound = re.sub(r"_\d+$", "", rel)
    take = int(rel.rsplit("_", 1)[1]) if sound != rel else 1
    q = qa.get(rel + ".wav", {})
    print(f"{rel}: {n / sr:.2f}s -> {os.path.getsize(out) / 1e3:.0f} kB (corr {corr:.3f})", flush=True)
    return {
        "file": rel + ".m4a",
        "sound": sound,
        "take": take,
        "event": events.get(sound),
        "seconds": round(n / sr, 3),
        "sample_rate": sr,
        "channels": audio.shape[1],
        "start_frame": start,
        "frames": n,
        "loop": is_loop,
        "loop_start_frame": start if is_loop else None,
        "loop_frames": n if is_loop else None,
        "prompt": meta.get("prompt"),
        "seed": meta.get("seed"),
        "model": meta.get("model"),
        "steps": meta.get("steps"),
        "level_db": meta.get("level_db"),
        "qa_clap": float(q["clap"]) if q.get("clap") else None,
        "qa_pass": (not q.get("fail")) if q else None,
        "tool": "Stable Audio 3 (generate_sfx.py)",
        "encoding": f"AAC LC {BITRATE // 1000} kbps {SAMPLE_RATE / 1000:g} kHz, Windows Media Foundation; "
                    + (f"{PAD:g} s wrap-around padding each side" if is_loop
                       else f"{LEAD} frames of leading silence"),
    }


takes = []
for wav in sorted(glob.glob(os.path.join(src_root, "*", "*.wav"))):
    if wav.endswith((".raw.wav", ".tmp.wav")):
        continue
    base = wav[:-4]
    side = next((s for s in (base + ".loop.json", base + ".json") if os.path.exists(s)), None)
    if side:
        takes.append((wav, side))
found = {os.path.relpath(w, src_root)[:-4].replace(os.sep, "/") for w, _ in takes}
missing = sorted(expected - found)
if not takes:
    sys.exit(f"no takes with sidecars under {src_root}; nothing written")
if missing and not args.partial:
    sys.exit(f"{len(missing)} catalog takes are missing under {src_root} (first: "
             f"{', '.join(missing[:5])}); nothing written. Use --partial to export only "
             f"the takes present.")
extra = sorted(found - expected)
if extra:
    sys.exit(f"{len(extra)} takes are not in the catalog (first: {', '.join(extra[:5])}); "
             f"nothing written")
print(f"Exporting {len(takes)} takes with {args.jobs} parallel jobs -> {dst_root}", flush=True)

entries, errors = [], []
with ThreadPoolExecutor(max_workers=args.jobs) as pool:
    futures = {pool.submit(export_one, w, s): w for w, s in takes}
    for fut in as_completed(futures):
        try:
            entries.append(fut.result())
        except Exception as e:  # report every failure, keep the others going
            errors.append(f"{futures[fut]}: {e}")
            print(f"!! {errors[-1]}", flush=True)

if errors:
    sys.exit(f"{len(errors)} of {len(takes)} takes failed; manifest.json not written")

manifest_path = os.path.join(dst_root, "manifest.json")
if args.partial:
    done = {e["file"] for e in entries}
    kept = []
    if os.path.exists(manifest_path):
        with open(manifest_path, encoding="utf-8") as f:
            kept = [e for e in json.load(f) if e["file"] not in done]
    for e in kept:
        e["event"] = events.get(e["sound"], e["event"])   # catalog edits reach kept takes too
    entries += kept
else:
    keep = {os.path.normcase(os.path.join(dst_root, e["file"].replace("/", os.sep))) for e in entries}
    for old in glob.glob(os.path.join(dst_root, "*", "*.m4a")):
        if os.path.normcase(old) not in keep:
            os.remove(old)
            print(f"removed {os.path.relpath(old, dst_root)} (not in the catalog)")

entries.sort(key=lambda e: e["file"])
with open(manifest_path, "w", encoding="utf-8", newline="\n") as f:
    json.dump(entries, f, indent=2)
    f.write("\n")
paths = [os.path.join(dst_root, e["file"]) for e in entries]
total = sum(os.path.getsize(p) for p in paths if os.path.exists(p))
print(f"{len(entries)} takes of {len({e['sound'] for e in entries})} sounds, {total / 1e6:.1f} MB")
