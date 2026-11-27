"""Generate the game's sound effects procedurally (original, no third-party audio).

Usage: python tools/gen_sfx.py   (needs numpy) -> writes assets/sfx/*.wav
"""
import wave
from pathlib import Path

import numpy as np

SR = 22050
OUT = Path(__file__).resolve().parent.parent / "assets" / "sfx"
rng = np.random.default_rng(7)


def t(d):
    return np.arange(int(SR * d)) / SR


def env(n, attack=0.002, decay=6.0):
    x = np.arange(n) / SR
    a = np.clip(x / max(attack, 1e-4), 0, 1)
    return a * np.exp(-x * decay)


def lowpass(x, k):
    k = max(1, int(k))
    return np.convolve(x, np.ones(k) / k, mode="same")


def noise(d):
    return rng.uniform(-1, 1, int(SR * d))


def sine(f, d):
    tt = t(d)
    f = np.broadcast_to(f, tt.shape) if np.ndim(f) else np.full(tt.shape, f)
    return np.sin(2 * np.pi * np.cumsum(f) / SR)


def save(name, x, gain=0.9):
    x = np.asarray(x, dtype=np.float64)
    peak = np.max(np.abs(x)) or 1.0
    x = np.tanh(x / peak * 1.4) / np.tanh(1.4) * gain
    data = (x * 32767).astype(np.int16).tobytes()
    with wave.open(str(OUT / f"{name}.wav"), "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes(data)


def gunshot(d, lp, thump_f, decay, crack=1.0):
    n = noise(d)
    body = lowpass(n, lp) * env(len(n), 0.001, decay)
    hi = n * env(len(n), 0.0005, decay * 4) * 0.5 * crack
    th = sine(np.linspace(thump_f, thump_f * 0.4, len(n)), d) * env(len(n), 0.001, decay * 1.5)
    return body * 1.2 + hi + th * 0.9


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    save("pistol", gunshot(0.35, 6, 160, 14))
    save("shotgun", gunshot(0.7, 14, 90, 7) + 0.4 * np.concatenate([np.zeros(int(SR * 0.05)), gunshot(0.65, 30, 60, 6)]))
    save("smg", gunshot(0.16, 4, 200, 26), 0.75)
    save("enemy_shot", gunshot(0.3, 5, 220, 16) * 0.8, 0.7)
    s = sine(np.linspace(1800, 300, int(SR * 0.22)), 0.22) * env(int(SR * 0.22), 0.002, 12)
    save("zap", s + 0.2 * noise(0.22) * env(int(SR * 0.22), 0.001, 30), 0.6)
    sw = lowpass(noise(0.28), 10) * np.sin(np.linspace(0, np.pi, int(SR * 0.28))) ** 2
    save("swing", sw, 0.6)
    m = sum(sine(f, 0.5) * env(int(SR * 0.5), 0.001, dcy) for f, dcy in ((830, 9), (1370, 12), (2210, 16), (3150, 22)))
    save("clank", m + 0.5 * noise(0.5) * env(int(SR * 0.5), 0.0005, 60), 0.6)
    save("hit_metal", m[: int(SR * 0.25)] + noise(0.25) * env(int(SR * 0.25), 0.0005, 50), 0.55)
    hf = lowpass(noise(0.2), 20) * env(int(SR * 0.2), 0.001, 22) + sine(90, 0.2) * env(int(SR * 0.2), 0.001, 25)
    save("hit_flesh", hf, 0.7)
    save("hurt", lowpass(noise(0.3), 25) * env(int(SR * 0.3), 0.003, 12) + sine(np.linspace(140, 70, int(SR * .3)), 0.3) * env(int(SR * .3), .002, 10), 0.8)
    roar_t = 1.1
    saw = (np.cumsum(np.full(int(SR * roar_t), 55 / SR) * (1 + 0.3 * np.sin(np.linspace(0, 20, int(SR * roar_t))))) % 1.0) * 2 - 1
    save("roar", lowpass(saw + 0.6 * noise(roar_t), 8) * np.sin(np.linspace(0, np.pi, int(SR * roar_t))) ** 0.5, 0.85)
    save("smash", gunshot(0.6, 40, 70, 8) + 0.5 * m[: int(SR * 0.6)] if len(m) >= int(SR * 0.6) else gunshot(0.6, 40, 70, 8), 0.9)
    dr = sine(np.linspace(900, 80, int(SR * 0.9)), 0.9) * env(int(SR * 0.9), 0.002, 4)
    save("death_robot", dr + noise(0.9) * env(int(SR * 0.9), 0.001, 5) * 0.6 * (rng.random(int(SR * 0.9)) > 0.7), 0.8)
    save("death_human", lowpass(noise(0.6), 30) * env(int(SR * 0.6), 0.01, 6) + sine(np.linspace(180, 60, int(SR * 0.6)), 0.6) * env(int(SR * 0.6), 0.01, 5), 0.7)
    a = np.concatenate([sine(660, 0.07), sine(990, 0.12)])
    save("pickup", a * env(len(a), 0.002, 8), 0.5)
    b = np.concatenate([sine(1200, 0.06), np.zeros(int(SR * 0.04)), sine(1600, 0.08)])
    save("terminal", b * 0.8, 0.4)
    save("deny", np.concatenate([sine(220, 0.12), np.zeros(int(SR * 0.03)), sine(160, 0.2)]) * 0.9, 0.45)
    dn = lowpass(noise(1.0), 40) * np.sin(np.linspace(0, np.pi, int(SR))) + 0.5 * sine(np.linspace(60, 140, int(SR)), 1.0) * np.sin(np.linspace(0, np.pi, int(SR)))
    save("door", dn, 0.6)
    save("reload", np.concatenate([m[: int(SR * 0.06)] * 0.6, np.zeros(int(SR * 0.25)), m[: int(SR * 0.08)]]), 0.45)
    save("empty", m[: int(SR * 0.05)] * env(int(SR * 0.05), 0.0005, 80), 0.35)
    save("switch", lowpass(noise(0.12), 6) * env(int(SR * 0.12), 0.001, 30), 0.35)
    al = np.concatenate([sine(np.linspace(600, 900, int(SR * 0.4)), 0.4), sine(np.linspace(900, 600, int(SR * 0.4)), 0.4)])
    save("alarm", al * 0.8, 0.45)
    save("beep", sine(1000, 0.09) * env(int(SR * 0.09), 0.002, 10), 0.4)
    save("alert", np.concatenate([sine(880, 0.08), sine(1320, 0.12)]) * 0.8, 0.4)
    save("rifle", gunshot(0.9, 10, 110, 6, crack=1.6), 0.95)
    dp = 1.0
    tp = t(dp)
    whine = (np.sin(2 * np.pi * (880 * tp + 30 * np.sin(2 * np.pi * 6 * tp) / (2 * np.pi * 6))) * 0.5
             + np.sin(2 * np.pi * 1320 * tp) * 0.25 + np.sin(2 * np.pi * 440 * tp) * 0.3)
    save("phaser", whine + 0.15 * lowpass(noise(dp), 3), 0.45)
    # Ambient: 6s seamless-ish loop of hum, harmonics and air.
    d = 6.0
    tt = t(d)
    hum = 0.5 * np.sin(2 * np.pi * 50 * tt) + 0.25 * np.sin(2 * np.pi * 100 * tt) + 0.1 * np.sin(2 * np.pi * 150 * tt)
    air = lowpass(noise(d), 60) * (0.6 + 0.4 * np.sin(2 * np.pi * tt / d))
    drone = 0.2 * np.sin(2 * np.pi * 37 * tt + 2 * np.sin(2 * np.pi * 0.5 * tt))
    save("ambient", hum * 0.5 + air * 1.5 + drone, 0.35)
    print("wrote", len(list(OUT.glob("*.wav"))), "sounds to", OUT)


if __name__ == "__main__":
    main()
