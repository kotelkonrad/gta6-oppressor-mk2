"""Prepares authentic GTA V Oppressor Mk II & missile lock-on WAV files for VISE.

Reads local extracted GTA V WAVs from `assets_gtav/exported/audio/` and
`assets_gtav/exported/audio_gtav_extra/`, resamples to 32000 Hz mono PCM16,
applies anti-click fades / seamless overlap-crossfade looping, and normalizes
loudness cleanly to `oppressor_mk2_sfx/*.wav`.
"""
import math
import os
import struct
import wave


TARGET_SR = 32000


def read_wav_mono_float(path: str) -> tuple[int, list[float]]:
    with wave.open(path, 'rb') as wf:
        ch = wf.getnchannels()
        sw = wf.getsampwidth()
        sr = wf.getframerate()
        n = wf.getnframes()
        raw = wf.readframes(n)
    if sw != 2:
        raise ValueError(f'{path}: expected 16-bit PCM, got {sw * 8}-bit')
    total_vals = len(raw) // 2
    vals = struct.unpack(f'<{total_vals}h', raw)
    if ch == 1:
        samples = [v / 32768.0 for v in vals]
    else:
        samples = []
        for i in range(0, total_vals, ch):
            samples.append(sum(vals[i:i + ch]) / (ch * 32768.0))
    return sr, samples


def resample_linear(samples: list[float], src_sr: int, dst_sr: int) -> list[float]:
    if src_sr == dst_sr or not samples:
        return list(samples)
    ratio = src_sr / float(dst_sr)
    out_len = max(1, int(round(len(samples) * (dst_sr / float(src_sr)))))
    out = [0.0] * out_len
    last = len(samples) - 1
    for i in range(out_len):
        pos = i * ratio
        idx = int(pos)
        if idx >= last:
            out[i] = samples[last]
        else:
            frac = pos - idx
            out[i] = samples[idx] * (1.0 - frac) + samples[idx + 1] * frac
    return out


