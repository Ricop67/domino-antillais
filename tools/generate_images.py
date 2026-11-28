"""Génère les images originales du jeu (aucune image externe, aucune IA) dans assets/images/.

Usage : python tools/generate_images.py

- icon.png              icône du jeu (512 x 512)
- thumb_table.png       vignette : la table vue de dessus, chaîne de dominos sur nappe madras (1920 x 1080)
- thumb_slam.png        vignette : le double-six claqué sur la table (1920 x 1080)
- thumb_nappes.png      vignette : les nappes de la boutique en éventail (1920 x 1080)
- pass_<id>.png         icône de chaque Game Pass (nappes Robux, 512 x 512, recadrée en rond par Roblox)

Les motifs madras sont lus dans src/shared/ClothCatalog.luau : les images restent fidèles au jeu.
Dessin avec numpy uniquement (formes à bords lissés par distance signée), PNG écrit à la main (zlib).
Pas de texte dans les images : à ajouter si besoin (Roblox affiche déjà le nom du jeu).
"""

import os
import re
import struct
import zlib

import numpy as np

ROOT = os.path.join(os.path.dirname(__file__), "..")
CATALOG = os.path.join(ROOT, "src", "shared", "ClothCatalog.luau")
OUT_DIR = os.path.join(ROOT, "assets", "images")
rng = np.random.default_rng(2026)

IVORY = (244, 238, 222)
IVORY_SHADE = (214, 204, 182)
PIP = (34, 28, 24)
GOLD = (214, 172, 64)
MAT = (14, 66, 42)


# --- Catalogue des nappes (lu dans le code Luau) ------------------------------

def load_cloths():
    text = open(CATALOG, encoding="utf-8").read()
    constants = {
        name: tuple(int(v) for v in values.split(","))
        for name, values in re.findall(r"local (\w+) = \{ (\d+, \d+, \d+) \}", text)
    }

    def color(token):
        token = token.strip()
        if token.startswith("{"):
            return tuple(int(v) for v in token.strip("{} ").split(","))
        return constants[token]

    cloths = {}
    start = text.index("ClothCatalog.LIST")
    for block in re.split(r"\n\ttable\.freeze\(\{\n", text[start:])[1:]:
        cloth_id = re.search(r'id = "(\w+)"', block).group(1)
        base_match = re.search(r"base = table\.freeze\((\{[^}]*\}|table\.clone\((\w+)\))\)", block)
        base = color(base_match.group(2)) if base_match.group(2) else color(base_match.group(1))
        bands = [
            (int(off), int(width), color(col), float(transp))
            for off, width, col, transp in re.findall(
                r"band\((\d+), (\d+), (\{[^}]*\}|\w+), ([\d.]+)\)", block
            )
        ]
        cloths[cloth_id] = {
            "base": base,
            "repeat": int(re.search(r"repeatPixels = (\d+)", block).group(1)),
            "bands": bands,
            "sheen": "sheen = true" in block,
            "robux": "robux(" in block,
        }
    return cloths


# --- Image et formes ----------------------------------------------------------

def rgb(color):
    return np.array(color, dtype=np.float32) / 255.0


def blank(width, height, color=(0, 0, 0)):
    img = np.empty((height, width, 3), dtype=np.float32)
    img[:] = rgb(color)
    return img


def blend(img, region, alpha, color):
    """Mélange une couleur (ou une image de même taille) dans img[region] avec un masque alpha."""
    ys, xs = region
    target = img[ys, xs]
    a = alpha[..., None]
    paint = color if isinstance(color, np.ndarray) and color.ndim == 3 else rgb(color)
    img[ys, xs] = target * (1 - a) + paint * a


def local_coords(img, cx, cy, radius, angle):
    """Coordonnées (u, v) tournées autour de (cx, cy), limitées à un carré autour de la forme."""
    h, w = img.shape[:2]
    x0, x1 = max(0, int(cx - radius)), min(w, int(cx + radius) + 1)
    y0, y1 = max(0, int(cy - radius)), min(h, int(cy + radius) + 1)
    if x0 >= x1 or y0 >= y1:
        return None
    yy, xx = np.mgrid[y0:y1, x0:x1].astype(np.float32)
    dx, dy = xx + 0.5 - cx, yy + 0.5 - cy
    c, s = np.cos(-angle), np.sin(-angle)
    u = dx * c - dy * s
    v = dx * s + dy * c
    return (slice(y0, y1), slice(x0, x1)), u, v


def rounded_rect_sdf(u, v, half_w, half_h, radius):
    qx = np.abs(u) - half_w + radius
    qy = np.abs(v) - half_h + radius
    outside = np.sqrt(np.maximum(qx, 0) ** 2 + np.maximum(qy, 0) ** 2)
    inside = np.minimum(np.maximum(qx, qy), 0)
    return outside + inside - radius


