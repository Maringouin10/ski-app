#!/usr/bin/env python3
"""Ajoute les courbes de niveau d'une station à son fichier JSON.

Les altitudes (SRTM, résolution ~30 m) sont demandées à l'API publique
OpenTopoData sur une grille couvrant la station, légèrement lissées, puis
transformées en courbes de niveau (tous les 10 m, une sur 5 est « maîtresse »).

Usage :
    pip install numpy contourpy
    python3 Tools/build_contours.py bromont

Il faut d'abord avoir lancé Tools/build_resort.py pour cette station.
"""
import json
import sys
import time
import urllib.request

import numpy as np
from contourpy import contour_generator

INTERVAL = 10          # m entre deux courbes
MAJOR_EVERY = 5        # une courbe maîtresse tous les 50 m
MARGIN = 0.004         # degrés autour des pistes
STEP_LAT = 0.00027     # ~30 m
STEP_LON = 0.00038     # ~30 m à 45° de latitude
TOLERANCE = 2.5        # m, simplification des tracés
def fetch(locations):
    """Altitudes SRTM 30 m via OpenTopoData (100 points par requête, 1 requête/s)."""
    query = "|".join(f"{a},{b}" for a, b in locations)
    url = f"https://api.opentopodata.org/v1/srtm30m?locations={query}&interpolation=bilinear"
    for attempt in range(6):
        try:
            with urllib.request.urlopen(url, timeout=60) as r:
                results = json.load(r)["results"]
            return [p["elevation"] for p in results]
        except Exception as e:  # réseau capricieux ou limite atteinte : on réessaie
            print("  retry", attempt, e, file=sys.stderr)
            time.sleep(3 + attempt * 3)
    sys.exit("API d'altitude injoignable")


def simplify(points, tolerance):
    """Douglas-Peucker sur des (x, y) en mètres."""
    if len(points) < 3:
        return points
    a, b = points[0], points[-1]
    dx, dy = b[0] - a[0], b[1] - a[1]
    norm = (dx * dx + dy * dy) ** 0.5 or 1e-9
    best, index = 0.0, 0
    for i in range(1, len(points) - 1):
        d = abs(dy * points[i][0] - dx * points[i][1] + b[0] * a[1] - b[1] * a[0]) / norm
        if d > best:
            best, index = d, i
    if best <= tolerance:
        return [a, b]
    return simplify(points[: index + 1], tolerance)[:-1] + simplify(points[index:], tolerance)


def main(resort_id):
    path = f"Packages/SkiCore/Sources/SkiCore/Resources/{resort_id}.json"
    data = json.load(open(path))
    pts = [p for item in data["pistes"] + data["lifts"] for p in item["p"]]
    lat0, lat1 = min(p[0] for p in pts) - MARGIN, max(p[0] for p in pts) + MARGIN
    lon0, lon1 = min(p[1] for p in pts) - MARGIN, max(p[1] for p in pts) + MARGIN

    lats = np.arange(lat0, lat1, STEP_LAT)
    lons = np.arange(lon0, lon1, STEP_LON)
    grid = [(round(float(la), 6), round(float(lo), 6)) for la in lats for lo in lons]
    print(f"{len(lats)}x{len(lons)} = {len(grid)} points d'altitude")

    elevations = []
    for i in range(0, len(grid), 100):
        elevations += fetch(grid[i : i + 100])
        if (i // 100) % 10 == 0:
            print(f"  {len(elevations)}/{len(grid)}", flush=True)
        time.sleep(1.1)
    if any(e is None for e in elevations):
        sys.exit("Des points n'ont pas de donnée d'altitude (zone hors couverture SRTM ?)")
    z = np.array(elevations, dtype=float).reshape(len(lats), len(lons))

    # Lissage léger (moyenne 3x3) : SRTM est « en escalier » à 30 m.
    padded = np.pad(z, 1, mode="edge")
    z = sum(padded[dy : dy + z.shape[0], dx : dx + z.shape[1]] for dy in range(3) for dx in range(3)) / 9

    gen = contour_generator(lons, lats, z)
    lat_m, lon_m = 110_574, 111_320 * np.cos(np.radians((lat0 + lat1) / 2))
    levels = np.arange(np.ceil(z.min() / INTERVAL) * INTERVAL, z.max(), INTERVAL)
    lines = []
    for level in levels:
        for line in gen.lines(level):
            xy = [(lo * lon_m, la * lat_m) for lo, la in line]
            if len(xy) < 4:
                continue
            kept = simplify(xy, TOLERANCE)
            if len(kept) < 2:
                continue
            lines.append({
                "e": int(level),
                "major": int(level) % (INTERVAL * MAJOR_EVERY) == 0,
                "p": [[round(y / lat_m, 5), round(x / lon_m, 5)] for x, y in kept],
            })

    data["contours"] = lines
    data["elevation"] = {"min": int(z.min()), "max": int(z.max())}
    with open(path, "w") as f:
        json.dump(data, f, ensure_ascii=False, separators=(",", ":"))
    print(f"{len(lines)} courbes, altitude {int(z.min())}–{int(z.max())} m, {sum(len(l['p']) for l in lines)} points")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(sys.argv[1])