def apply_fade(samples: list[float], fade_in_s: float, fade_out_s: float, sr: int = TARGET_SR) -> list[float]:
    out = list(samples)
    n = len(out)
    fi = min(n // 2, int(round(fade_in_s * sr)))
    fo = min(n // 2, int(round(fade_out_s * sr)))
    for i in range(fi):
        g = 0.5 - 0.5 * math.cos(math.pi * (i + 1) / float(max(1, fi)))
        out[i] *= g
    for i in range(fo):
        g = 0.5 - 0.5 * math.cos(math.pi * (i + 1) / float(max(1, fo)))
        out[n - 1 - i] *= g
    return out


def make_crossfade_loop(samples: list[float], crossfade_s: float, sr: int = TARGET_SR) -> list[float]:
    cf = int(round(crossfade_s * sr))
    if cf <= 0 or len(samples) <= cf * 2:
        return apply_fade(samples, 0.01, 0.01, sr)
    body_len = len(samples) - cf
    out = list(samples[:body_len])
    for i in range(cf):
        t = (i + 0.5) / float(cf)
        # Equal-power crossfade between tail of clip and head of clip
        w_head = math.sin(t * math.pi * 0.5)
        w_tail = math.cos(t * math.pi * 0.5)
        out[i] = samples[i] * w_head + samples[body_len + i] * w_tail
    return out


def normalize_rms_with_peak_cap(samples: list[float], target_rms_db: float, peak_cap_db: float) -> list[float]:
    if not samples:
        return []
    rms = math.sqrt(sum(s * s for s in samples) / float(len(samples)))
    peak = max(abs(s) for s in samples)
    if rms < 1e-9 or peak < 1e-9:
        return list(samples)
    target_rms = 10.0 ** (target_rms_db / 20.0)
    peak_cap = 10.0 ** (peak_cap_db / 20.0)
    gain = target_rms / rms
    if peak * gain > peak_cap:
        gain = peak_cap / peak
    return [max(-0.9999, min(0.9999, s * gain)) for s in samples]


def write_wav_mono_pcm16(path: str, samples: list[float], sr: int = TARGET_SR) -> dict:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    pcm = [max(-32767, min(32767, int(round(s * 32767.0)))) for s in samples]
    raw = struct.pack(f'<{len(pcm)}h', *pcm)
    with wave.open(path, 'wb') as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sr)
        wf.writeframes(raw)
    rms = math.sqrt(sum(s * s for s in samples) / float(max(1, len(samples))))
    peak = max((abs(s) for s in samples), default=0.0)
    rms_db = 20.0 * math.log10(max(1e-9, rms))
    peak_db = 20.0 * math.log10(max(1e-9, peak))
    return {
        'path': path,
        'duration_s': len(samples) / float(sr),
        'sr': sr,
        'rms_dbfs': round(rms_db, 2),
        'peak_dbfs': round(peak_db, 2),
    }


def main():
    base_dir = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    op2_dir = os.path.join(base_dir, 'assets_gtav', 'exported', 'audio')
    extra_dir = os.path.join(base_dir, 'assets_gtav', 'exported', 'audio_gtav_extra')
    out_dir = os.path.join(base_dir, 'oppressor_mk2_sfx')

    results = []

    # 1. hover_loop.wav <- oppressor2.awc 14795BA8.wav (smooth low-key hover hum, 0.30s loop crossfade)
    sr, s_hover = read_wav_mono_float(os.path.join(op2_dir, '14795BA8.wav'))
    s_hover = resample_linear(s_hover, sr, TARGET_SR)
    s_hover = make_crossfade_loop(s_hover, 0.30, TARGET_SR)
    s_hover = normalize_rms_with_peak_cap(s_hover, -20.0, -6.0)
    results.append(write_wav_mono_pcm16(os.path.join(out_dir, 'hover_loop.wav'), s_hover))

    # 2. jet_thrust.wav <- oppressor2.awc 1B18D90B.wav (slice steady turbine body 0.65s..2.75s + 0.30s crossfade)
    sr, s_jet = read_wav_mono_float(os.path.join(op2_dir, '1B18D90B.wav'))
    s_jet = resample_linear(s_jet, sr, TARGET_SR)
    i0 = min(len(s_jet), int(round(0.65 * TARGET_SR)))
    i1 = min(len(s_jet), int(round(2.75 * TARGET_SR)))
    s_jet = s_jet[i0:i1]
    s_jet = make_crossfade_loop(s_jet, 0.30, TARGET_SR)
    s_jet = normalize_rms_with_peak_cap(s_jet, -17.0, -5.0)
    results.append(write_wav_mono_pcm16(os.path.join(out_dir, 'jet_thrust.wav'), s_jet))

    # 3. boost.wav <- oppressor2.awc 0BDCF53B.wav (full Oppressor Mk II rocket boost + spindown)
    sr, s_boost = read_wav_mono_float(os.path.join(op2_dir, '0BDCF53B.wav'))
    s_boost = resample_linear(s_boost, sr, TARGET_SR)
    s_boost = apply_fade(s_boost, 0.004, 0.030, TARGET_SR)
    s_boost = normalize_rms_with_peak_cap(s_boost, -12.0, -1.5)
    results.append(write_wav_mono_pcm16(os.path.join(out_dir, 'boost.wav'), s_boost))

    # 4. missile.wav <- WEAPONS_PLAYER.rpf/spl_rpg_player.awc 0DEE471F.wav (real RPG/homing launch)
    sr, s_mis = read_wav_mono_float(os.path.join(extra_dir, '0DEE471F.wav'))
    s_mis = resample_linear(s_mis, sr, TARGET_SR)
    s_mis = apply_fade(s_mis, 0.003, 0.025, TARGET_SR)
    s_mis = normalize_rms_with_peak_cap(s_mis, -13.0, -1.5)
    results.append(write_wav_mono_pcm16(os.path.join(out_dir, 'missile.wav'), s_mis))

    # 5. lock_beep.wav <- RESIDENT.rpf/vehicles.awc 0B587975.wav (crisp 0.14s middle trim, 6ms fades)
    sr, s_beep = read_wav_mono_float(os.path.join(extra_dir, '0B587975.wav'))
    s_beep = resample_linear(s_beep, sr, TARGET_SR)
    beep_len = int(round(0.14 * TARGET_SR))
    mid = max(0, (len(s_beep) - beep_len) // 2)
    s_beep = s_beep[mid:mid + beep_len]
    s_beep = apply_fade(s_beep, 0.006, 0.006, TARGET_SR)
    s_beep = normalize_rms_with_peak_cap(s_beep, -15.0, -4.0)
    results.append(write_wav_mono_pcm16(os.path.join(out_dir, 'lock_beep.wav'), s_beep))

    # 6. lock_solid.wav <- RESIDENT.rpf/vehicles.awc 0B65A1E4.wav (~0.46s crisp double-pulse)
    sr, s_solid = read_wav_mono_float(os.path.join(extra_dir, '0B65A1E4.wav'))
    s_solid = resample_linear(s_solid, sr, TARGET_SR)
    burst = apply_fade(s_solid, 0.005, 0.005, TARGET_SR)
    gap = [0.0] * int(round(0.035 * TARGET_SR))
    s_lock_double = burst + gap + burst
    s_lock_double = normalize_rms_with_peak_cap(s_lock_double, -14.0, -3.0)
    results.append(write_wav_mono_pcm16(os.path.join(out_dir, 'lock_solid.wav'), s_lock_double))

    for r in results:
        print(
            f"{os.path.basename(r['path']):15s} "
            f"dur={r['duration_s']:.3f}s sr={r['sr']}Hz "
            f"rms={r['rms_dbfs']:.1f}dBFS peak={r['peak_dbfs']:.1f}dBFS"
        )


if __name__ == '__main__':
    main()