def coverage(distance, softness=1.0):
    return np.clip(0.5 - distance / softness, 0, 1)


def band_mask(coord, offset, band_width, rep):
    """1 dans la bande, 0 ailleurs, bords lissés sur un pixel (motif répété tous les rep pixels)."""
    t = coord % rep
    return np.clip(np.minimum(t - offset + 0.5, offset + band_width - t + 0.5), 0, 1)


def madras_at(xs, ys, cloth, scale=1.0):
    """Motif madras aux coordonnées données (tableaux 2D, éventuellement tournées)."""
    img = np.empty(xs.shape + (3,), dtype=np.float32)
    img[:] = rgb(cloth["base"])
    rep = cloth["repeat"] * scale
    for coords in (xs, ys):  # bandes verticales, puis horizontales par-dessus (comme en jeu)
        for offset, band_width, color, transparency in cloth["bands"]:
            a = band_mask(coords, offset * scale, band_width * scale, rep) * (1 - transparency)
            img = img * (1 - a[..., None]) + rgb(color) * a[..., None]
    return img


def madras(width, height, cloth, scale=1.0, texture=True):
    """Motif madras du catalogue : bandes verticales puis horizontales, semi-transparentes (comme en jeu)."""
    yy, xx = np.mgrid[0:height, 0:width].astype(np.float32)
    img = madras_at(xx + 0.5, yy + 0.5, cloth, scale)
    if texture:  # grain du tissu
        weave = 1 + 0.035 * np.sin(np.arange(width) * 2.1)[None, :] * np.sin(np.arange(height) * 2.1)[:, None]
        img *= weave[..., None]
        img *= (1 + rng.normal(0, 0.015, (height, width)))[..., None].astype(np.float32)
    if cloth["sheen"]:
        yy, xx = np.mgrid[0:height, 0:width].astype(np.float32)
        t = (xx / width * 0.8 + yy / height * 0.5) / 1.3
        glow = np.exp(-((t - 0.5) / 0.07) ** 2) * 0.4
        img = img * (1 - glow[..., None]) + glow[..., None]
    return np.clip(img, 0, 1)


def vignette(img, strength=0.45):
    h, w = img.shape[:2]
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    d = np.sqrt(((xx - w / 2) / (w / 2)) ** 2 + ((yy - h / 2) / (h / 2)) ** 2)
    img *= (1 - strength * np.clip(d - 0.45, 0, 1) ** 1.5)[..., None]


# Pastilles d'une moitié de domino : grille 3 x 3 (x, y en unités de l'écart entre pastilles)
PIPS = {
    0: [],
    1: [(0, 0)],
    2: [(-1, -1), (1, 1)],
    3: [(-1, -1), (0, 0), (1, 1)],
    4: [(-1, -1), (1, -1), (-1, 1), (1, 1)],
    5: [(-1, -1), (1, -1), (0, 0), (-1, 1), (1, 1)],
    6: [(-1, -1), (-1, 0), (-1, 1), (1, -1), (1, 0), (1, 1)],
}


def domino(img, cx, cy, length, angle, top, bottom, shadow=0.45, lift=0.0):
    """Domino ivoire à bords lissés. angle en radians ; lift = hauteur (ombre plus loin et plus floue)."""
    width = length / 2
    radius = width * 0.14
    reach = length * 0.75 + 40 + lift * length
    if shadow > 0:
        offset = length * (0.05 + 0.25 * lift)
        blur = length * (0.04 + 0.12 * lift)
        found = local_coords(img, cx + offset, cy + offset * 1.2, reach, angle)
        if found:
            region, u, v = found
            d = rounded_rect_sdf(u, v, width / 2, length / 2, radius)
            blend(img, region, coverage(d, blur * 2) * shadow * (1 - 0.4 * lift), (0, 0, 0))
    found = local_coords(img, cx, cy, reach, angle)
    if not found:
        return
    region, u, v = found
    d = rounded_rect_sdf(u, v, width / 2, length / 2, radius)
    body = coverage(d)
    # léger relief : plus sombre vers le bas et sur le bord
    shade = np.clip(0.5 + v / length, 0, 1)[..., None]
    face = rgb(IVORY) * (1 - 0.25 * shade) + rgb(IVORY_SHADE) * (0.25 * shade)
    edge = np.clip(1 + d / (width * 0.08), 0, 1)[..., None]
    face = face * (1 - 0.35 * edge) + rgb(IVORY_SHADE) * (0.35 * edge)
    blend(img, region, body, face)
    # trait du milieu
    line = coverage(np.maximum(np.abs(v) - width * 0.025, np.abs(u) - width * 0.36)) * body
    blend(img, region, line, (120, 104, 84))
    # pastilles
    gap = width * 0.26
    pip_radius = width * 0.085
    for value, half_center in ((top, -length / 4), (bottom, length / 4)):
        for gx, gy in PIPS[value]:
            dist = np.sqrt((u - gx * gap) ** 2 + (v - half_center - gy * gap) ** 2) - pip_radius
            blend(img, region, coverage(dist) * body, PIP)


