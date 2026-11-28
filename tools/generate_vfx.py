"""Génère les textures d'effets des coups finals (originales, aucune image externe) dans assets/vfx/.

Usage : python tools/generate_vfx.py

Après génération : importer les PNG dans Roblox (Studio > Asset Manager > Import, ou create.roblox.com
> Images), copier chaque identifiant et le coller dans src/client/Controllers/VfxConfig.luau (TEXTURES).
Tant qu'un identifiant est vide, le jeu garde l'effet simple d'avant (aucune erreur).

Planches animées : 4 x 4 images de 256 px (ParticleEmitter.FlipbookLayout = Grid4x4).
Hasard à graine fixe : résultat identique à chaque génération.
"""

import os
import struct
import zlib

import numpy as np

OUT_DIR = os.path.join(os.path.dirname(__file__), "..", "assets", "vfx")
rng = np.random.default_rng(1212)


def save_rgba(rgba, name):
    """PNG avec transparence (rgba : hauteur x largeur x 4, valeurs 0 à 1)."""
    data = (np.clip(rgba, 0, 1) * 255 + 0.5).astype(np.uint8)
    h, w = data.shape[:2]
    raw = b"".join(b"\x00" + data[y].tobytes() for y in range(h))

    def chunk(kind, payload):
        return struct.pack(">I", len(payload)) + kind + payload + struct.pack(">I", zlib.crc32(kind + payload))

    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    os.makedirs(OUT_DIR, exist_ok=True)
    path = os.path.join(OUT_DIR, name)
    with open(path, "wb") as out:
        out.write(png)
    print(f"{name:24s} {w} x {h}  {len(png) // 1024} Ko  -> {os.path.normpath(path)}")


def grid(h, w):
    y, x = np.mgrid[0:h, 0:w]
    return (x - w / 2 + 0.5) / (h / 2), (y - h / 2 + 0.5) / (h / 2)


def smoothstep(edge0, edge1, x):
    t = np.clip((x - edge0) / (edge1 - edge0), 0, 1)
    return t * t * (3 - 2 * t)


def value_noise(h, w, cells, seed):
    """Bruit doux (interpolation de valeurs aléatoires) pour les fumées et flammes."""
    local = np.random.default_rng(seed)
    lattice = local.random((cells + 1, cells + 1))
    y = np.linspace(0, cells, h, endpoint=False)
    x = np.linspace(0, cells, w, endpoint=False)
    yi, xi = y.astype(int), x.astype(int)
    yf, xf = smoothstep(0, 1, y - yi)[:, None], smoothstep(0, 1, x - xi)[None, :]
    a = lattice[yi][:, xi]
    b = lattice[yi][:, xi + 1]
    c = lattice[yi + 1][:, xi]
    d = lattice[yi + 1][:, xi + 1]
    return (a * (1 - xf) + b * xf) * (1 - yf) + (c * (1 - xf) + d * xf) * yf


def fbm(h, w, seed, octaves=4):
    out = np.zeros((h, w))
    amp, total = 1.0, 0.0
    for octave in range(octaves):
        out += value_noise(h, w, 3 * 2 ** octave, seed + octave) * amp
        total += amp
        amp *= 0.5
    return out / total


# --- Image d'impact façon manga : traits de concentration ----------------------------------

def impact_burst(width=1280, height=720, inverted=False):
    x, y = grid(height, width)
    angle = np.arctan2(y, x)
    radius = np.sqrt(x * x + y * y)
    rays = np.zeros_like(angle)
    for _ in range(140):
        center = rng.uniform(-np.pi, np.pi)
        spread = rng.uniform(0.004, 0.02)
        start = rng.uniform(0.25, 0.6)  # les traits s'arrêtent avant le centre
        diff = np.angle(np.exp(1j * (angle - center)))
        taper = spread * smoothstep(start, 1.6, radius)
        rays = np.maximum(rays, (np.abs(diff) < taper) * smoothstep(start, start + 0.15, radius))
    ink = rays
    gray = 1 - ink if not inverted else ink
    rgba = np.zeros((height, width, 4))
    rgba[..., 0] = rgba[..., 1] = rgba[..., 2] = gray
    rgba[..., 3] = 1
    return rgba


# --- Traits de vitesse (calque transparent, centre vide) -----------------------------------

def speed_lines(size=1024):
    x, y = grid(size, size)
    angle = np.arctan2(y, x)
    radius = np.sqrt(x * x + y * y)
    alpha = np.zeros_like(angle)
    for _ in range(90):
        center = rng.uniform(-np.pi, np.pi)
        width = rng.uniform(0.003, 0.012)
        start = rng.uniform(0.45, 0.8)
        diff = np.angle(np.exp(1j * (angle - center)))
        alpha = np.maximum(alpha, (np.abs(diff) < width * radius) * smoothstep(start, start + 0.3, radius))
    rgba = np.ones((size, size, 4))
    rgba[..., 3] = alpha * 0.9
    return rgba


