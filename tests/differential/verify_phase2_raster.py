#!/usr/bin/env python3
"""Differential validation for BloodGeo Phase 2 (geo_raster + geo_io) vs NumPy & TIFF 6.0/GeoTIFF 1.1."""

import json
import struct
import subprocess
import sys
import tempfile
import zlib
from pathlib import Path
import numpy as np

BLOOD_BIN = Path.home() / ".blood" / "bin" / "blood"
REPO_ROOT = Path(__file__).resolve().parents[2]


def assert_close(name: str, got: float, expected: float, tol: float) -> None:
    err = abs(got - expected)
    denom = max(1.0, abs(expected))
    if err > tol * denom:
        raise AssertionError(
            f"{name}: BloodGeo={got!r} vs Ref={expected!r} (abs_err={err:.3e}, tol={tol:.1e})"
        )


def verify_tiff_binary_conformance(tif_path: Path, expected_arr: np.ndarray) -> None:
    """Independently parses TIFF 6.0 + GeoTIFF 1.1 tags and decompresses DEFLATE tiles using stdlib zlib."""
    raw = tif_path.read_bytes()
    assert raw[:2] == b"II", "Expected little-endian Classic TIFF"
    magic, ifd_off = struct.unpack_from("<HI", raw, 2)
    assert magic == 42, f"Expected TIFF magic 42, got {magic}"

    (num_entries,) = struct.unpack_from("<H", raw, ifd_off)
    tags = {}
    prev_tag = -1
    for i in range(num_entries):
        off = ifd_off + 2 + i * 12
        tag, ftype, count, val_or_off = struct.unpack_from("<HHII", raw, off)
        assert tag > prev_tag, f"TIFF 6.0 violation: IFD tags not sorted ascending ({prev_tag} -> {tag})"
        prev_tag = tag
        tags[tag] = (ftype, count, val_or_off, off)

    # Check required GeoTIFF tags exist
    for required in (256, 257, 258, 259, 277, 322, 323, 324, 325, 339, 33550, 33922, 34735, 42113):
        assert required in tags, f"Missing required GeoTIFF tag {required}"

    def read_u32_arr(tag_id: int) -> list[int]:
        ftype, count, val_or_off, eoff = tags[tag_id]
        data_off = eoff + 8 if count * 4 <= 4 else val_or_off
        return list(struct.unpack_from(f"<{count}I", raw, data_off))

    def read_u16_arr(tag_id: int) -> list[int]:
        ftype, count, val_or_off, eoff = tags[tag_id]
        data_off = eoff + 8 if count * 2 <= 4 else val_or_off
        return list(struct.unpack_from(f"<{count}H", raw, data_off))

    def read_f64_arr(tag_id: int) -> list[float]:
        ftype, count, val_or_off, _ = tags[tag_id]
        return list(struct.unpack_from(f"<{count}d", raw, val_or_off))

    w = tags[256][2]
    h = tags[257][2]
    tw = tags[322][2]
    th = tags[323][2]
    assert (w, h, tw, th) == (16, 12, 8, 8)
    assert tags[259][2] == 8, "Expected Compression=8 (DEFLATE)"

    # Verify GeoTIFF spatial tags & EPSG:3857 GeoKey
    scale = read_f64_arr(33550)
    tie = read_f64_arr(33922)
    assert scale == [10.0, 10.0, 0.0], scale
    assert tie == [0.0, 0.0, 0.0, 500000.0, 4000000.0, 0.0], tie
    gks = read_u16_arr(34735)
    assert gks[:4] == [1, 1, 0, 3], gks
    # ProjectedCSTypeGeoKey (3072) == 3857
    key_map = {gks[4 + k * 4]: gks[4 + k * 4 + 3] for k in range(gks[3])}
    assert key_map[1024] == 1 and key_map[1025] == 1 and key_map[3072] == 3857, key_map

    # Independently decompress every DEFLATE tile using Python's zlib and reconstruct raster!
    offsets = read_u32_arr(324)
    counts = read_u32_arr(325)
    recon = np.zeros((h, w), dtype=np.float32)
    tx_n = (w + tw - 1) // tw
    ty_n = (h + th - 1) // th
    for ty in range(ty_n):
        for tx in range(tx_n):
            idx = ty * tx_n + tx
            dec = zlib.decompress(raw[offsets[idx]: offsets[idx] + counts[idx]])
            tile = np.frombuffer(dec, dtype="<f4").reshape((th, tw))
            r0, c0 = ty * th, tx * tw
            rh, cw = min(th, h - r0), min(tw, w - c0)
            recon[r0: r0 + rh, c0: c0 + cw] = tile[:rh, :cw]
    assert np.array_equal(recon, expected_arr), "Independent zlib tile decode mismatch!"


