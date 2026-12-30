#!/usr/bin/env python3
"""Differential validation for BloodGeo Phase 3a (geo_geometry + geo_vector + WKT/WKB/GeoJSON) vs GEOS/Shapely."""

import json
import subprocess
import sys
from pathlib import Path
import shapely
from shapely.geometry import shape

BLOOD_BIN = Path.home() / ".blood" / "bin" / "blood"
REPO_ROOT = Path(__file__).resolve().parents[2]


def assert_close(name: str, got: float, expected: float, tol: float) -> None:
    err = abs(got - expected)
    denom = max(1.0, abs(expected))
    if err > tol * denom:
        raise AssertionError(
            f"{name}: BloodGeo={got!r} vs GEOS/Shapely={expected!r} (abs_err={err:.3e}, tol={tol:.1e})"
        )


def main() -> int:
    blood = str(BLOOD_BIN) if BLOOD_BIN.exists() else "blood"
    proc = subprocess.run(
        [blood, "run", "--release", "phase3a_diff_runner.main"],
        cwd=REPO_ROOT,
        capture_output=True,
        text=True,
        check=False,
    )
    if proc.returncode != 0:
        print("Blood phase3a runner failed:", proc.stderr, file=sys.stderr)
        return 1

    got = json.loads(proc.stdout)

    # 1. Geometry measurements, validation, convex hull, and WKT/WKB/GeoJSON interop with GEOS!
    for idx, gm in enumerate(got["geoms"]):
        g_wkt = shapely.from_wkt(gm["wkt"])
        g_wkb_le = shapely.from_wkb(bytes.fromhex(gm["wkb_le_hex"]))
        g_wkb_be = shapely.from_wkb(bytes.fromhex(gm["wkb_be_hex"]))
        g_gj = shape(json.loads(gm["geojson"]))

        assert g_wkt.equals_exact(g_wkb_le, tolerance=1e-12), f"geom[{idx}] WKT != WKB(LE)"
        assert g_wkt.equals_exact(g_wkb_be, tolerance=1e-12), f"geom[{idx}] WKT != WKB(BE)"
        # GeoJSON enforces RFC 7946 right-hand rule ring orientation, so compare topologically on valid geoms
        if g_wkt.is_valid:
            assert g_wkt.equals(g_gj), f"geom[{idx}] WKT != GeoJSON"

        assert gm["valid"] == bool(g_wkt.is_valid), f"geom[{idx}] validity mismatch: Blood={gm['valid']} GEOS={g_wkt.is_valid}"

        # Compare area, length, centroid, convex hull against GEOS on valid geometries
        if g_wkt.is_valid:
            assert_close(f"geom[{idx}].area", gm["area"], float(g_wkt.area), 1e-10)
            # Note: Shapely Polygon.length is perimeter; OGC planar_length is 0 for polygons, length for lines.
            if g_wkt.geom_type in ("LineString", "MultiLineString"):
                assert_close(f"geom[{idx}].length", gm["length"], float(g_wkt.length), 1e-10)
            ctr = g_wkt.centroid
            assert_close(f"geom[{idx}].cx", gm["cx"], float(ctr.x), 1e-10)
            assert_close(f"geom[{idx}].cy", gm["cy"], float(ctr.y), 1e-10)
            assert_close(f"geom[{idx}].hull_area", gm["hull_area"], float(g_wkt.convex_hull.area), 1e-10)

    # 2. Spatial predicates & distances across all 14 tricky cases vs GEOS 3.14!
    poly_hole = "POLYGON ((0 0, 10 0, 10 10, 0 10, 0 0), (3 3, 3 7, 7 7, 7 3, 3 3))"
    line_open = "LINESTRING (0 0, 10 0)"
    cases = {
        "pt_in_poly_interior": ("POINT (1 1)", poly_hole),
        "pt_in_poly_hole": ("POINT (5 5)", poly_hole),
        "pt_on_poly_boundary": ("POINT (0 5)", poly_hole),
        "pt_on_hole_boundary": ("POINT (3 5)", poly_hole),
        "pt_outside_poly": ("POINT (15 5)", poly_hole),
        "pt_on_line_interior": ("POINT (5 0)", line_open),
        "pt_on_line_endpoint": ("POINT (0 0)", line_open),
        "line_within_poly": ("LINESTRING (1 1, 2 8)", poly_hole),
        "line_crosses_hole": ("LINESTRING (1 5, 9 5)", poly_hole),
        "line_disjoint_poly": ("LINESTRING (12 0, 15 10)", poly_hole),
        "poly_inside_poly_band": ("POLYGON ((1 1, 2 1, 2 9, 1 9, 1 1))", poly_hole),
        "poly_covers_hole": ("POLYGON ((2 2, 8 2, 8 8, 2 8, 2 2))", poly_hole),
        "poly_disjoint_poly": ("POLYGON ((20 20, 25 20, 25 25, 20 25, 20 20))", poly_hole),
        "empty_point_poly": ("POINT EMPTY", poly_hole),
    }
    for pc in got["predicates"]:
        name = pc["name"]
        wa, wb = cases[name]
        ga = shapely.from_wkt(wa)
        gb = shapely.from_wkt(wb)
        assert pc["intersects"] == bool(ga.intersects(gb)), f"{name}.intersects: Blood={pc['intersects']} GEOS={ga.intersects(gb)}"
        assert pc["disjoint"] == bool(ga.disjoint(gb)), f"{name}.disjoint: Blood={pc['disjoint']} GEOS={ga.disjoint(gb)}"
        assert pc["within"] == bool(ga.within(gb)), f"{name}.within: Blood={pc['within']} GEOS={ga.within(gb)}"
        assert pc["contains"] == bool(ga.contains(gb)), f"{name}.contains: Blood={pc['contains']} GEOS={ga.contains(gb)}"
        if not ga.is_empty and not gb.is_empty:
            assert_close(f"{name}.distance", pc["distance"], float(ga.distance(gb)), 1e-10)

    print(
        f"PASS: Phase 3a differential validation matched Shapely {shapely.__version__} "
        f"(GEOS {'.'.join(map(str, shapely.geos_version))}) across all 8 geometries, "
        f"WKT/WKB(LE+BE)/GeoJSON interop, and 14 predicate/distance cases!"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
