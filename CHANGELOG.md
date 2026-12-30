# Changelog

All notable changes to BloodGeo will be documented in this file.
Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and Semantic Versioning once `v0.1.0` is tagged.

## [0.1.0] — Milestone M1 Vertical Slice (Phases 0–6a + MVP CLI)

### Added
- **`pkg/geo_crs` (`caps: []`):** Native EPSG registry (`4326`, `3857`, WGS84 UTM `32601..32660`/`32701..32760`), explicit linear/angular unit conversions, exact-origin Web Mercator, Krüger/Karney 4th-order conformal UTM forward/inverse, axis-order-aware `Transformer` (`transform_point`, zero-alloc `transform_slice`, densified `transform_bbox`), spherical Haversine (`spherical_distance_m`), and WGS84 ellipsoidal Vincenty geodesic distance (`geodesic_distance_m`). Validated against PROJ `9.5.1` (`pyproj 3.7.2`): max error `3.73e-9 m` (Web Mercator), `1.58e-7 m` (UTM), `1.19e-5 m` (geodesic).
- **`pkg/geo_index` (`caps: []`):** Bulk-loaded flat-arena `StrTree` (iterative bbox/point search + exact best-first min-heap `nearest_k`), dynamic quadratic-split `RTree` (`insert`, `delete`, `update`, `search_bbox`, `nearest_k`), and base32 Geohash (`geohash_encode`, `geohash_decode_bbox`). Validated 100% exact against Shapely `2.1.2` `STRtree`.
- **`pkg/geo_remote` (`caps: []`):** Native spectral indices (`ndvi`, `ndwi`, `mndwi`, `ndbi`, `nbr`, `bsi`, `savi`, `evi`, `ndvi_rasters`) with strict NoData/NaN/zero-denominator masking and multitemporal spectral index differencing (`detect_index_change`) enforcing matching CRS and pixel grids. Validated bit-exact (`f32`) against NumPy `2.4.6`.
- **`cli/` (`geo_cli`, `bloodgeo` v0.1.0 binary ~1.2 MiB):** Standalone CLI exposing `info`, `inspect`, `stats`, `calc`, `clip`, `translate`, `transform`, `ndvi`, `change-detect`, `drivers`, and `benchmark` with human-readable and structured `--json` output, delegating all computation to `pkg/geo_*`.
- **Differential suite (`tests/differential/verify_phase456_v01.py`):** Automated validation against PROJ, Shapely, and NumPy integrated into GitHub Actions CI and Release workflows.

## [Unreleased] — Phase 3a (Vector, Geometry Engine & Priority-0 Vector Drivers)

### Added
- **`pkg/geo_geometry` (`caps: []`):** Flat `CoordSeq` (XY/XYZ/XYM/XYZM), all 8 OGC Simple Features geometry types, Shewchuk (1997) adaptive exact `orient2d` & segment intersection predicates, shifted-Shoelace area/centroid/length/perimeter/distance (UTM precision-safe), exact winding-number PIP + holes, OGC `intersects`/`disjoint`/`within`/`contains`/`equals_exact`, ring orientation (`orient_polygon`), topology `validate` (self-intersections, holes outside exterior, overlapping holes), and Andrew's Monotone Chain `convex_hull`.
- **`pkg/geo_vector` (`caps: []`):** `Feature` (SipHash-1-3 `std.SecureMap` properties), `FeatureId`, `PropertyValue`, `LayerSchema`, `FeatureCollection` with bbox aggregation and spatial filtering (`filter_bbox_indices`, `filter_intersects_indices`).
- **`pkg/geo_io` (Priority-0 Vector Drivers):** Native OGC WKT reader/writer (all 8 types, EMPTY, Z/M/ZM), ISO WKB + EWKB reader & LE/BE ISO WKB writer (with pre-alloc vertex-bomb check), RFC 7946 GeoJSON streaming parser (`std.json.Cursor`) & right-hand-rule serializer, and RFC 4180 spatial CSV (XY & WKT) over Blood's `csv` package. Driver registry updated to 7 native drivers.
- Adversarial security tests (WKB 4B-vertex OOM bomb, WKT/GeoJSON recursion depth exhaustion), 200-case VM fuzz test (`477` edges, 0 traps), exact PIP benchmark (`2.17M queries/s`), and differential validation against Shapely `2.1.2` / GEOS `3.13.1` (`tests/differential/verify_phase3a_geos.py`).

## [Unreleased] — Phase 2 (Raster Engine & Priority-0 Raster Drivers)

