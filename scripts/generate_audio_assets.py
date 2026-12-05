#!/usr/bin/env python3
"""Generate original Noirpx sound effects with mlx-audiocraft (AudioGen on MLX).

Memory is the cost that decides speed here. AudioGen-medium is a 1.5 B
parameter language model; mlx-audiocraft's loader widens its float16 checkpoint
to float32 and copies it twice, peaking near 15 GB and keeping ~12 GB resident.
On a 16 GB Mac that pushes the GPU buffers into swap, and every autoregressive
step then waits on disk: a 5 s clip takes tens of minutes instead of seconds.
This script therefore:

  * loads the model once per run and reuses it for every clip;
  * keeps the language model at its checkpoint precision (float16) by
    replacing the loader's float32 widening in-process, which halves both the
    resident weights and the bandwidth each step reads (the EnCodec decoder is
    small and stays float32);
  * gives each clip its own length (SFX_ASSETS): generation is linear in
    duration, 50 tokens per second of audio with each step run twice for
    classifier-free guidance, so short effects are generated short;
  * generates all clips of one length as a single batch. Each step is a
    Python-driven dispatch of many small GPU kernels, so its cost is mostly
    fixed overhead (and CPU scheduling when other work loads the machine);
    six clips in one batch cost about 1.2x one clip.

Each batch is seeded with a value derived from its member files and applied to
MLX's sampler. manifest.json records that seed and the batch's ordered member
list: generating the same batch with the same seed reproduces the clips.

Each finished WAV is committed on its own (`audio: add <file>`); manifest.json
is rewritten after every clip and committed last. A re-run skips files whose
manifest entry matches the current prompt, duration, model, and dtype.

Run from the repository root:  python3 scripts/generate_audio_assets.py
(it re-runs itself under the mlx-audiocraft tool's Python when needed).
Options: --only NAME[,NAME...]  regenerate just these files
         --no-commit            write files but do not commit
"""

import argparse
import json
import os
import subprocess
import sys
import time
import zlib
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, List, Tuple

TOOL_PYTHON = Path.home() / ".local/share/uv/tools/mlx-audiocraft/bin/python"

ASSETS_ROOT = Path("Assets/audio")
SFX_DIR = ASSETS_ROOT / "sfx"
MANIFEST_PATH = ASSETS_ROOT / "manifest.json"

MODEL = "facebook/audiogen-medium"
TOOL = "mlx-audiocraft AudioGen (audiogen-mlx)"
DTYPE = "float16"
TOP_K = 250
TEMPERATURE = 1.0
CFG_COEF = 3.0

# (file, prompt, duration in seconds). Prompts are the goal's table verbatim.
SFX_ASSETS: List[Tuple[str, str, float]] = [
    ("explosion_small.wav", "small explosion, dirt rumble, short", 2.0),
    ("explosion_large.wav", "large explosion, deep bass, shockwave", 4.0),
    ("water_splash.wav", "water splash, droplets, short", 1.5),
    ("water_flow.wav", "water flowing, stream, loopable", 5.0),
    ("fire_crackle.wav", "fire crackling, flames, loopable", 5.0),
    ("acid_sizzle.wav", "acid sizzling, bubbling, corrosive", 3.0),
    ("rock_crumble.wav", "rock crumbling, debris falling", 3.0),
    ("sand_shift.wav", "sand shifting, granular, soft", 2.5),
    ("magic_cast.wav", "magic sparkle, spell cast, ethereal", 2.0),
    ("spell_hit.wav", "magic impact, arcane pop", 1.5),
    ("player_hurt.wav", "female player grunt, short impact", 1.0),
    ("player_death.wav", "female player death, heavy thud", 2.5),
    ("item_pickup.wav", "item pickup, bright chime", 1.0),
    ("flask_collect.wav", "liquid pour into flask, glass clink", 2.0),
    ("flask_pour.wav", "liquid pour out, splash", 2.0),
    ("flask_throw.wav", "glass throw, whoosh", 1.5),
    ("door_open.wav", "stone door creak open, heavy", 2.5),
    ("door_close.wav", "stone door slam shut, heavy", 2.0),
    ("lava_bubble.wav", "lava bubbling, deep rumble, loopable", 5.0),
    ("gas_hiss.wav", "gas hissing, high pressure", 3.0),
    ("steam_hiss.wav", "steam venting, hot hiss", 3.0),
    ("electric_zap.wav", "electric zap, crackle, short", 1.0),
]


def seed_for(batch: List[str]) -> int:
    return zlib.crc32(",".join(batch).encode()) & 0x7FFFFFFF


def ensure_tool_interpreter() -> None:
    """Re-run under the mlx-audiocraft tool's Python if MLX is not importable."""
    try:
        import mlx_audiocraft  # noqa: F401
        return
    except ImportError:
        pass
    # The tool's python is a venv symlink to a system interpreter, so compare
    # the venv prefix, not the resolved executable.
    if not TOOL_PYTHON.exists() or Path(sys.prefix).resolve() == TOOL_PYTHON.parent.parent.resolve():
        sys.exit(f"ERROR: mlx_audiocraft is not importable and {TOOL_PYTHON} cannot provide it. "
                 "Install it with: uv tool install mlx-audiocraft")
    os.execv(str(TOOL_PYTHON), [str(TOOL_PYTHON), *sys.argv])