# --- Planches animées 4 x 4 : fumée et flamme ---------------------------------------------

def flipbook(frame_fn, cell=256):
    sheet = np.zeros((cell * 4, cell * 4, 4))
    for index in range(16):
        t = index / 15
        row, col = divmod(index, 4)
        sheet[row * cell : (row + 1) * cell, col * cell : (col + 1) * cell] = frame_fn(t, cell, index)
    return sheet


def smoke_frame(t, cell, index):
    x, y = grid(cell, cell)
    noise = fbm(cell, cell, 40 + index // 3)
    detail = fbm(cell, cell, 140 + index, octaves=5)
    rise = y + 0.25 * t  # la bouffée monte un peu
    radius = np.sqrt(x * x + rise * rise)
    size = 0.35 + 0.55 * t ** 0.7  # elle grossit vite puis s'étale
    edge = radius + (noise - 0.5) * 0.55 + (detail - 0.5) * 0.2
    shape = 1 - smoothstep(size * 0.45, size, edge)
    alpha = shape * (1 - t) ** 1.4 * (0.75 + 0.5 * detail)
    shade = 0.55 + 0.45 * smoothstep(-0.6, 0.6, -rise + detail * 0.6)  # dessus clair, dessous plus sombre
    rgba = np.ones((cell, cell, 4))
    rgba[..., 0] = rgba[..., 1] = rgba[..., 2] = shade
    rgba[..., 3] = np.clip(alpha, 0, 1)
    return rgba


def flame_frame(t, cell, index):
    x, y = grid(cell, cell)
    # le bruit monte avec le temps : la flamme lèche vers le haut
    noise = fbm(cell, cell, 90 + index, octaves=4)
    up = (1 - y) / 2  # 0 en bas, 1 en haut
    wobble = (noise - 0.5) * 0.5 * up + 0.08 * np.sin(9 * up + index * 0.9) * up
    width = 0.42 * (1 - up) ** 0.55 + 0.02  # large en bas, pointue en haut
    dx = (x - wobble) / width
    dy = (y - 0.45) / 0.55
    body = np.where(y > 0.45, np.sqrt(dx * dx + dy * dy), np.abs(dx))  # base arrondie, langue au-dessus
    shape = 1 - smoothstep(0.55, 1.0, body + (noise - 0.5) * 0.3)
    shape *= smoothstep(0.98, 0.7, up + 0.15 * t)  # la pointe s'effiloche
    heat = np.clip(1 - body, 0, 1) * (1 - 0.6 * up)  # cœur chaud en bas au centre
    rgba = np.zeros((cell, cell, 4))
    rgba[..., 0] = 1.0
    rgba[..., 1] = np.clip(0.25 + 0.95 * heat, 0, 1)
    rgba[..., 2] = np.clip(0.05 + 1.2 * heat ** 2.5, 0, 1)
    rgba[..., 3] = np.clip(shape * (1 - 0.5 * t), 0, 1)
    return rgba


# --- Étincelle « kira » et confetti --------------------------------------------------------

def kira(size=256):
    x, y = grid(size, size)
    radius = np.sqrt(x * x + y * y)
    cross = np.maximum(np.exp(-np.abs(x) * 26) * np.exp(-np.abs(y) * 2.2), np.exp(-np.abs(y) * 26) * np.exp(-np.abs(x) * 2.2))
    diag = np.maximum(
        np.exp(-np.abs(x - y) * 30) * np.exp(-np.abs(x + y) * 4.5),
        np.exp(-np.abs(x + y) * 30) * np.exp(-np.abs(x - y) * 4.5),
    ) * 0.5
    glow = np.exp(-radius * 7)
    alpha = np.clip(cross + diag + glow, 0, 1)
    rgba = np.ones((size, size, 4))
    rgba[..., 3] = alpha
    return rgba


def confetti(size=64):
    x, y = grid(size, size)
    shape = (np.abs(x) < 0.45) * (np.abs(y) < 0.8)
    rgba = np.ones((size, size, 4))
    shade = 0.85 + 0.15 * (x + 0.45)
    rgba[..., 0] = rgba[..., 1] = rgba[..., 2] = shade
    rgba[..., 3] = shape
    return rgba


def main():
    save_rgba(impact_burst(), "impact_burst.png")
    save_rgba(impact_burst(inverted=True), "impact_burst_inverse.png")
    save_rgba(speed_lines(), "speed_lines.png")
    save_rgba(flipbook(smoke_frame), "smoke_4x4.png")
    save_rgba(flipbook(flame_frame), "flame_4x4.png")
    save_rgba(kira(), "kira.png")
    save_rgba(confetti(), "confetti.png")


if __name__ == "__main__":
    main()
