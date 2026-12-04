#!/usr/bin/env python3
"""Convertit une réponse Overpass (OpenStreetMap) en fichier de station pour SkiCore.

Usage :
    python3 Tools/build_resort.py overpass.json bromont "Bromont" "Estrie, Québec"

La requête Overpass utilisée (adapter la zone) :

    [out:json][timeout:25];
    (
      way["piste:type"](45.25,-72.72,45.33,-72.58);
      way["aerialway"](45.25,-72.72,45.33,-72.58);
    );
    out geom tags;

Données © contributeurs OpenStreetMap, licence ODbL.
"""
import json
import math
import re
import sys

DIFFICULTIES = {"novice", "easy", "intermediate", "advanced", "expert", "freeride"}
LIFT_KINDS = {
    "chair_lift", "mixed_lift", "gondola", "cable_car", "magic_carpet",
    "t-bar", "j-bar", "platter", "drag_lift", "rope_tow", "funicular",
}


def haversine(a, b):
    p1, p2 = math.radians(a[0]), math.radians(b[0])
    dl = math.radians(b[1] - a[1])
    h = math.sin((p2 - p1) / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * 6371000 * math.asin(min(1, math.sqrt(h)))


def path(element):
    return [[round(p["lat"], 6), round(p["lon"], 6)] for p in element["geometry"]]


def main(src, resort_id, name, region):
    elements = json.load(open(src))["elements"]
    pistes, lifts = [], []

    for e in elements:
        if e["type"] != "way" or len(e.get("geometry", [])) < 2:
            continue
        tags = e.get("tags", {})

        piste_types = tags.get("piste:type", "").split(";")
        if "downhill" in piste_types and tags.get("piste:difficulty") in DIFFICULTIES:
            raw_name = tags.get("name", "")
            closed = bool(re.search(r"ferm[ée]", raw_name, re.I)) or tags.get("piste:status") == "closed"
            clean = re.sub(r"\s*\(ferm[ée]e?\)", "", raw_name, flags=re.I).strip()
            piste = {"id": e["id"], "d": tags["piste:difficulty"], "p": path(e)}
            if clean:
                piste["name"] = clean
            if tags.get("ref"):
                piste["ref"] = tags["ref"]
            if closed:
                piste["closed"] = True
            pistes.append(piste)

        kind = tags.get("aerialway")
        if kind in LIFT_KINDS:
            lift = {"id": e["id"], "kind": kind, "p": path(e)}
            if tags.get("name"):
                lift["name"] = tags["name"]
            lifts.append(lift)

    points = [pt for item in pistes + lifts for pt in item["p"]]
    lats = [p[0] for p in points]
    lons = [p[1] for p in points]
    center = [round((min(lats) + max(lats)) / 2, 6), round((min(lons) + max(lons)) / 2, 6)]
    diagonal = haversine((min(lats), min(lons)), (max(lats), max(lons)))

    out = {
        "id": resort_id,
        "name": name,
        "region": region,
        "center": center,
        "cameraDistance": round(diagonal * 1.7, -2),
        "attribution": "Pistes et remontées : © contributeurs OpenStreetMap (ODbL)",
        "pistes": sorted(pistes, key=lambda p: (p.get("name", "~"), p["id"])),
        "lifts": sorted(lifts, key=lambda l: l["id"]),
    }
    dest = f"Packages/SkiCore/Sources/SkiCore/Resources/{resort_id}.json"
    with open(dest, "w") as f:
        json.dump(out, f, ensure_ascii=False, separators=(",", ":"))
    print(f"{dest}: {len(pistes)} segments de pistes, {len(lifts)} remontées, centre {center}, distance caméra {out['cameraDistance']}")


if __name__ == "__main__":
    if len(sys.argv) != 5:
        sys.exit(__doc__)
    main(*sys.argv[1:])
