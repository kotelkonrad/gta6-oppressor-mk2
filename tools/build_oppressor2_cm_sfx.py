"""Synthesizes authentic-feeling Oppressor Mk II Flares & Chaff WAV SFX.

Generates 32 kHz mono PCM16 WAV files into `oppressor_mk2_sfx/`:
- `cm_flare.wav`: staggered dual pneumatic tube launches + magnesium flare hiss.
- `cm_chaff.wav`: crisp metallic foil burst + brief electronic radar-jammer chirp.
"""

from __future__ import annotations

import math
import random
import struct
import wave
from pathlib import Path

SR = 32000


def write_pcm16_wav(path: Path, samples: list[float]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    peak = max((abs(s) for s in samples), default=1.0)
    scale = 0.88 / max(1e-6, peak)
    ints = [max(-32767, min(32767, int(round(s * scale * 32767.0)))) for s in samples]
    raw = struct.pack(f"<{len(ints)}h", *ints)
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SR)
        wf.writeframes(raw)


def synth_flare() -> list[float]:
    rng = random.Random(42)
    dur = 0.85
    n = int(dur * SR)
    out = [0.0] * n
    lp = 0.0
    hp_prev = 0.0
    for i in range(n):
        t = i / SR
        sig = 0.0
        # Dual pneumatic cartridge pops at t=0.00 and t=0.06
        for t0, f0 in ((0.0, 210.0), (0.065, 235.0)):
            dt = t - t0
            if 0.0 <= dt < 0.14:
                freq = f0 * math.exp(-dt * 18.0) + 55.0
                env = math.exp(-dt * 32.0) * min(1.0, dt / 0.002)
                sig += 0.85 * env * math.sin(2.0 * math.pi * freq * dt)

        # Magnesium flare hiss + crackle
        w = rng.uniform(-1.0, 1.0)
        lp += (w - lp) * 0.35
        crackle = 1.0 + (0.7 if (i % 193 < 6 and t < 0.65) else 0.0)
        hiss_env = min(1.0, max(0.0, (t - 0.01) / 0.03)) * math.exp(-max(0.0, t - 0.05) * 3.1)
        hiss = (w - hp_prev) * 0.45 + lp * 0.25
        hp_prev = w * 0.6 + hp_prev * 0.4
        sig += 0.65 * hiss_env * crackle * hiss
        out[i] = sig
    return out


def synth_chaff() -> list[float]:
    rng = random.Random(99)
    dur = 0.65
    n = int(dur * SR)
    out = [0.0] * n
    prev = 0.0
    for i in range(n):
        t = i / SR
        # Sharp canister burst pop
        pop = 0.9 * math.exp(-t * 48.0) * min(1.0, t / 0.0015) * math.sin(2.0 * math.pi * (340.0 * math.exp(-t * 25.0)) * t)
        # Shimmering metallic foil scatter (high-passed noise)
        w = rng.uniform(-1.0, 1.0)
        hp = w - prev
        prev = w * 0.82
        shimmer = 0.55 + 0.45 * math.sin(2.0 * math.pi * 22.0 * t)
        foil_env = math.exp(-t * 4.5) * min(1.0, t / 0.008)
        # Subtle radar-jammer double electronic chirp
        chirp = 0.0
        for t0, f0, f1 in ((0.08, 1650.0, 1180.0), (0.20, 1480.0, 980.0)):
            dt = t - t0
            if 0.0 <= dt < 0.11:
                freq = f0 + (f1 - f0) * (dt / 0.11)
                cenv = math.sin(math.pi * dt / 0.11)
                chirp += 0.30 * cenv * math.sin(2.0 * math.pi * freq * dt)
        out[i] = pop + 0.55 * foil_env * shimmer * hp + chirp
    return out


def main() -> None:
    root = Path(__file__).resolve().parent.parent
    sfx_dir = root / "oppressor_mk2_sfx"
    write_pcm16_wav(sfx_dir / "cm_flare.wav", synth_flare())
    write_pcm16_wav(sfx_dir / "cm_chaff.wav", synth_chaff())
    print("Generated cm_flare.wav and cm_chaff.wav in", sfx_dir)


if __name__ == "__main__":
    main()
