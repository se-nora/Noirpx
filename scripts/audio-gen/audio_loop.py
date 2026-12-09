"""
Numpy-only audio helpers shared by the generators: alignment, seamless loop
construction and WAV output. Audio arrays are float32, shape (n,) for mono or
(n, channels) for multi-channel.
"""
import os
import wave

import numpy as np


def correlate_valid(search: np.ndarray, ref: np.ndarray) -> np.ndarray:
    """FFT cross-correlation, 'valid' mode: out[k] = sum_i search[i + k] * ref[i]."""
    n = len(search) + len(ref) - 1
    nfft = 1 << (n - 1).bit_length()
    spec = np.fft.rfft(search, nfft) * np.conj(np.fft.rfft(ref, nfft))
    return np.fft.irfft(spec, nfft)[: len(search) - len(ref) + 1]


def best_lag(ref: np.ndarray, search: np.ndarray) -> int:
    """Offset into `search` where `ref` matches best (normalized cross-correlation)."""
    corr = correlate_valid(search.astype(np.float64), ref.astype(np.float64))
    # normalize by local energy of `search` so loud passages don't win by default
    sq = np.concatenate([[0.0], np.cumsum(search.astype(np.float64) ** 2)])
    energy = np.sqrt(np.maximum(sq[len(ref):] - sq[: len(sq) - len(ref)], 1e-12))
    return int(np.argmax(corr / energy))


def onset_envelope(x: np.ndarray, hop: int = 256, win: int = 1024) -> np.ndarray:
    """Cheap onset-strength curve: positive slope of the log-RMS envelope."""
    n = max(1, 1 + (len(x) - win) // hop)
    idx = np.arange(win)[None, :] + hop * np.arange(n)[:, None]
    rms = np.sqrt(np.mean(x[idx] ** 2, axis=1) + 1e-10)
    env = np.diff(np.log(rms), prepend=np.log(rms[0]))
    return np.maximum(env, 0.0)


def to_mono(audio: np.ndarray) -> np.ndarray:
    return audio if audio.ndim == 1 else audio.mean(axis=1)


def find_loop_cut(mono: np.ndarray, target: int, xfade: int, search: int,
                  sr: int) -> tuple[int, float]:
    """
    Pick the loop length `cut` within ±search of `target` so that the segment right
    after the cut (which gets blended over the start) has onsets/beats aligned with
    the start, then refine to sample precision for phase alignment.
    """
    if len(mono) < target + search + xfade:
        raise ValueError("not enough audio after the target length for the loop tail")
    hop = 256
    env = onset_envelope(mono, hop=hop)
    n = max(1, xfade // hop)
    head = env[:n]
    head = (head - head.mean()) / (head.std() + 1e-8)

    best_c, best_score = target, -np.inf
    for c in range((target - search) // hop, (target + search) // hop + 1):
        seg = env[c:c + n]
        if len(seg) < n:
            break
        seg = (seg - seg.mean()) / (seg.std() + 1e-8)
        score = float(np.dot(head, seg)) / n
        score -= 0.05 * abs(c * hop - target) / max(search, 1)  # prefer staying near target
        if score > best_score:
            best_score, best_c = score, c * hop

    fine = min(xfade, sr // 2)
    lo = max(0, best_c - hop)
    cut = lo + best_lag(mono[:fine], mono[lo:best_c + hop + fine])
    return cut, best_score


def apply_loop(audio: np.ndarray, cut: int, xfade: int) -> np.ndarray:
    """
    audio[:cut] with its first `xfade` samples replaced by an equal-power blend of the
    start (fading in) and audio[cut:cut+xfade] (fading out). Playing the end runs
    straight into what used to follow it, so the wrap point is continuous.
    """
    out = audio[:cut].copy()
    t = np.linspace(0.0, 1.0, xfade, dtype=np.float32)
    if audio.ndim == 2:
        t = t[:, None]
    out[:xfade] = audio[:xfade] * np.sqrt(t) + audio[cut:cut + xfade] * np.sqrt(1.0 - t)
    return out


def make_loop(audio: np.ndarray, target: int, xfade: int, search: int, sr: int) -> np.ndarray:
    cut, score = find_loop_cut(to_mono(audio), target, xfade, search, sr)
    print(f"  -> Loop point at {cut / sr:.3f}s (target {target / sr:.3f}s, "
          f"rhythm match {score:.2f})")
    return apply_loop(audio, cut, xfade)


def normalize_peak(audio: np.ndarray, ceiling: float = 0.98) -> np.ndarray:
    peak = float(np.max(np.abs(audio))) if audio.size else 0.0
    return audio * (ceiling / peak) if peak > 0.99 else audio


def save_wav(path: str, sr: int, data: np.ndarray) -> None:
    """16-bit PCM WAV; writes a temp file then atomically replaces (Windows file locks)."""
    tmp = path + ".tmp.wav"
    channels = 1 if data.ndim == 1 else data.shape[1]
    pcm = (np.clip(data, -1.0, 1.0) * 32767.0).astype("<i2")
    with wave.open(tmp, "wb") as w:
        w.setnchannels(channels)
        w.setsampwidth(2)
        w.setframerate(sr)
        w.writeframes(pcm.tobytes())
    os.replace(tmp, path)
