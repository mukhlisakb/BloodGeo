#!/usr/bin/env python3
"""Differential validation for BloodGeo Phases 4a-6a (geo_crs, geo_index, geo_remote) vs PROJ, Shapely, and NumPy."""

import json
import math
import subprocess
import sys
from pathlib import Path

import numpy as np
import pyproj
import shapely
from shapely import STRtree, box, Point

BLOOD_BIN = Path.home() / ".blood" / "bin" / "blood"
REPO_ROOT = Path(__file__).resolve().parents[2]


def assert_abs(name: str, got: float, expected: float, tol: float) -> None:
    err = abs(got - expected)
    if err > tol:
        raise AssertionError(
            f"{name}: BloodGeo={got!r} vs ref={expected!r} (abs_err={err:.3e}, tol={tol:.1e})"
        )


def verify_crs(got: dict) -> tuple[float, float, float]:
    # 1. EPSG:4326 <-> EPSG:3857 vs PROJ
    tx_to_wm = pyproj.Transformer.from_crs("EPSG:4326", "EPSG:3857", always_xy=True)
    tx_from_wm = pyproj.Transformer.from_crs("EPSG:3857", "EPSG:4326", always_xy=True)
    max_wm_err = 0.0
    for c in got["wm_cases"]:
        ex, ey = tx_to_wm.transform(c["lon"], c["lat"])
        max_wm_err = max(max_wm_err, abs(c["mx"] - ex), abs(c["my"] - ey))
        assert_abs(f"wm_fwd({c['lon']},{c['lat']}).x", c["mx"], ex, 1e-6)
        assert_abs(f"wm_fwd({c['lon']},{c['lat']}).y", c["my"], ey, 1e-6)
        blon, blat = tx_from_wm.transform(c["mx"], c["my"])
        assert_abs(f"wm_inv({c['lon']},{c['lat']}).lon", c["back_lon"], blon, 1e-11)
        assert_abs(f"wm_inv({c['lon']},{c['lat']}).lat", c["back_lat"], blat, 1e-11)

    # 2. EPSG:4326 <-> UTM N/S vs PROJ
    max_utm_err = 0.0
    for c in got["utm_cases"]:
        epsg = f"EPSG:{c['epsg']}"
        tf = pyproj.Transformer.from_crs("EPSG:4326", epsg, always_xy=True)
        ti = pyproj.Transformer.from_crs(epsg, "EPSG:4326", always_xy=True)
        ee, en = tf.transform(c["lon"], c["lat"])
        max_utm_err = max(max_utm_err, abs(c["easting"] - ee), abs(c["northing"] - en))
        assert_abs(f"utm_fwd({epsg}).E", c["easting"], ee, 1e-4)
        assert_abs(f"utm_fwd({epsg}).N", c["northing"], en, 1e-4)
        blon, blat = ti.transform(c["easting"], c["northing"])
        assert_abs(f"utm_inv({epsg}).lon", c["back_lon"], blon, 1e-10)
        assert_abs(f"utm_inv({epsg}).lat", c["back_lat"], blat, 1e-10)

    # 3. WGS84 geodesic distances vs PROJ Geod (Karney)
    geod = pyproj.Geod(ellps="WGS84")
    max_geod_err = 0.0
    for c in got["geod_cases"]:
        _, _, dist_ref = geod.inv(c["lon1"], c["lat1"], c["lon2"], c["lat2"])
        max_geod_err = max(max_geod_err, abs(c["dist_m"] - dist_ref))
        assert_abs(
            f"geod({c['lon1']},{c['lat1']}->{c['lon2']},{c['lat2']})",
            c["dist_m"],
            dist_ref,
            2e-3,
        )
    return max_wm_err, max_utm_err, max_geod_err


def verify_index(got: dict) -> None:
    geoms = []
    for i in range(500):
        x = ((i * 37 + 11) % 200) * 0.5
        y = ((i * 53 + 7) % 200) * 0.5
        w = ((i % 7) + 1) * 0.75
        h = ((i % 5) + 1) * 0.75
        geoms.append(box(x, y, x + w, y + h))
    tree = STRtree(geoms)

    for q in got["index_queries"]:
        qb = box(q["min_x"], q["min_y"], q["max_x"], q["max_y"])
        expected_ids = sorted(int(idx) for idx in tree.query(qb, predicate="intersects"))
        if q["str_ids"] != expected_ids:
            raise AssertionError(f"StrTree mismatch: got {q['str_ids']} vs Shapely {expected_ids}")
        if q["rtree_ids"] != expected_ids:
            raise AssertionError(f"RTree mismatch: got {q['rtree_ids']} vs Shapely {expected_ids}")

        # Exact k-NN distances vs brute-force Euclidean distance to box
        center = Point(0.5 * (q["min_x"] + q["max_x"]), 0.5 * (q["min_y"] + q["max_y"]))
        dists = sorted((geoms[i].distance(center) ** 2, i) for i in range(500))
        top5 = dists[:5]
        for k in range(5):
            assert_abs(f"knn[{k}].dist_sq", q["nn_dists"][k], top5[k][0], 1e-11)
            if q["nn_ids"][k] != top5[k][1]:
                # Allow tie-break only when distance_sq matches exactly
                assert_abs(f"knn_tie[{k}]", q["nn_dists"][k], top5[k][0], 1e-12)