def main() -> int:
    blood = str(BLOOD_BIN) if BLOOD_BIN.exists() else "blood"
    with tempfile.TemporaryDirectory(prefix="bloodgeo_p2_diff_") as tmp:
        proc = subprocess.run(
            [blood, "run", "--release", "phase2_diff_runner.main", "--", tmp],
            cwd=REPO_ROOT,
            capture_output=True,
            text=True,
            check=False,
        )
        if proc.returncode != 0:
            print("Blood phase2 runner failed:", proc.stderr, file=sys.stderr)
            return 1

        got = json.loads(proc.stdout)

        # Build exact expected 12x16 f32 raster
        h, w = 12, 16
        arr = np.zeros((h, w), dtype=np.float32)
        for r in range(h):
            for c in range(w):
                arr[r, c] = np.float32(-9999.0 if (r == 3 and c == 5) else (r * 2.5 + c * 1.25 + 10.0))

        # 1. Independent TIFF 6.0 + GeoTIFF 1.1 + zlib tile verification
        verify_tiff_binary_conformance(Path(got["geotiff_deflate_path"]), arr)

        # 2. Independent ASCII Grid check
        asc_lines = Path(got["asc_path"]).read_text().strip().splitlines()
        assert asc_lines[0] == "ncols 16" and asc_lines[1] == "nrows 12"

        # 3. Clip check: cols [2..8), rows [2..8)
        assert (got["clipped_w"], got["clipped_h"]) == (6, 6)
        assert_close("clipped_c", got["clipped_c"], 500020.0, 1e-12)
        assert_close("clipped_f", got["clipped_f"], 3999980.0, 1e-12)
        exp_clip = arr[2:8, 2:8].reshape(-1).astype(np.float64)
        for i, (g, e) in enumerate(zip(got["clipped_pixels"], exp_clip.tolist())):
            assert_close(f"clip[{i}]", g, e, 1e-6)

        # 4. Bilinear 2x downsampling check with NoData weight renormalization
        for dr in range(6):
            for dc in range(8):
                # Destination center (dc+0.5, dr+0.5) at 20m -> source pixel coord (2*dc+1.0, 2*dr+1.0)
                # Pixel-center index space: cx = 2*dc + 0.5, cy = 2*dr + 0.5 -> equal 0.25 weights on 2x2 block!
                block = arr[2 * dr: 2 * dr + 2, 2 * dc: 2 * dc + 2].astype(np.float64)
                valid_b = block[block != -9999.0]
                exp_bi = float(np.float32(np.mean(valid_b))) if valid_b.size > 0 else -9999.0
                assert_close(f"bilinear[{dr},{dc}]", got["bilinear_pixels"][dr * 8 + dc], exp_bi, 1e-5)

                # Nearest at (2*dc+1.0, 2*dr+1.0) -> floor = (2*dc+1, 2*dr+1)
                exp_nn = float(arr[2 * dr + 1, 2 * dc + 1])
                assert_close(f"nearest[{dr},{dc}]", got["nearest_pixels"][dr * 8 + dc], exp_nn, 1e-6)

        # 5. Parallel Welford/Chan stats vs NumPy
        valid = arr[arr != -9999.0].astype(np.float64)
        assert got["par_stats_count"] == int(valid.size)
        assert_close("par_mean", got["par_stats_mean"], float(np.mean(valid)), 1e-12)
        assert_close("par_std_pop", got["par_stats_std_pop"], float(np.std(valid, ddof=0)), 1e-12)

    print(f"PASS: Phase 2 differential validation matched NumPy {np.__version__} & TIFF 6.0/GeoTIFF 1.1 zlib conformance!")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