### Added
- **`pkg/geo_raster` (`caps: []`):** `RasterBand`, `Raster` (select/stack/crop/clip_to_bbox/mask), raster math (`binary_op_bands_f32`, `normalized_diff_bands`, `scale_offset_band`, `threshold_band`, `reclassify_band`), sequential & `PoolTasks` parallel Welford/Chan `band_stats_par`, histograms & percentiles, and sequential + parallel Nearest & Bilinear resampling with NoData weight renormalization.
- **`pkg/geo_io` (`caps: [.Fs]`):** Modular driver registry (`list_drivers`, `find_driver`, magic-byte & path detection), native bounded codecs (Uncompressed, PackBits, TIFF LZW MSB early-change, RFC 1950 zlib/DEFLATE, Zstd) + horizontal differencing predictor (Tag 317=2), ESRI ASCII Grid (`.asc`) reader/writer, Classic GeoTIFF 1.1 / TIFF 6.0 encoder & decoder (LE/BE, stripped/tiled, chunky/planar, all 10 dtypes, GeoKeys, `GDAL_NODATA`, rotated `ModelTransformationTag`), and `linear struct RasterDataset` over zero-copy `std.ReadMap` supporting windowed & single-tile reads.
- Adversarial security tests (truncated files, bad magic, cyclic IFD loop attack, absurd dimensions, decompression bombs), 200-case VM fuzzer (`blood test --fuzz 200`), resampling benchmark, and independent Python TIFF 6.0/GeoTIFF 1.1/zlib + NumPy differential validator (`tests/differential/verify_phase2_raster.py`).

## [Unreleased] — Phase 1 (Core & Numerical Foundation)

### Added
- Root `workspace.blood` pinning `toolchain: "0.0.27"` with locked `verify` test dependency (`package.lock`).
- **`pkg/geo_core` (`caps: []`):** `GeoError`, `CoordDim`, `Coord2D` (`@derive(std.SoA)`), `Coord3D`, `Coord4D`, `BBox`, `Extent`, GDAL-compatible `AffineTransform` (north-up, rotated, inverse, compose, window/bounds), `Crs` metadata (explicit units, axis order, ellipsoids), `DType` (all 10 types), NaN-aware `NoData`, `std.u64.popcount` bit-packed `ValidityMask`, `RasterWindow`, `TileGrid` (edge clamping + halo windows), `Metadata` (`std.SecureMap`), `ExecConfig`, `ParseLimits`, and `DriverDescriptor`.
- **`pkg/geo_numeric` (`caps: []`):** Lossless `promote_dtype` matrix, checked vs saturating casts, checked `i64`/`u64` arithmetic, 10-dtype `TypedBuffer` with LE binary round-trip and `ParseLimits` ceilings, strided `NdLayout` (slicing, negative-stride flip, 2D transpose, NumPy broadcasting), `Array2D<T>`, `Array3D<T>`, `MaskedArray2D<T>`, zero-alloc element-wise & normalized-difference kernels (`@budget(max_heap_allocs: 0)`), masked ops, 2D `matmul_f64`, 3×3 spatial `convolve_3x3_f32`, deterministic Welford/Chan + Neumaier `StatsAccumulator`, `Histogram`, and linear-interpolated `percentile`/`median`.
- Property tests (`verify.property` for affine round-trip, `TileGrid` partition, Chan parallel variance merge), `blood bench` microbenchmarks, and 6-suite differential validation harness against NumPy `2.4.6` (`tests/differential/verify_phase1_numpy.py`).

## [Unreleased] — Phase 0 (Research, Feasibility & Architecture)

### Added
- Downloaded and archived official Blood `0.0.27` documentation (`docs/references/blood/`).
- Validated Blood `0.0.27` compiler, package management, capability enforcement, SIMD, `PoolTasks` parallelism, linear `ReadMap` mmap, `std.compress.zstd`, `std.json.Cursor`, `extern service` C FFI, `@export` C ABI (`staticlib` + `cdylib` + `--emit-header`), VM property testing/fuzzing, `blood bench`, and `blood profile` via executable PoCs in `poc/`.
- Authored complete Phase 0 technical documentation suite (`docs/PRD.md`, `ARCHITECTURE.md`, `DESIGN.md`, `DATA_MODEL.md`, `API_SPEC.md`, `ALGORITHMS.md`, `STANDARDS.md`, `TESTING.md`, `BENCHMARK.md`, `DEPENDENCIES.md`, `SECURITY.md`, `COMPATIBILITY.md`, `FEASIBILITY.md`, `FEATURE_MATRIX.md`, `RISK_REGISTER.md`, `ROADMAP.md`, `IMPLEMENTATION_PLAN.md`, and `docs/adr/0001`–`0005`).
- Added repository governance files (`README.md`, `AGENTS.md`, `CONTRIBUTING.md`, `CHANGELOG.md`).