def load_model():
    """Load AudioGen once, with the LM at checkpoint precision (see module doc)."""
    import mlx.core as mx
    import numpy as np
    import mlx_audiocraft.utils.weight_convert as weight_convert
    from mlx_audiocraft.models import AudioGen

    def to_numpy_native(state_dict: dict, dtype=None) -> dict:
        result = {}
        for key, value in state_dict.items():
            if hasattr(value, "numpy"):
                result[key] = value.cpu().numpy()
            elif isinstance(value, np.ndarray):
                result[key] = value
        return result

    weight_convert.to_numpy = to_numpy_native
    model = AudioGen.get_pretrained(MODEL)
    model.lm.set_dtype(getattr(mx, DTYPE))
    model.compression_model.set_dtype(mx.float32)
    mx.eval(model.lm.parameters(), model.compression_model.parameters())
    mx.clear_cache()
    return model


def load_manifest() -> List[Dict[str, Any]]:
    if not MANIFEST_PATH.exists():
        return []
    with open(MANIFEST_PATH) as f:
        return json.load(f)  # corrupt JSON is a hard error, never an empty manifest


def write_manifest(entries: List[Dict[str, Any]]) -> None:
    order = {name: i for i, (name, _, _) in enumerate(SFX_ASSETS)}
    entries = sorted(entries, key=lambda e: order[Path(e["file"]).name])
    tmp = MANIFEST_PATH.with_suffix(".tmp")
    with open(tmp, "w") as f:
        json.dump(entries, f, indent=2)
        f.write("\n")
    tmp.replace(MANIFEST_PATH)


def is_current(entry: Dict[str, Any], prompt: str, duration: float) -> bool:
    return (entry.get("prompt") == prompt and entry.get("target_duration") == duration
            and entry.get("model") == MODEL and entry.get("dtype") == DTYPE
            and "error" not in entry)


def git_commit(path: Path, message: str) -> None:
    subprocess.run(["git", "add", "--", str(path)], check=True)
    subprocess.run(["git", "commit", "-q", "-m", message, "--", str(path)], check=True)


def main() -> int:
    parser = argparse.ArgumentParser(description="Generate Noirpx SFX with AudioGen on MLX.")
    parser.add_argument("--only", default="", help="comma-separated file names to regenerate")
    parser.add_argument("--no-commit", action="store_true", help="write files but do not commit")
    args = parser.parse_args()

    only = {n.strip() for n in args.only.split(",") if n.strip()}
    unknown = only - {name for name, _, _ in SFX_ASSETS}
    if unknown:
        print(f"ERROR: unknown file(s) in --only: {sorted(unknown)}")
        return 1

    ensure_tool_interpreter()
    import mlx.core as mx
    import numpy as np
    import soundfile as sf

    SFX_DIR.mkdir(parents=True, exist_ok=True)
    manifest = {e["file"]: e for e in load_manifest()}

    todo = []
    for name, prompt, duration in SFX_ASSETS:
        rel = f"sfx/{name}"
        if only:
            if name in only:
                todo.append((name, prompt, duration))
        elif (SFX_DIR / name).exists() and rel in manifest and is_current(manifest[rel], prompt, duration):
            print(f"skip {name} (current)")
        else:
            todo.append((name, prompt, duration))

    if not todo:
        print("Nothing to generate.")
        return 0

    t0 = time.time()
    model = load_model()
    print(f"Model ready in {time.time() - t0:.1f}s ({mx.get_active_memory() / 1e9:.1f} GB "
          f"resident). Generating {len(todo)} clip(s).", flush=True)

    batches: Dict[float, List[Tuple[str, str]]] = {}
    for name, prompt, duration in todo:
        batches.setdefault(duration, []).append((name, prompt))

    done = 0
    for duration, members in sorted(batches.items()):
        names = [name for name, _ in members]
        seed = seed_for(names)
        mx.random.seed(seed)
        model.set_generation_params(duration=duration, top_k=TOP_K,
                                    temperature=TEMPERATURE, cfg_coef=CFG_COEF)
        started = time.time()
        wavs = np.array(model.generate([prompt for _, prompt in members]))  # [B, C, T]
        mx.clear_cache()
        if not np.isfinite(wavs).all():
            print(f"ERROR: batch {names}: generated non-finite samples")
            return 1
        print(f"batch of {len(members)} x {duration:.1f}s in {time.time() - started:.1f}s",
              flush=True)
        for (name, prompt), wav in zip(members, wavs):
            rel = f"sfx/{name}"
            path = SFX_DIR / name
            wav = wav.T  # [samples, channels]
            if wav.shape[1] == 1:
                wav = wav[:, 0]
            sf.write(str(path), np.clip(wav, -1.0, 1.0), model.sample_rate, subtype="PCM_16")
            info = sf.info(str(path))
            manifest[rel] = {
                "file": rel,
                "prompt": prompt,
                "tool": TOOL,
                "model": MODEL,
                "dtype": DTYPE,
                "seed": seed,
                "seed_source": "crc32 of the batch's file names, applied with mlx.core.random.seed",
                "batch": names,
                "top_k": TOP_K,
                "temperature": TEMPERATURE,
                "cfg_coef": CFG_COEF,
                "target_duration": duration,
                "duration": info.frames / info.samplerate,
                "sample_rate": info.samplerate,
                "channels": info.channels,
                "date": datetime.now(timezone.utc).isoformat().replace("+00:00", "Z"),
                "loop_verified": False,
            }
            write_manifest(list(manifest.values()))
            done += 1
            print(f"  [{done}/{len(todo)}] {name}: {info.frames / info.samplerate:.2f}s", flush=True)
            if not args.no_commit:
                git_commit(path, f"audio: add {name}")

    if not args.no_commit:
        git_commit(MANIFEST_PATH, "audio: add manifest.json")
    print(f"Done in {time.time() - t0:.1f}s.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
