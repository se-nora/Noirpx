"""Encode the generated sound effects to AAC .m4a in the repo and write a manifest.

usage: python -I export_sfx.py <generated sfx dir> [<Assets/audio/sfx dir>] [--jobs N]
       (default destination: this repo's Assets/audio/sfx; Windows only)

Every take with a sidecar (<take>.json or <take>.loop.json, written by
generate_sfx.py) becomes <category>/<take>.m4a under the destination. Only the
category folders are written: the WAVs in the destination's root belong to
other goals and are left alone. A .m4a in a category folder that no longer has
a source take is removed.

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
args = ap.parse_args()
src_root = os.path.abspath(args.src_root)
dst_root = os.path.abspath(args.dst_root)
mf_script = os.path.join(HERE, "mf_transcode.ps1")

# catalog events, from the Gen lines of generate-sfx.ps1
events = {}
with open(os.path.join(HERE, "..", "generate-sfx.ps1"), encoding="utf-8") as f:
    for line in f:
        m = re.match(r'Gen\s+(\S+)\s.*?-Event\s+"([^"]*)"', line)
        if m:
            events[m.group(1)] = m.group(2)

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
    if sr != SAMPLE_RATE:
        raise ExportError(f"{rel}: {sr} Hz, expected {SAMPLE_RATE}")
    is_loop = side.endswith(".loop.json")
    n = len(audio)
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

keep = {os.path.normcase(os.path.join(dst_root, e["file"].replace("/", os.sep))) for e in entries}
for old in glob.glob(os.path.join(dst_root, "*", "*.m4a")):
    if os.path.normcase(old) not in keep:
        os.remove(old)
        print(f"removed {os.path.relpath(old, dst_root)} (no source take)")

entries.sort(key=lambda e: e["file"])
with open(os.path.join(dst_root, "manifest.json"), "w", encoding="utf-8", newline="\n") as f:
    json.dump(entries, f, indent=2)
    f.write("\n")
total = sum(os.path.getsize(os.path.join(dst_root, e["file"])) for e in entries)
print(f"{len(entries)} takes of {len({e['sound'] for e in entries})} sounds, {total / 1e6:.1f} MB")
