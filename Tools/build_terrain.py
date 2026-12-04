#!/usr/bin/env python3
"""Crée le relief d'une station (courbes de niveau + ombrage) : <station>-terrain.json.

Source : modèle numérique de terrain LiDAR de Ressources naturelles Canada
(HRDEM, 1 m, « sol nu » sans arbres ni bâtiments), lu directement par fenêtre
dans le fichier GeoTIFF distant : seule la zone de la station est téléchargée.

  - courbes de niveau tous les 10 m (une « maîtresse » tous les 50 m) ;
  - ombrage : zones d'ombre en 4 niveaux, sous forme de polygones à poser sur la carte.

Usage :
    pip install numpy contourpy rasterio pyproj
    python3 Tools/build_terrain.py bromont

Il faut d'abord avoir lancé Tools/build_resort.py pour cette station.
Hors Canada, il faudra une autre source d'altitudes (ex. SRTM 30 m, bien moins précis).

Données : © Sa Majesté le Roi du chef du Canada, Ressources naturelles Canada
(Licence du gouvernement ouvert – Canada).
"""
import json
import sys
import urllib.request

import numpy as np
import rasterio
from contourpy import FillType, contour_generator
from pyproj import Transformer
from rasterio.enums import Resampling
from rasterio.warp import transform_bounds
from rasterio.windows import from_bounds

STAC = "https://datacube.services.geo.ca/pgstac/api/collections/hrdem-lidar/items?bbox={bbox}&limit=20"
MARGIN = 0.004            # degrés autour des pistes
CELL = 3                  # on réduit le 1 m en cellules de 3 m
SMOOTHING = 2.0           # lissage gaussien (en cellules) : enlève le bruit, garde les crêtes
INTERVAL = 10             # m entre deux courbes
MAJOR_EVERY = 5           # une maîtresse tous les 50 m
CONTOUR_TOLERANCE = 1.5   # m, simplification des courbes
MIN_CONTOUR_LENGTH = 40   # m, on ignore les mini-boucles
VERTICAL_EXAGGERATION = 2.0
SHADING_THRESHOLDS = [0.78, 0.62, 0.46]   # plus c'est bas, plus c'est sombre
SHADING_SMOOTHING = 4.0
SHADING_TOLERANCE = 6.0   # m
MIN_SHADING_AREA = 1500   # m², on ignore les taches plus petites


def find_dtm(lon0, lat0, lon1, lat1):
    """Cherche le MNT LiDAR le plus précis qui couvre toute la zone."""
    url = STAC.format(bbox=f"{lon0},{lat0},{lon1},{lat1}")
    with urllib.request.urlopen(url, timeout=60) as r:
        items = json.load(r)["features"]
    best = None
    for item in items:
        href = item["assets"]["dtm"]["href"]
        with rasterio.open(href) as src:
            b = transform_bounds("EPSG:4326", src.crs, lon0, lat0, lon1, lat1)
            covers = src.bounds.left <= b[0] and src.bounds.bottom <= b[1] and src.bounds.right >= b[2] and src.bounds.top >= b[3]
            if covers and (best is None or src.res[0] < best[1]):
                best = (href, src.res[0])
    if best is None:
        sys.exit("Aucun MNT LiDAR ne couvre toute la station")
    print(f"MNT : {best[0].rsplit('/', 1)[-1]} ({best[1]:g} m)")
    return best[0]


def gaussian(z, sigma):
    radius = int(3 * sigma)
    kernel = np.exp(-0.5 * (np.arange(-radius, radius + 1) / sigma) ** 2)
    kernel /= kernel.sum()
    padded = np.pad(z, radius, mode="edge")
    padded = np.apply_along_axis(lambda m: np.convolve(m, kernel, mode="valid"), 0, padded)
    return np.apply_along_axis(lambda m: np.convolve(m, kernel, mode="valid"), 1, padded)


def simplify(points, tolerance):
    """Douglas-Peucker (version itérative, les tracés peuvent être longs)."""
    n = len(points)
    if n < 3:
        return points
    keep = np.zeros(n, dtype=bool)
    keep[0] = keep[-1] = True
    stack = [(0, n - 1)]
    pts = np.asarray(points)
    while stack:
        i, j = stack.pop()
        if j <= i + 1:
            continue
        a, b = pts[i], pts[j]
        d = b - a
        norm = np.hypot(*d)
        seg = pts[i + 1 : j]
        dist = np.hypot(*(seg - a).T) if norm == 0 else np.abs(d[0] * (seg[:, 1] - a[1]) - d[1] * (seg[:, 0] - a[0])) / norm
        k = int(np.argmax(dist))
        if dist[k] > tolerance:
            m = i + 1 + k
            keep[m] = True
            stack += [(i, m), (m, j)]
    return pts[keep].tolist()


def length(points):
    p = np.asarray(points)
    return float(np.hypot(*np.diff(p, axis=0).T).sum())


