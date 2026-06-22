#!/usr/bin/env python3
"""
Build a lightweight admin-1 (state/prefecture) border JSON for 28Rcam.
Reads Natural Earth ne_10m_admin_1_states_provinces GeoJSON and outputs
states.min.json with: iso(adm0_a3), admin(country), name, bbox, polys
(outer rings only, 2-decimal precision, deduped).
"""

import json
import os
import sys

INPUT_PATH = "/tmp/ne_10m_admin_1.geojson"
OUTPUT_DIR = "/Users/harasakidaisaku/28Rcam/28Rcam/Resources"
OUTPUT_PATH = os.path.join(OUTPUT_DIR, "states.min.json")


EPSILON = 0.008     # RDP 簡略化(度)≒0.9km。高ズームでも滑らかに
MIN_SPAN = 0.03     # この経緯度スパン未満の微小リング(島)は捨てる
PRECISION = 3       # 座標小数桁(3=約110m)


def round2(c):
    return [round(c[0], PRECISION), round(c[1], PRECISION)]


def dedup_ring(ring):
    if not ring:
        return ring
    out = [ring[0]]
    for pt in ring[1:]:
        if pt != out[-1]:
            out.append(pt)
    return out


def _rdp(points, eps):
    """Douglas-Peucker 簡略化(反復実装)。"""
    if len(points) < 3:
        return points
    keep = [False] * len(points)
    keep[0] = keep[-1] = True
    stack = [(0, len(points) - 1)]
    while stack:
        s, e = stack.pop()
        x1, y1 = points[s]
        x2, y2 = points[e]
        dx, dy = x2 - x1, y2 - y1
        denom = (dx * dx + dy * dy) ** 0.5 or 1e-12
        dmax, idx = 0.0, -1
        for i in range(s + 1, e):
            x0, y0 = points[i]
            dist = abs(dy * x0 - dx * y0 + x2 * y1 - y2 * x1) / denom
            if dist > dmax:
                dmax, idx = dist, i
        if dmax > eps and idx != -1:
            keep[idx] = True
            stack.append((s, idx))
            stack.append((idx, e))
    return [p for p, k in zip(points, keep) if k]


def _span(ring):
    xs = [p[0] for p in ring]
    ys = [p[1] for p in ring]
    return max(max(xs) - min(xs), max(ys) - min(ys))


def process_ring(raw):
    deduped = dedup_ring([round2(c) for c in raw])
    # 閉リングは始終点が一致するため、開ポリライン化してから簡略化する
    pts = deduped[:-1] if len(deduped) > 1 and deduped[0] == deduped[-1] else deduped
    if len(pts) < 4 or _span(pts) < MIN_SPAN:
        return None
    simplified = _rdp(pts, EPSILON)
    # 再度閉じる
    if simplified and simplified[0] != simplified[-1]:
        simplified = simplified + [simplified[0]]
    simplified = dedup_ring(simplified)
    return simplified if len(simplified) >= 4 else None


def extract_polys(geom):
    polys = []
    t = geom["type"]
    coords = geom["coordinates"]
    if t == "Polygon":
        r = process_ring(coords[0])
        if r:
            polys.append(r)
    elif t == "MultiPolygon":
        for poly in coords:
            r = process_ring(poly[0])
            if r:
                polys.append(r)
    return polys


def compute_bbox(polys):
    mnx = mny = float("inf")
    mxx = mxy = float("-inf")
    for ring in polys:
        for lon, lat in ring:
            mnx = min(mnx, lon); mxx = max(mxx, lon)
            mny = min(mny, lat); mxy = max(mxy, lat)
    return [mnx, mny, mxx, mxy]


def main():
    if not os.path.exists(INPUT_PATH):
        print(f"ERROR: {INPUT_PATH} not found", file=sys.stderr)
        sys.exit(1)
    with open(INPUT_PATH, encoding="utf-8") as f:
        gj = json.load(f)
    feats = gj.get("features", [])
    print(f"Input features: {len(feats)}")

    states = []
    skipped = 0
    for feat in feats:
        props = feat.get("properties", {})
        geom = feat.get("geometry")
        if not geom or geom.get("type") not in ("Polygon", "MultiPolygon"):
            skipped += 1
            continue
        polys = extract_polys(geom)
        if not polys:
            skipped += 1
            continue
        name = props.get("name_en") or props.get("name") or ""
        admin = props.get("admin", "")
        iso = props.get("adm0_a3", "-99")
        states.append({
            "iso": iso,
            "admin": admin,
            "name": name,
            "bbox": compute_bbox(polys),
            "polys": polys,
        })
    print(f"States processed: {len(states)}, skipped: {skipped}")

    os.makedirs(OUTPUT_DIR, exist_ok=True)
    with open(OUTPUT_PATH, "w", encoding="utf-8") as f:
        json.dump({"states": states}, f, separators=(",", ":"), ensure_ascii=False)
    print(f"Written: {OUTPUT_PATH} ({os.path.getsize(OUTPUT_PATH):,} bytes)")


if __name__ == "__main__":
    main()
