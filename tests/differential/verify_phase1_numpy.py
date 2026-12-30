#!/usr/bin/env python3
"""Differential validation for BloodGeo Phase 1 (geo_core + geo_numeric) vs NumPy."""

import json
import math
import subprocess
import sys
from pathlib import Path
import numpy as np

BLOOD_BIN = Path.home() / ".blood" / "bin" / "blood"
REPO_ROOT = Path(__file__).resolve().parents[2]


def assert_close(name: str, got: float, expected: float, tol: float) -> None:
    err = abs(got - expected)
    denom = max(1.0, abs(expected))
    if err > tol * denom:
        raise AssertionError(
            f"{name}: BloodGeo={got!r} vs NumPy={expected!r} (abs_err={err:.3e}, tol={tol:.1e})"
        )


def main() -> int:
    blood = str(BLOOD_BIN) if BLOOD_BIN.exists() else "blood"
    proc = subprocess.run(
        [blood, "run", "--release", "phase1_diff_runner.main"],
        cwd=REPO_ROOT,
        capture_output=True,
        text=True,
        check=False,
    )
    if proc.returncode != 0:
        print("Blood runner failed:", proc.stderr, file=sys.stderr)
        return 1

    got = json.loads(proc.stdout)

    # 1. Reconstruct exact 500-sample f64 dataset
    raw = []
    for i in range(500):
        if i % 37 == 0:
            raw.append(-9999.0)
        elif i % 53 == 0:
            raw.append(float("nan"))
        elif i % 97 == 0:
            raw.append(float("inf"))
        else:
            raw.append(math.sin(i * 0.13) * 100.0 + (i % 19) * 1.25 - 12.5)
    arr = np.array(raw, dtype=np.float64)
    valid = arr[np.isfinite(arr) & (arr != -9999.0)]

    assert got["f64_count"] == int(valid.size), (got["f64_count"], valid.size)
    assert got["f64_nodata_count"] == int(arr.size - valid.size)
    assert_close("min", got["f64_min"], float(np.min(valid)), 1e-12)
    assert_close("max", got["f64_max"], float(np.max(valid)), 1e-12)
    assert_close("sum", got["f64_sum"], float(np.sum(valid)), 1e-12)
    assert_close("mean", got["f64_mean"], float(np.mean(valid)), 1e-12)
    assert_close("var_pop", got["f64_var_pop"], float(np.var(valid, ddof=0)), 1e-12)
    assert_close("var_sample", got["f64_var_sample"], float(np.var(valid, ddof=1)), 1e-12)
    assert_close("std_pop", got["f64_std_pop"], float(np.std(valid, ddof=0)), 1e-12)
    assert_close("std_sample", got["f64_std_sample"], float(np.std(valid, ddof=1)), 1e-12)

    for q in (0, 10, 25, 50, 75, 90, 100):
        exp_p = float(np.percentile(valid, q, method="linear"))
        assert_close(f"p{q}", got[f"f64_p{q}"], exp_p, 1e-12)

    # 2. Histogram
    in_range = valid[(valid >= -100.0) & (valid <= 100.0)]
    exp_counts, _ = np.histogram(in_range, bins=10, range=(-100.0, 100.0))
    assert got["hist_counts"] == exp_counts.tolist(), (got["hist_counts"], exp_counts.tolist())
    assert got["hist_underflow"] == int(np.sum(valid < -100.0))
    assert got["hist_overflow"] == int(np.sum(valid > 100.0))

    # 3. NDVI / Normalized Difference (f32)
    nir = np.array([0.85, 0.42, 0.0, -9999.0, 0.71, np.nan, 0.33, 0.91], dtype=np.float32)
    red = np.array([0.15, 0.42, 0.0, 0.25, 0.19, 0.11, -9999.0, 0.09], dtype=np.float32)
    mask = np.isfinite(nir) & np.isfinite(red) & (nir != -9999.0) & (red != -9999.0) & (np.abs(nir + red) > 1e-12)
    exp_ndvi = np.where(mask, (nir - red) / np.where(mask, nir + red, 1.0), -9999.0).astype(np.float32)
    for i, (g, e) in enumerate(zip(got["ndvi_out"], exp_ndvi.tolist())):
        assert_close(f"ndvi[{i}]", g, e, 1e-6)

    # 4. Matrix multiply
    ma = np.array([[1.5, -2.0, 3.25, 0.5], [-4.0, 5.5, 0.0, 2.0], [7.0, -1.25, 2.5, -3.5]], dtype=np.float64)
    mb = np.array([[2.0, -1.0], [0.5, 3.5], [-2.5, 4.0], [1.25, -0.75]], dtype=np.float64)
    exp_mc = (ma @ mb).reshape(-1)
    for i, (g, e) in enumerate(zip(got["matmul_out"], exp_mc.tolist())):
        assert_close(f"matmul[{i}]", g, e, 1e-12)

    # 5. 3x3 Edge-Clamped Convolution
    img = np.array([
        [1.0, 2.0, 3.0, 4.0],
        [5.0, 6.0, 7.0, 8.0],
        [2.0, 4.0, 6.0, 8.0],
        [9.0, 7.0, 5.0, 3.0],
    ], dtype=np.float32)
    kernel = np.array([
        [0.05, 0.10, 0.05],
        [0.10, 0.40, 0.10],
        [0.05, 0.10, 0.05],
    ], dtype=np.float32)
    padded = np.pad(img, 1, mode="edge")
    exp_conv = []
    for r in range(4):
        for c in range(4):
            patch = padded[r:r+3, c:c+3].astype(np.float64)
            exp_conv.append(float(np.float32(np.sum(patch * kernel.astype(np.float64)))))
    for i, (g, e) in enumerate(zip(got["conv_out"], exp_conv)):
        assert_close(f"conv[{i}]", g, e, 1e-6)

    # 6. Row & Column Broadcasts
    base = np.array([[1.0, 2.0, 3.0], [4.0, 5.0, 6.0]], dtype=np.float64)
    exp_br = (base + np.array([10.0, 20.0, 30.0])).reshape(-1)
    exp_bc = (base + np.array([[100.0], [200.0]])).reshape(-1)
    for i, (g, e) in enumerate(zip(got["bcast_row_out"], exp_br.tolist())):
        assert_close(f"bcast_row[{i}]", g, e, 1e-12)
    for i, (g, e) in enumerate(zip(got["bcast_col_out"], exp_bc.tolist())):
        assert_close(f"bcast_col[{i}]", g, e, 1e-12)

    print(f"PASS: Phase 1 differential validation matched NumPy {np.__version__} across all 6 suites!")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
