# BloodGeo

**Native high-performance geospatial computing library written in the Blood programming language.**

> **Toolchain:** Pinned to `blood 0.0.27` (`workspace.blood`). Blood itself is early pre-alpha with no backward-compatibility guarantee prior to Blood 1.0.

## Vision

BloodGeo is a long-term, native-first, memory-safe geospatial computing library built in Blood with zero garbage collection, compile-time capability isolation (`caps: []` on all pure compute packages), checked arithmetic, and predictable memory usage. Core raster, numerical, geometry, CRS, spatial indexing, and remote sensing capabilities run natively without requiring GDAL, GEOS, or PROJ.

## Current Status

| Phase | Scope | Status |
|---|---|---|
| **Phase 0** | Blood `0.0.27` feasibility & executable PoCs (`poc/`) | Completed |
| **Phase 1** | Core geospatial model (`pkg/geo_core`) & 10-dtype numerical engine (`pkg/geo_numeric`) | **Validated** (vs NumPy `2.4.6`) |
| **Phase 2** | Raster engine (`pkg/geo_raster`) & Priority-0 native raster drivers (`pkg/geo_io`: GeoTIFF 1.1, ASCII Grid, 5 codecs, linear `ReadMap` mmap) | **Validated** (vs NumPy `2.4.6` & independent TIFF 6.0/zlib) |
| **Phase 3a** | OGC Simple Features geometry (`pkg/geo_geometry`), vector model (`pkg/geo_vector`), & native WKT/WKB/GeoJSON/CSV drivers (`pkg/geo_io`) | **Validated** (vs Shapely `2.1.2` / GEOS `3.13.1`) |
| **Phase 4a / 5a / 6a** | Native CRS (`4326↔3857` + geodesic), STR/R-Tree spatial indexing, Remote Sensing indices (`NDVI`/`NDWI`/`NDBI`/`NBR`/`BSI`), & v0.1.0 CLI | Next |
| **Phases 3b–11** | Full DE-9IM & overlays, full CRS/WKT2, advanced drivers, terrain/hydrology, C/Python/Rust/WASM bindings, HPC optimization | Planned |

## Architecture & Packages

All pure computational packages declare `caps: []` and zero `ffi:` blocks, statically preventing accidental host I/O or native dependency creep:

```text
BloodGeo/
├── workspace.blood                 # Pins toolchain: "0.0.27"
├── package.lock                    # Pinned Blood dependencies (verify, csv)
├── pkg/
│   ├── geo_core/                   # (caps: []) Coords (SoA), BBox, Extent, AffineTransform, CRS meta, DType, NoData, ValidityMask, TileGrid, Metadata (SecureMap), ExecConfig, ParseLimits
│   ├── geo_numeric/                # (caps: []) 10-dtype TypedBuffer, checked casts & promotion, strided NdLayout, Array2D/3D, MaskedArray2D, zero-alloc ops, matmul, 3x3 conv, Welford/Chan stats, histograms, percentiles
│   ├── geo_raster/                 # (caps: []) RasterBand, Raster, band math, threshold/reclass, crop/clip/mask, PoolTasks parallel stats & Nearest/Bilinear resampling
│   ├── geo_geometry/               # (caps: []) All 8 OGC SF geometry types (XY..XYZM), Shewchuk exact orient2d, measurements, winding-number PIP, intersects/disjoint/within/contains, topology validation, convex hull
│   ├── geo_vector/                 # (caps: []) Feature (SecureMap props), LayerSchema, FeatureCollection, spatial bbox & intersects filtering
│   └── geo_io/                     # (caps: [.Fs]) Driver registry (7 native drivers), bounded codecs (None/PackBits/LZW/DEFLATE/Zstd + predictor), ASCII Grid, Classic GeoTIFF 1.1, linear ReadMap RasterDataset, WKT, WKB/EWKB, RFC 7946 GeoJSON, spatial CSV
├── tests/
│   └── differential/               # Automated differential validation suites against NumPy, TIFF/zlib & Shapely/GEOS
└── poc/                            # Phase 0 executable Blood 0.0.27 capability PoCs (SIMD, PoolTasks, ReadMap, C FFI/ABI)
```

## Quick Start & Verification

### Prerequisites
- **Blood `0.0.27`** (`blood --version`)
- **Clang 16+** (Xcode Command Line Tools on macOS, Clang 16+ on Linux)
- *(Optional, for differential suites)* Python 3.12+ with `numpy` and `shapely`

### Build, Lint, Test & Benchmark

```sh
# Typecheck & ownership check (0 errors)
blood check

# Static soundness & hygiene linter (0 findings)
blood lint

# Run unit, property (verify), zero-alloc (@budget), security & VM fuzz tests
blood test

# Run coverage-guided VM fuzzing on raster & vector parsers
blood test 'geo_io.fuzz: GeoTIFF & LZW decoders never trap on arbitrary bytes' --fuzz 200
blood test 'geo_io.fuzz: WKB, WKT, and GeoJSON parsers never trap on arbitrary bytes' --fuzz 200

# Run native -O3 microbenchmarks
blood bench --samples 10
```

### Run Differential Validation Suites

```sh
python3 tests/differential/verify_phase1_numpy.py
python3 tests/differential/verify_phase2_raster.py
python3 tests/differential/verify_phase3a_geos.py
```

## Key Verified Highlights (`blood 0.0.27`, Apple Silicon arm64, `-O3`)

- **Zero-Allocation Hot Kernels:** Inner pixel kernels (`add_f32_into`, `normalized_diff_f32_into`) verified with `@budget(max_heap_allocs: 0)` and `blood profile --alloc`.
- **Untrusted Input Safety:** All raster/TIFF and WKB/WKT/GeoJSON parsers enforce explicit `ParseLimits`, checked byte offsets, pre-alloc WKB vertex-bomb checks, recursion depth ceilings, cyclic-IFD detection via keyed SipHash-1-3 `std.SecureMap`, and strict `max_out` decompression-bomb caps.
- **Measured Baselines (checked integer overflow & bounds checks enabled):**
  - `geo_numeric.bench_add_f32_64k`: **8.58 µs/iter** (~7.64 Gpixels/s, 2.3 MiB RSS)
  - `geo_numeric.bench_normalized_diff_f32_64k`: **44.25 µs/iter** (~1.48 Gpixels/s, 2.3 MiB RSS)
  - `geo_numeric.bench_stats_f32_64k`: **433.8 µs/iter** (~151 Mpixels/s, 1.8 MiB RSS)
  - `geo_raster.bench_resample_bilinear_256`: **329.3 µs/iter** (~49.7 Mpixels/s output, 2.0 MiB RSS)
  - `geo_geometry.bench_pip_64v`: **118.0 µs/iter** (256 exact Shewchuk PIP queries on 64-vertex ring ≈ **2.17M queries/s**, 1.5 MiB RSS)

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) and [AGENTS.md](AGENTS.md) for engineering standards, capability rules, and verification gates.