def ring(img, cx, cy, radius, thickness, color, alpha=1.0):
    found = local_coords(img, cx, cy, radius + thickness + 2, 0)
    if found:
        region, u, v = found
        d = np.abs(np.sqrt(u**2 + v**2) - radius) - thickness / 2
        blend(img, region, coverage(d) * alpha, color)


def mat(img, cx, cy, width, height, border=6):
    found = local_coords(img, cx, cy, max(width, height) / 2 + 60, 0)
    region, u, v = found
    shadow = rounded_rect_sdf(u - 10, v - 14, width / 2, height / 2, 30)
    blend(img, region, coverage(shadow, 50) * 0.45, (0, 0, 0))
    outer = rounded_rect_sdf(u, v, width / 2 + border, height / 2 + border, 30)
    blend(img, region, coverage(outer), GOLD)
    inner = rounded_rect_sdf(u, v, width / 2, height / 2, 26)
    blend(img, region, coverage(inner), MAT)
    felt = 1 + rng.normal(0, 0.02, inner.shape).astype(np.float32)
    ys, xs = region
    img[ys, xs] *= np.where(inner < 0, felt, 1)[..., None]


def save_png(img, name):
    data = (np.clip(img, 0, 1) * 255 + 0.5).astype(np.uint8)
    h, w = data.shape[:2]
    raw = b"".join(b"\x00" + data[y].tobytes() for y in range(h))

    def chunk(kind, payload):
        return struct.pack(">I", len(payload)) + kind + payload + struct.pack(">I", zlib.crc32(kind + payload))

    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    path = os.path.join(OUT_DIR, name)
    with open(path, "wb") as out:
        out.write(png)
    print(f"{name:20s} {w} x {h}  {len(png) // 1024} Ko  -> {os.path.normpath(path)}")


# --- Images -------------------------------------------------------------------

def icon(cloths):
    img = madras(512, 512, cloths["klasik"], scale=1.6)
    vignette(img, 0.55)
    domino(img, 214, 270, 300, np.radians(-16), 6, 6, shadow=0.55)
    domino(img, 318, 250, 300, np.radians(22), 5, 3, shadow=0.55, lift=0.25)
    ring(img, 256, 256, 236, 10, GOLD, 0.9)
    return img


def chain_positions(count, start_x, y, length):
    """Chaîne en ligne : doubles en travers, comme en jeu."""
    tiles = [(6, 6), (6, 4), (4, 1), (1, 1), (1, 5), (5, 5), (5, 2), (2, 3), (3, 3)][:count]
    placed = []
    x = start_x
    for left, right in tiles:
        double = left == right
        span = length / 2 if double else length
        x += span / 2
        placed.append((x, y, 0.0 if double else -np.pi / 2, left, right))
        x += span / 2 + length * 0.04
    return placed, x


def thumb_table(cloths):
    w, h = 1920, 1080
    img = madras(w, h, cloths["klasik"], scale=2.2)
    vignette(img, 0.5)
    mat(img, w / 2, h / 2 + 10, 1500, 560)
    length = 172
    placed, end_x = chain_positions(9, 0, 0, length)
    shift = w / 2 - end_x / 2
    for x, y, angle, a, b in placed:
        domino(img, x + shift, h / 2 + 10, length, angle, a, b, shadow=0.4)
    # domino qui arrive, claqué par un joueur
    domino(img, w / 2 + end_x / 2 - 40, h / 2 - 230, 200, np.radians(-60), 3, 6, shadow=0.35, lift=0.6)
    # dominos debout des adversaires (dos rouge) en haut
    for i in range(6):
        domino_back(img, w / 2 - 300 + i * 120, 120, 110)
    return img


def domino_back(img, cx, cy, length):
    """Dos de domino (adversaire) : rouge avec un liseré clair."""
    width = length / 2
    found = local_coords(img, cx, cy, length, 0)
    region, u, v = found
    blend(img, region, coverage(rounded_rect_sdf(u - 6, v - 8, width / 2, length / 2, 10), 14) * 0.45, (0, 0, 0))
    d = rounded_rect_sdf(u, v, width / 2, length / 2, 10)
    blend(img, region, coverage(d), (150, 32, 44))
    border = coverage(np.abs(d + width * 0.12) - 1.5)
    blend(img, region, border, (230, 190, 120))


