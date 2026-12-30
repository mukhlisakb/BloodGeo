# Changelog

All notable changes to BloodGeo will be documented in this file.
Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and Semantic Versioning once `v0.1.0` is tagged.

## [Unreleased] — Phase 2 (Raster Engine & Priority-0 Raster Drivers)

### Added
- **`packages/geo_raster` (`caps: []`):** `RasterBand`, `Raster` (select/stack/crop/clip_to_bbox/mask), raster math (`binary_op_bands_f32`, `normalized_diff_bands`, `scale_offset_band`, `threshold_band`, `reclassify_band`), sequential & `PoolTasks` parallel Welford/Chan `band_stats_par`, histograms & percentiles, and sequential + parallel Nearest & Bilinear resampling with NoData weight renormalization.
- **`packages/geo_io` (`caps: [.Fs]`):** Modular driver registry (`list_drivers`, `find_driver`, magic-byte & path detection), native bounded codecs (Uncompressed, PackBits, TIFF LZW MSB early-change, RFC 1950 zlib/DEFLATE, Zstd) + horizontal differencing predictor (Tag 317=2), ESRI ASCII Grid (`.asc`) reader/writer, Classic GeoTIFF 1.1 / TIFF 6.0 encoder & decoder (LE/BE, stripped/tiled, chunky/planar, all 10 dtypes, GeoKeys, `GDAL_NODATA`, rotated `ModelTransformationTag`), and `linear struct RasterDataset` over zero-copy `std.ReadMap` supporting windowed & single-tile reads.
- Adversarial security tests (truncated files, bad magic, cyclic IFD loop attack, absurd dimensions, decompression bombs), 200-case VM fuzzer (`blood test --fuzz 200`), resampling benchmark, and independent Python TIFF 6.0/GeoTIFF 1.1/zlib + NumPy differential validator (`tests/differential/verify_phase2_raster.py`).

## [Unreleased] — Phase 1 (Core & Numerical Foundation)

### Added
- Root `workspace.blood` pinning `toolchain: "0.0.27"` with locked `verify` test dependency (`package.lock`).
- **`packages/geo_core` (`caps: []`):** `GeoError`, `CoordDim`, `Coord2D` (`@derive(std.SoA)`), `Coord3D`, `Coord4D`, `BBox`, `Extent`, GDAL-compatible `AffineTransform` (north-up, rotated, inverse, compose, window/bounds), `Crs` metadata (explicit units, axis order, ellipsoids), `DType` (all 10 types), NaN-aware `NoData`, `std.u64.popcount` bit-packed `ValidityMask`, `RasterWindow`, `TileGrid` (edge clamping + halo windows), `Metadata` (`std.SecureMap`), `ExecConfig`, `ParseLimits`, and `DriverDescriptor`.
- **`packages/geo_numeric` (`caps: []`):** Lossless `promote_dtype` matrix, checked vs saturating casts, checked `i64`/`u64` arithmetic, 10-dtype `TypedBuffer` with LE binary round-trip and `ParseLimits` ceilings, strided `NdLayout` (slicing, negative-stride flip, 2D transpose, NumPy broadcasting), `Array2D<T>`, `Array3D<T>`, `MaskedArray2D<T>`, zero-alloc element-wise & normalized-difference kernels (`@budget(max_heap_allocs: 0)`), masked ops, 2D `matmul_f64`, 3×3 spatial `convolve_3x3_f32`, deterministic Welford/Chan + Neumaier `StatsAccumulator`, `Histogram`, and linear-interpolated `percentile`/`median`.
- Property tests (`verify.property` for affine round-trip, `TileGrid` partition, Chan parallel variance merge), `blood bench` microbenchmarks, and 6-suite differential validation harness against NumPy `2.4.6` (`tests/differential/verify_phase1_numpy.py`).

## [Unreleased] — Phase 0 (Research, Feasibility & Architecture)

### Added
- Downloaded and archived official Blood `0.0.27` documentation (`docs/references/blood/`).
- Validated Blood `0.0.27` compiler, package management, capability enforcement, SIMD, `PoolTasks` parallelism, linear `ReadMap` mmap, `std.compress.zstd`, `std.json.Cursor`, `extern service` C FFI, `@export` C ABI (`staticlib` + `cdylib` + `--emit-header`), VM property testing/fuzzing, `blood bench`, and `blood profile` via executable PoCs in `poc/`.
- Authored complete Phase 0 technical documentation suite (`docs/PRD.md`, `ARCHITECTURE.md`, `DESIGN.md`, `DATA_MODEL.md`, `API_SPEC.md`, `ALGORITHMS.md`, `STANDARDS.md`, `TESTING.md`, `BENCHMARK.md`, `DEPENDENCIES.md`, `SECURITY.md`, `COMPATIBILITY.md`, `FEASIBILITY.md`, `FEATURE_MATRIX.md`, `RISK_REGISTER.md`, `ROADMAP.md`, `IMPLEMENTATION_PLAN.md`, and `docs/adr/0001`–`0005`).
- Added repository governance files (`README.md`, `AGENTS.md`, `CONTRIBUTING.md`, `CHANGELOG.md`).