def area(ring):
    p = np.asarray(ring)
    return 0.5 * abs(np.dot(p[:, 0], np.roll(p[:, 1], -1)) - np.dot(p[:, 1], np.roll(p[:, 0], -1)))


def main(resort_id):
    path = f"Packages/SkiCore/Sources/SkiCore/Resources/{resort_id}.json"
    data = json.load(open(path))
    pts = [p for item in data["pistes"] + data["lifts"] for p in item["p"]]
    lat0, lat1 = min(p[0] for p in pts) - MARGIN, max(p[0] for p in pts) + MARGIN
    lon0, lon1 = min(p[1] for p in pts) - MARGIN, max(p[1] for p in pts) + MARGIN

    with rasterio.open(find_dtm(lon0, lat0, lon1, lat1)) as src:
        b = transform_bounds("EPSG:4326", src.crs, lon0, lat0, lon1, lat1)
        window = from_bounds(*b, transform=src.transform)
        scale = CELL / src.res[0]
        h, w = int(window.height / scale), int(window.width / scale)
        z = src.read(1, window=window, out_shape=(h, w), resampling=Resampling.average, masked=True).filled(np.nan)
        tr = src.window_transform(window) * rasterio.Affine.scale(window.width / w, window.height / h)
        crs = src.crs
    if np.isnan(z).any():
        sys.exit("Le MNT a des trous sur la zone")

    a, _, c, _, e, f = tr[:6]
    xs = c + a * (np.arange(w) + 0.5)
    ys = f + e * (np.arange(h) + 0.5)
    to_wgs = Transformer.from_crs(crs, "EPSG:4326", always_xy=True)

    def ring_to_latlon(ring):
        lon, lat = to_wgs.transform([p[0] for p in ring], [p[1] for p in ring])
        return [[round(la, 5), round(lo, 5)] for lo, la in zip(lon, lat)]

    # --- Courbes de niveau ---
    smooth = gaussian(z, SMOOTHING)
    lines_gen = contour_generator(xs, ys, smooth)
    contours = []
    for level in np.arange(np.ceil(smooth.min() / INTERVAL) * INTERVAL, smooth.max(), INTERVAL):
        for line in lines_gen.lines(level):
            if length(line.tolist()) < MIN_CONTOUR_LENGTH:
                continue
            kept = simplify(line.tolist(), CONTOUR_TOLERANCE)
            if len(kept) >= 2:
                contours.append({"e": int(level), "major": int(level) % (INTERVAL * MAJOR_EVERY) == 0, "p": ring_to_latlon(kept)})

    # --- Ombrage (soleil au nord-ouest, relief exagéré) ---
    s = gaussian(z, SHADING_SMOOTHING) * VERTICAL_EXAGGERATION
    dzdy, dzdx = np.gradient(s, abs(e), a)
    slope = np.arctan(np.hypot(dzdx, dzdy))
    aspect = np.arctan2(-dzdy, dzdx)
    azimuth, altitude = np.radians(315 - 90), np.radians(40)
    shade = np.clip(np.cos(altitude) * np.cos(slope) + np.sin(altitude) * np.sin(slope) * np.cos(azimuth - aspect), 0, 1)

    fills = contour_generator(xs, ys, shade, fill_type=FillType.OuterOffset)
    shading = []
    for index, threshold in enumerate(SHADING_THRESHOLDS, start=1):
        polygons, offsets = fills.filled(-1.0, threshold)
        for pts_, offs in zip(polygons, offsets):
            rings = [pts_[offs[i] : offs[i + 1]].tolist() for i in range(len(offs) - 1)]
            if area(rings[0]) < MIN_SHADING_AREA:
                continue
            rings = [simplify(r, SHADING_TOLERANCE) for r in rings if area(r) >= MIN_SHADING_AREA / 3]
            rings = [r for r in rings if len(r) >= 4]
            if rings:
                shading.append({"s": index, "r": [ring_to_latlon(r) for r in rings]})

    # Le relief va dans un fichier à part : la liste des pistes se charge ainsi
    # instantanément, et le relief (plus lourd) seulement quand on ouvre la carte.
    for key in ("contours", "shading", "elevation"):
        data.pop(key, None)
    with open(path, "w") as out:
        json.dump(data, out, ensure_ascii=False, separators=(",", ":"))
    terrain = {"elevation": {"min": int(smooth.min()), "max": int(smooth.max())}, "contours": contours, "shading": shading}
    with open(path.replace(".json", "-terrain.json"), "w") as out:
        json.dump(terrain, out, ensure_ascii=False, separators=(",", ":"))
    print(f"{len(contours)} courbes ({sum(len(l['p']) for l in contours)} points), "
          f"{len(shading)} zones d'ombre ({sum(len(r) for s_ in shading for r in s_['r'])} points), "
          f"altitude {int(smooth.min())}–{int(smooth.max())} m")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(sys.argv[1])