def thumb_slam(cloths):
    w, h = 1920, 1080
    img = madras(w, h, cloths["flanbwayan"], scale=2.6)
    vignette(img, 0.6)
    cx, cy = w * 0.5, h * 0.52
    # ondes du choc sur la table
    for i, radius in enumerate((300, 420, 560)):
        ring(img, cx, cy + 30, radius, 14 - i * 3, (255, 240, 200), 0.5 - i * 0.13)
    # dominos voisins qui sautent sous le choc
    for angle, dist, a, b, tilt in ((200, 470, 2, 5, 30), (340, 520, 1, 4, -50), (20, 560, 4, 4, 80), (150, 600, 3, 0, -20)):
        rad = np.radians(angle)
        domino(img, cx + np.cos(rad) * dist, cy + np.sin(rad) * dist * 0.7, 170, np.radians(tilt), a, b, lift=0.35)
    domino(img, cx, cy, 380, np.radians(-8), 6, 6, shadow=0.6, lift=0.1)
    # traits de vitesse au-dessus du domino
    for i in range(7):
        x = cx - 150 + i * 50
        found = local_coords(img, x, cy - 330, 90, 0)
        region, u, v = found
        d = rounded_rect_sdf(u, v, 5, 60 - abs(i - 3) * 10, 5)
        blend(img, region, coverage(d) * 0.75, (255, 250, 235))
    return img


def thumb_nappes(cloths):
    w, h = 1920, 1080
    img = blank(w, h, (12, 28, 20))
    yy = np.mgrid[0:h, 0:w][0].astype(np.float32)
    img *= (0.75 + 0.5 * (1 - yy / h))[..., None]
    order = ["klasik", "soley", "jaden", "lanme", "flanbwayan", "lannuit", "wayal", "lo"]
    order = [c for c in order if c in cloths]
    card_w, card_h = 420, 600
    count = len(order)
    for index, cloth_id in enumerate(order):
        t = index / max(1, count - 1) - 0.5
        angle = t * 0.9
        cx = w / 2 + t * 1250
        cy = h * 0.58 + abs(t) * 220
        draw_card(img, cx, cy, card_w, card_h, angle, cloths[cloth_id], featured=cloth_id == "lo")
    domino(img, w / 2 - 70, h * 0.2, 200, np.radians(-30), 6, 6)
    domino(img, w / 2 + 90, h * 0.22, 200, np.radians(25), 6, 5, lift=0.2)
    return img


def draw_card(img, cx, cy, width, height, angle, cloth, featured):
    found = local_coords(img, cx, cy, height * 0.75, angle)
    region, u, v = found
    shadow = rounded_rect_sdf(u - 14, v - 20, width / 2, height / 2, 26)
    blend(img, region, coverage(shadow, 40) * 0.5, (0, 0, 0))
    border = 10 if featured else 5
    outer = rounded_rect_sdf(u, v, width / 2 + border, height / 2 + border, 30)
    blend(img, region, coverage(outer), GOLD if featured else (240, 230, 210))
    inner = rounded_rect_sdf(u, v, width / 2, height / 2, 26)
    pattern = madras_at(u + width / 2, v + height / 2, cloth, scale=1.3)
    if cloth["sheen"]:
        t = ((u + width / 2) / width * 0.8 + (v + height / 2) / height * 0.5) / 1.3
        glow = np.exp(-((t - 0.5) / 0.07) ** 2) * 0.4
        pattern = pattern * (1 - glow[..., None]) + glow[..., None]
    blend(img, region, coverage(inner), pattern)


def game_pass(cloth):
    img = madras(512, 512, cloth, scale=1.5)
    vignette(img, 0.35)
    ring(img, 256, 256, 228, 18, GOLD)
    ring(img, 256, 256, 212, 4, (255, 240, 190), 0.8)
    domino(img, 256, 262, 250, np.radians(-20), 6, 6, shadow=0.55)
    return img


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    cloths = load_cloths()
    save_png(icon(cloths), "icon.png")
    save_png(thumb_table(cloths), "thumb_table.png")
    save_png(thumb_slam(cloths), "thumb_slam.png")
    save_png(thumb_nappes(cloths), "thumb_nappes.png")
    for cloth_id, cloth in cloths.items():
        if cloth["robux"]:
            save_png(game_pass(cloth), f"pass_{cloth_id}.png")


if __name__ == "__main__":
    main()
