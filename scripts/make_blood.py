"""Makes the blood that flies through the air when a player is hit (needs numpy):

    python scripts/make_blood.py [output folder]

  bloodspray.spr  10 frames 128x128: the burst at the hit point, played once in ~0.25 s
  blood.spr        9 frames 16x16: the small drops thrown around (the game picks a random frame)

Same frame counts as the game's own files (valve/sprites), because the engine derives the speed from
them. The frame size decides the size on screen: the game's burst is 64x64; this one is 128x128 with
the blood reaching ~70% of the way to the edge, so it looks about 1.4 times bigger. The originals have hard on/off pixels; these use the
"indexalpha" format: pixel value = opacity, one color for the whole sprite (last palette entry),
which the engine multiplies with its blood red. DARK sets how dark that red gets (255 = brightest).
Blood on walls is not here: those are the {blood* decals in czero_addon/decals.wad.
"""
import os, struct, sys
import numpy as np

DARK = 150
SOLID = .8     # opacity of the thickest part of the burst: below 1 so the enemy stays visible behind it
SS = 6          # drawn this many times larger, then averaged down

def write_spr(path, frames):
    n = frames[0].shape[0]
    out = struct.pack('<4siiifiiifi', b'IDSP', 2, 2, 2, (2 * (n / 2) ** 2) ** .5, n, n, len(frames), 0.0, 1)
    pal = bytes(v for i in range(256) for v in (i, i, i))[:-3] + bytes([DARK] * 3)
    out += struct.pack('<H', 256) + pal
    for f in frames:
        out += struct.pack('<iiiii', 0, -n // 2, n // 2, n, n) + (f * 255).round().astype(np.uint8).tobytes()
    open(path, 'wb').write(out)

def drop(dens, x, y, dx, dy, r, length, strength):
    """Adds one drop: round head at x,y with a tail thinning out against its direction dx,dy."""
    n = dens.shape[0]
    pad = r * 3 + length
    x0, x1 = int(max(0, x - pad)), int(min(n, x + pad + 1))
    y0, y1 = int(max(0, y - pad)), int(min(n, y + pad + 1))
    if x0 >= x1 or y0 >= y1: return
    yy, xx = np.mgrid[y0:y1, x0:x1]
    px, py = xx - x, yy - y
    along = np.clip(-(px * dx + py * dy), 0, length)            # 0 = head, length = end of tail
    dist = np.hypot(px + along * dx, py + along * dy)
    rad = r * (1 - .8 * along / max(length, 1e-6))
    dens[y0:y1, x0:x1] += strength * np.clip((rad - dist) / (r * .5) + .5, 0, 1)

def shrink(a):
    n = a.shape[0] // SS
    return a.reshape(n, SS, n, SS).mean((1, 3))

def noise(rng, n, cells):
    """Smooth random field 0..1."""
    g = rng.random((cells + 1, cells + 1)); t = np.linspace(0, cells, n, endpoint=False)
    i = t.astype(int); f = t - i; f = f * f * (3 - 2 * f)
    a = g[i][:, i] * (1 - f) + g[i][:, i + 1] * f; b = g[i + 1][:, i] * (1 - f) + g[i + 1][:, i + 1] * f
    return a * (1 - f[:, None]) + b * f[:, None]

def spray(seed=11, size=128, count=10):
    rng = np.random.default_rng(seed); n = size * SS; c = n / 2
    jets = rng.uniform(0, 2 * np.pi, 9); power = rng.uniform(.45, 1, 9)
    parts = []
    for _ in range(620):
        j = rng.integers(9)
        ang = jets[j] + rng.normal(0, .17) if rng.random() < .72 else rng.uniform(0, 2 * np.pi)
        speed = power[j] * rng.beta(1.5, 1.7)
        parts.append((ang, speed, rng.uniform(.28, 1.0) ** 2 * 1.9 * (1.25 - .7 * speed), rng.uniform(.4, 1)))
    cloud = noise(rng, n, 7) * .6 + noise(rng, n, 17) * .4
    yy, xx = np.mgrid[:n, :n]; rr = np.hypot(xx - c, yy - c) / n
    frames = []
    for k in range(count):
        t = (k + .7) / count
        reach = 1 - np.exp(-3.4 * t)                            # fast at first, then air drag
        dens = np.zeros((n, n))
        for ang, speed, r, life in parts:
            d = speed * reach * .5 * n * .74
            fade = np.clip((life + .25 - t) / .3, 0, 1)
            if fade <= 0: continue
            tail = speed * n * .13 * np.exp(-3.0 * t)
            drop(dens, c + np.cos(ang) * d, c + np.sin(ang) * d, np.cos(ang), np.sin(ang),
                 r * SS * (1 - .3 * t), tail, 1.25 * fade)
        width = .045 + .14 * reach                              # fine mist around the hit point
        mist = np.exp(-(rr / width) ** 2) * np.clip(cloud * 2.3 - .55, 0, 1.4) * 1.5 * (1 - t) ** 1.4
        core = np.exp(-(rr / (.04 + .05 * t)) ** 2) * 2 * max(0, 1 - 2.6 * t)
        a = 1 - np.exp(-(dens + mist + core))
        a *= np.clip((.5 - rr) / .05, 0, 1)                     # nothing may touch the sprite's edge
        frames.append(shrink(a) * SOLID * min(1, (1 - t) * 2 + .05))
    return frames

def drops(seed=5, size=16, count=9):
    rng = np.random.default_rng(seed); n = size * SS; frames = []
    for k in range(count):
        dens = np.zeros((n, n)); ang = rng.uniform(0, 2 * np.pi)
        for i in range(1 + k % 3 + 4):
            big = i == 0
            a = ang + rng.normal(0, .3); d = (0 if big else rng.uniform(2.2, 5.5)) * SS
            side = rng.uniform(0, 2 * np.pi)
            drop(dens, n / 2 + np.cos(side) * d, n / 2 + np.sin(side) * d, np.cos(a), np.sin(a),
                 (rng.uniform(1.15, 1.7) if big else rng.uniform(.45, .85)) * SS,
                 (rng.uniform(3, 6) if big else rng.uniform(0, 1.6)) * SS, 2.2)
        frames.append(shrink(1 - np.exp(-dens)))
    return frames

if __name__ == '__main__':
    here = os.path.dirname(os.path.abspath(__file__))
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(here, '..', 'mod_pack', 'czero_addon', 'sprites')
    write_spr(os.path.join(out, 'bloodspray.spr'), spray())
    write_spr(os.path.join(out, 'blood.spr'), drops())
