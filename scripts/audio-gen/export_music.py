"""Encode finished BGM WAVs to AAC .m4a in the repo and write a manifest.

usage: python -I export_music.py <generated music dir> [<Assets/audio/music dir>] [--jobs N]
       (default destination: this repo's Assets/audio/music; Windows only)

Encoding uses Windows' built-in Media Foundation AAC encoder (192 kbps, 48 kHz
stereo) through mf_transcode.ps1. AAC pads the end to whole frames and softens
the first few ms, so a loop is encoded with PAD seconds of its own end before it
and its own start after it; manifest.json gives the exact loop region
(loop_start_frame, loop_frames). Playing only that region repeatedly is
seamless, even if a decoder shifts the stream by up to PAD seconds.
Tracks are encoded in parallel (--jobs, default: half the CPU cores, at most 8);
every file is decoded again and checked against its source.
Skips *.raw.wav and the _test folder.
"""
import argparse
import csv
import json
import os
import shutil
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor, as_completed

import numpy as np
import soundfile as sf

HERE = os.path.dirname(os.path.abspath(__file__))
PAD = 1.0          # seconds of wrap-around padding on each side of a loop
BITRATE = 192000

ap = argparse.ArgumentParser(usage=__doc__)
ap.add_argument("src_root")
ap.add_argument("dst_root", nargs="?",
                default=os.path.join(HERE, "..", "..", "Assets", "audio", "music"))
ap.add_argument("--jobs", type=int, default=max(1, min(8, (os.cpu_count() or 2) // 2)))
args = ap.parse_args()
src_root = args.src_root
dst_root = os.path.abspath(args.dst_root)
mf_script = os.path.join(HERE, "mf_transcode.ps1")

log = {}
with open(os.path.join(src_root, "prompts.tsv"), encoding="utf-8") as f:
    for row in csv.DictReader(f, delimiter="\t"):
        log[row["name"]] = row  # last run wins


class ExportError(Exception):
    pass


def mf(src: str, dst: str, kind: str) -> None:
    r = subprocess.run(["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
                        mf_script, src, dst, kind, str(BITRATE)], capture_output=True, text=True)
    if r.returncode != 0 or not os.path.exists(dst):
        raise ExportError(f"Media Foundation failed on {src}:\n{r.stdout}\n{r.stderr}")


def export_one(wav: str) -> dict:
    name = os.path.relpath(wav, src_root)[:-4].replace(os.sep, "/")
    audio, sr = sf.read(wav, dtype="float32", always_2d=True)
    loop_json = wav[:-4] + ".loop.json"
    info = {}
    if os.path.exists(loop_json):
        with open(loop_json, encoding="utf-8") as f:
            info = json.load(f)
    is_loop = bool(info)

    n = len(audio)
    pad = int(PAD * sr) if is_loop else 0
    body = np.concatenate([audio[-pad:], audio, audio[:pad]]) if pad else audio
    tmp = tempfile.mkdtemp()          # one folder per track: jobs run side by side
    try:
        tmp_wav = os.path.join(tmp, "in.wav")
        sf.write(tmp_wav, body, sr, subtype="PCM_16")

        out = os.path.join(dst_root, name.replace("/", os.sep) + ".m4a")
        os.makedirs(os.path.dirname(out), exist_ok=True)
        mf(tmp_wav, out, "m4a")

        # verify: decode back, the loop region must line up with the source
        back_path = os.path.join(tmp, "back.wav")
        mf(out, back_path, "wav")
        back, _ = sf.read(back_path, dtype="float32", always_2d=True)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    ref = audio[: min(n, sr * 2)].mean(axis=1)
    seg = back[pad: pad + len(ref)].mean(axis=1)
    corr = float(np.dot(ref, seg) / (np.linalg.norm(ref) * np.linalg.norm(seg) + 1e-9))
    if len(back) < pad + n or corr < 0.98:
        raise ExportError(f"{name}: decoded m4a does not match "
                          f"(len {len(back)} vs {pad + n}, corr {corr:.3f})")

    row = log.get(name, {})
    cover = row.get("cover_of") or None
    print(f"{name}: {n / sr:.1f}s -> {os.path.getsize(out) / 1e6:.2f} MB (check corr {corr:.3f})",
          flush=True)
    return {
        "file": name + ".m4a",
        "seconds": round(n / sr, 3),
        "sample_rate": sr,
        "channels": audio.shape[1],
        "loop": is_loop,
        "loop_start_frame": pad if is_loop else None,
        "loop_frames": n if is_loop else None,
        "prompt": info.get("prompt") or row.get("prompt"),
        "seed": info.get("seed", int(row["seed"]) if row.get("seed") else None),
        "key": row.get("key") or None,
        "bpm": int(row["bpm"]) if row.get("bpm") not in (None, "", "0") else None,
        "cover_of": (cover + ".m4a") if cover else None,
        "cover_strength": info.get("strength") if cover else None,
        "cover_noise_strength": info.get("noise_strength") if cover else None,
        "model": info.get("model") or row.get("model"),
        "tool": "ACE-Step 1.5 (generate_music_ace.py)",
        "encoding": f"AAC LC {BITRATE // 1000} kbps, Windows Media Foundation"
                    + (f"; {PAD:g} s wrap-around padding each side" if is_loop else ""),
    }


wavs = []
for dirpath, dirnames, files in os.walk(src_root):
    dirnames[:] = [d for d in dirnames if d != "_test"]
    for fn in sorted(files):
        if fn.endswith(".wav") and not fn.endswith((".raw.wav", ".tmp.wav")):
            wavs.append(os.path.join(dirpath, fn))
print(f"Exporting {len(wavs)} tracks with {args.jobs} parallel jobs -> {dst_root}", flush=True)

entries, errors = [], []
with ThreadPoolExecutor(max_workers=args.jobs) as pool:
    futures = {pool.submit(export_one, w): w for w in wavs}
    for fut in as_completed(futures):
        try:
            entries.append(fut.result())
        except Exception as e:  # report every failure, keep the others going
            errors.append(f"{futures[fut]}: {e}")
            print(f"!! {errors[-1]}", flush=True)

if errors:
    sys.exit(f"{len(errors)} of {len(wavs)} tracks failed; manifest.json not written")
entries.sort(key=lambda e: e["file"])
with open(os.path.join(dst_root, "manifest.json"), "w", encoding="utf-8") as f:
    json.dump(entries, f, indent=2)
    f.write("\n")
print(f"{len(entries)} tracks")