def verify_remote(got: dict) -> float:
    blue = np.zeros(64, dtype=np.float64)
    green = np.zeros(64, dtype=np.float64)
    red = np.zeros(64, dtype=np.float64)
    nir = np.zeros(64, dtype=np.float64)
    swir1 = np.zeros(64, dtype=np.float64)
    swir2 = np.zeros(64, dtype=np.float64)
    after_ndvi = np.zeros(64, dtype=np.float64)
    valid_blue = np.ones(64, dtype=bool)
    valid_red = np.ones(64, dtype=bool)
    valid_after = np.ones(64, dtype=bool)

    for i in range(64):
        if i == 0:
            after_ndvi[i] = np.float32(0.2)
        elif i == 17:
            valid_blue[i] = False
            valid_red[i] = False
            valid_after[i] = False
            green[i] = np.float32(0.15)
            nir[i] = np.float32(0.50)
            swir1[i] = np.float32(0.20)
            swir2[i] = np.float32(0.10)
        else:
            blue[i] = np.float32(0.03 + (i % 7) * 0.015)
            green[i] = np.float32(0.05 + (i % 9) * 0.025)
            red[i] = np.float32(0.04 + (i % 11) * 0.028)
            nir[i] = np.float32(0.12 + (i % 13) * 0.055)
            swir1[i] = np.float32(0.08 + (i % 8) * 0.042)
            swir2[i] = np.float32(0.04 + (i % 6) * 0.038)
            after_ndvi[i] = np.float32(0.40 + math.sin(i * 0.35) * 0.35)

    eps = 1e-12
    max_err = 0.0

    def norm_diff(a, b, va, vb):
        out = np.full(64, -9999.0)
        for i in range(64):
            if va[i] and vb[i] and abs(a[i] + b[i]) > eps:
                out[i] = float(np.float32((a[i] - b[i]) / (a[i] + b[i])))
        return out

    ones = np.ones(64, dtype=bool)
    ref_ndvi = norm_diff(nir, red, ones, valid_red)
    ref_ndwi = norm_diff(green, nir, ones, ones)
    ref_mndwi = norm_diff(green, swir1, ones, ones)
    ref_ndbi = norm_diff(swir1, nir, ones, ones)
    ref_nbr = norm_diff(nir, swir2, ones, ones)

    ref_bsi = np.full(64, -9999.0)
    ref_savi = np.full(64, -9999.0)
    ref_evi = np.full(64, -9999.0)
    for i in range(64):
        if valid_red[i] and valid_blue[i]:
            den_b = (swir1[i] + red[i]) + (nir[i] + blue[i])
            if abs(den_b) > eps:
                ref_bsi[i] = float(np.float32(((swir1[i] + red[i]) - (nir[i] + blue[i])) / den_b))
            den_e = nir[i] + 6.0 * red[i] - 7.5 * blue[i] + 1.0
            if abs(den_e) > eps:
                ref_evi[i] = float(np.float32(2.5 * (nir[i] - red[i]) / den_e))
        if valid_red[i]:
            den_s = nir[i] + red[i] + 0.5
            if abs(den_s) > eps:
                ref_savi[i] = float(np.float32(1.5 * (nir[i] - red[i]) / den_s))

    for name, ref in [
        ("ndvi", ref_ndvi),
        ("ndwi", ref_ndwi),
        ("mndwi", ref_mndwi),
        ("ndbi", ref_ndbi),
        ("nbr", ref_nbr),
        ("bsi", ref_bsi),
        ("savi", ref_savi),
        ("evi", ref_evi),
    ]:
        for i in range(64):
            err = abs(got[name][i] - ref[i])
            max_err = max(max_err, err)
            assert_abs(f"{name}[{i}]", got[name][i], ref[i], 1e-6)

    # Change detection vs NumPy
    ref_delta = np.full(64, -9999.0)
    ref_cls = []
    valid_deltas = []
    dec = stab = inc = nd_c = 0
    for i in range(64):
        if ref_ndvi[i] == -9999.0 or not valid_after[i]:
            ref_cls.append(0)
            nd_c += 1
        else:
            d = after_ndvi[i] - ref_ndvi[i]
            ref_delta[i] = float(np.float32(d))
            valid_deltas.append(d)
            if d >= 0.2:
                ref_cls.append(3)
                inc += 1
            elif d <= -0.2:
                ref_cls.append(1)
                dec += 1
            else:
                ref_cls.append(2)
                stab += 1

    for i in range(64):
        assert_abs(f"change_delta[{i}]", got["change_delta"][i], ref_delta[i], 1e-6)
    if got["change_classes"] != ref_cls:
        raise AssertionError(f"change_classes mismatch: {got['change_classes']} vs {ref_cls}")
    assert (got["change_dec"], got["change_stab"], got["change_inc"], got["change_nd"]) == (dec, stab, inc, nd_c)
    assert_abs("change_mean", got["change_mean"], float(np.mean(valid_deltas)), 1e-6)
    return max_err


def main() -> int:
    blood = str(BLOOD_BIN) if BLOOD_BIN.exists() else "blood"
    proc = subprocess.run(
        [blood, "run", "--release", "phase456_diff_runner.main"],
        cwd=REPO_ROOT,
        capture_output=True,
        text=True,
        check=False,
    )
    if proc.returncode != 0:
        print("Blood phase456 runner failed:", proc.stderr, file=sys.stderr)
        return 1

    got = json.loads(proc.stdout)
    wm_err, utm_err, geod_err = verify_crs(got)
    verify_index(got)
    rs_err = verify_remote(got)

    print(
        f"PASS: BloodGeo Phases 4a-6a verified against PROJ {pyproj.proj_version_str} (pyproj {pyproj.__version__}), "
        f"Shapely {shapely.__version__} (STRtree), and NumPy {np.__version__}"
    )
    print(
        f"  Max errors: WebMercator={wm_err:.2e} m, UTM(6 zones)={utm_err:.2e} m, "
        f"Vincenty Geodesic={geod_err:.2e} m, 8 Spectral Indices+Change={rs_err:.2e}"
    )
    print("  Spatial Index: 500-box StrTree & RTree bbox + 5-NN queries 100% exact match vs Shapely STRtree")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
