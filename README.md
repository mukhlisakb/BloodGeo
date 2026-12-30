# BloodGeo

**Native, high-performance, memory-safe geospatial computing library and CLI written in the Blood programming language.**

> **Toolchain:** Pinned to `blood 0.0.27` (`workspace.blood`). Blood itself is pre-alpha with no backward-compatibility guarantee prior to Blood 1.0.

BloodGeo provides native raster processing, 10-dtype numerical kernels, OGC Simple Features computational geometry, coordinate reference system (CRS) transformations & geodesy, bulk/dynamic spatial indexing, remote sensing spectral analysis, and native file drivers (GeoTIFF, ASCII Grid, GeoJSON, WKT, WKB, CSV) — with **zero mandatory external runtime dependencies** (no GDAL, GEOS, or PROJ required).

---

## Table of Contents

- [Packages & Capability Isolation](#packages--capability-isolation)
- [Installation](#installation)
- [Library Usage Guide](#library-usage-guide)
  - [1. Project Setup (`package.blood`)](#1-project-setup-packageblood)
  - [2. Raster Processing & GeoTIFF I/O (`geo_raster`, `geo_io`)](#2-raster-processing--geotiff-io-geo_raster-geo_io)
  - [3. Computational Geometry & Vector I/O (`geo_geometry`, `geo_vector`, `geo_io`)](#3-computational-geometry--vector-io-geo_geometry-geo_vector-geo_io)
  - [4. Coordinate Transformations & Geodesy (`geo_crs`)](#4-coordinate-transformations--geodesy-geo_crs)
  - [5. Spatial Indexing: STR-Tree, R-Tree & Geohash (`geo_index`)](#5-spatial-indexing-str-tree-r-tree--geohash-geo_index)
  - [6. Remote Sensing Indices & Change Detection (`geo_remote`)](#6-remote-sensing-indices--change-detection-geo_remote)
  - [7. Numerical Computing & Zero-Alloc Kernels (`geo_numeric`)](#7-numerical-computing--zero-alloc-kernels-geo_numeric)
  - [8. Untrusted Input Safety (`ParseLimits`)](#8-untrusted-input-safety-parselimits)
- [Command-Line Interface (`bloodgeo`)](#command-line-interface-bloodgeo)
- [Verification, Differential Validation & Benchmarks](#verification-differential-validation--benchmarks)
- [Current Status & Roadmap](#current-status--roadmap)
- [Contributing](#contributing)

---

## Packages & Capability Isolation

BloodGeo is organized as modular Blood packages under `pkg/`. Six computational packages declare strictly `caps: []`, while the two parallel raster packages (`geo_raster`, `geo_remote`) declare only compute-only `[.Scheduler]` for `std.tasks.Tasks` parallelism. All 9 `pkg/*` modules declare **zero `ffi:` blocks**, and only `geo_io` and `geo_cli` hold host I/O capabilities:

| Package | Path | Capabilities | Purpose |
|---|---|---|---|
| `geo_core` | `pkg/geo_core` | `[]` | `Coord2D/3D/4D` (`@derive(std.SoA)`), `BBox`, `Extent`, `AffineTransform`, `Crs` metadata, `DType`, `NoData`, `ValidityMask`, `TileGrid`, `Metadata` (`SecureMap`), `ExecConfig`, `ParseLimits` |
| `geo_numeric` | `pkg/geo_numeric` | `[]` | 10-dtype `TypedBuffer`, checked casts & promotion, strided `NdLayout`, `Array2D/3D`, `MaskedArray2D`, zero-alloc kernels, `matmul_f64`, `convolve_3x3_f32`, Welford/Chan stats, histograms, percentiles |
| `geo_raster` | `pkg/geo_raster` | `[.Scheduler]` | `RasterBand`, `Raster`, band arithmetic, threshold/reclassify, `crop_window`, `clip_to_bbox`, `mask_raster`, `PoolTasks` parallel stats & Nearest/Bilinear resampling (zero host I/O) |
| `geo_geometry` | `pkg/geo_geometry` | `[]` | All 8 OGC SF types (XY/XYZ/XYM/XYZM), Shewchuk exact `orient2d`, planar measurements, winding-number PIP, `intersects`/`disjoint`/`within`/`contains`/`equals_exact`, `validate`, `convex_hull` |
| `geo_vector` | `pkg/geo_vector` | `[]` | `Feature` (SipHash `SecureMap` properties), `LayerSchema`, `FeatureCollection`, bbox & geometry spatial filtering |
| `geo_crs` | `pkg/geo_crs` | `[]` | `EPSG:4326`, `EPSG:3857`, WGS84 UTM `32601..32660`/`32701..32760` (4th-order Krüger), axis-order `Transformer`, `transform_bbox`, unit conversions, Haversine & WGS84 Vincenty geodesic distance |
| `geo_index` | `pkg/geo_index` | `[]` | Bulk-loaded flat-arena `StrTree`, dynamic quadratic-split `RTree` (`insert`/`delete`/`update`), exact best-first k-NN, base32 Geohash |
| `geo_remote` | `pkg/geo_remote` | `[.Scheduler]` | `NDVI`, `NDWI`, `MNDWI`, `NDBI`, `NBR`, `BSI`, `SAVI`, `EVI` and CRS/grid-enforced spectral `detect_index_change` (zero host I/O) |
| `geo_io` | `pkg/geo_io` | `[.Fs, .Scheduler]` | Driver registry (7 native drivers), bounded codecs (`None`/`PackBits`/`LZW`/`DEFLATE`/`Zstd` + predictor), Classic GeoTIFF 1.1, linear mmap `RasterDataset`, ASCII Grid, WKT, WKB/EWKB, RFC 7946 GeoJSON, spatial CSV |
| `geo_cli` | `cli/` | `[.Fs, .Stdio, .Env, .Clock, .Scheduler]` | Standalone `bloodgeo` CLI binary (`~1.2 MiB`) |

---

## Installation

### Prerequisites
- **Blood `0.0.27`** (`blood --version`)
- **Clang 16+** (Xcode Command Line Tools on macOS, Clang 16+ on Linux)

### Option A: Use BloodGeo as a Library via `blood pkg` (Git-Based Distribution)

Blood has no central package registry — packages are distributed natively from tagged Git releases (and GitHub Packages does not support native Blood packages). Pin to a published Git tag (for example `v0.1.0` once released; see [RELEASE.md](RELEASE.md)):

```sh
# Pure geospatial compute packages (caps: [], no capability flags needed)
blood pkg add github:mukhlisakb/BloodGeo@v0.1.0 --path pkg/geo_core
blood pkg add github:mukhlisakb/BloodGeo@v0.1.0 --path pkg/geo_numeric
blood pkg add github:mukhlisakb/BloodGeo@v0.1.0 --path pkg/geo_geometry
blood pkg add github:mukhlisakb/BloodGeo@v0.1.0 --path pkg/geo_vector
blood pkg add github:mukhlisakb/BloodGeo@v0.1.0 --path pkg/geo_crs
blood pkg add github:mukhlisakb/BloodGeo@v0.1.0 --path pkg/geo_index

# Parallel raster & remote sensing packages (compute-only .Scheduler capability; zero host I/O)
blood pkg add github:mukhlisakb/BloodGeo@v0.1.0 --path pkg/geo_raster --caps .Scheduler
blood pkg add github:mukhlisakb/BloodGeo@v0.1.0 --path pkg/geo_remote --caps .Scheduler

# File format drivers (grants filesystem .Fs + transitive .Scheduler via geo_raster)
blood pkg add github:mukhlisakb/BloodGeo@v0.1.0 --path pkg/geo_io --caps .Fs,.Scheduler
```

> **Installing only `geo_remote` or `geo_io` (without adding `geo_raster` directly):**
> Blood's capability model requires an explicit `Grant` in your root `package.blood` (or `workspace.blood`) when a transitive dependency requires `.Scheduler`:
>
> ```blood
> grants: [
>     Grant {
>         via: ["geo_io", "geo_raster"]
>         source: .Git { url: "https://github.com/mukhlisakb/BloodGeo.git", path: "pkg/geo_raster" }
>         caps: [.Scheduler]
>     }
> ]
> ```
>
> Run `blood pkg add ... --dry-run` at any time to preview exact `--caps` flags and `Grant` entries.

### Option B: Download Prebuilt `bloodgeo` CLI Binaries (GitHub Releases)

Prebuilt `bloodgeo` binaries (Linux `x86_64` and macOS `arm64`), per-module archives, source archives, and `SHA256SUMS.txt` are published on [GitHub Releases](https://github.com/mukhlisakb/BloodGeo/releases):

```sh
ver="v0.1.0"
host="linux-x86_64" # or "macos-arm64"
base="https://github.com/mukhlisakb/BloodGeo/releases/download/${ver}"
curl -fsSLO "${base}/bloodgeo-${ver}-${host}.tar.gz"
curl -fsSLO "${base}/SHA256SUMS.txt"
grep "  bloodgeo-${ver}-${host}.tar.gz\$" SHA256SUMS.txt | shasum -a 256 -c -
tar -xzf "bloodgeo-${ver}-${host}.tar.gz"
./bloodgeo --version
```

### Option C: Build from Source

```sh
git clone https://github.com/mukhlisakb/BloodGeo.git
cd BloodGeo
blood check && blood lint && blood test
blood build geo_cli.main -o bloodgeo
./bloodgeo --help
```

---

## Library Usage Guide

> **Note on Blood Syntax:** Blood has no `import` statements — symbols are always addressed by fully qualified package path (e.g., `geo_crs.Transformer.from_epsg(4326, 32748)`). All examples below follow verified Blood `0.0.27` APIs.

### 1. Project Setup (`package.blood`)

Running the `blood pkg add` commands above populates your external project's `package.blood` and `package.lock` automatically. A complete manifest looks like:

```blood
Package {
    name: "my_gis_app"
    version: "0.1.0"
    entry: "my_gis_app.main"
    caps: [.Fs, .Stdio, .Scheduler]
    deps: [
        Dep { name: "geo_core", source: .Git { url: "https://github.com/mukhlisakb/BloodGeo.git", tag: "v0.1.0", path: "pkg/geo_core" } }
        Dep { name: "geo_numeric", source: .Git { url: "https://github.com/mukhlisakb/BloodGeo.git", tag: "v0.1.0", path: "pkg/geo_numeric" } }
        Dep { name: "geo_crs", source: .Git { url: "https://github.com/mukhlisakb/BloodGeo.git", tag: "v0.1.0", path: "pkg/geo_crs" } }
        Dep { name: "geo_geometry", source: .Git { url: "https://github.com/mukhlisakb/BloodGeo.git", tag: "v0.1.0", path: "pkg/geo_geometry" } }
        Dep { name: "geo_vector", source: .Git { url: "https://github.com/mukhlisakb/BloodGeo.git", tag: "v0.1.0", path: "pkg/geo_vector" } }
        Dep { name: "geo_index", source: .Git { url: "https://github.com/mukhlisakb/BloodGeo.git", tag: "v0.1.0", path: "pkg/geo_index" } }
        Dep { name: "geo_raster", source: .Git { url: "https://github.com/mukhlisakb/BloodGeo.git", tag: "v0.1.0", path: "pkg/geo_raster" }, caps: [.Scheduler] }
        Dep { name: "geo_remote", source: .Git { url: "https://github.com/mukhlisakb/BloodGeo.git", tag: "v0.1.0", path: "pkg/geo_remote" }, caps: [.Scheduler] }
        Dep { name: "geo_io", source: .Git { url: "https://github.com/mukhlisakb/BloodGeo.git", tag: "v0.1.0", path: "pkg/geo_io" }, caps: [.Fs, .Scheduler] }
    ]
}
```

### 2. Raster Processing & GeoTIFF I/O (`geo_raster`, `geo_io`)

Open a GeoTIFF with zero-copy memory mapping (`linear struct RasterDataset`), read a window, clip to a bounding box, compute parallel tile statistics, resample with Bilinear interpolation, and write a tiled DEFLATE GeoTIFF:

```blood
namespace my_gis_app

pub fn process_raster(in_path: str, out_path: str) -> () needs { std.sys.Fs, std.tasks.Tasks } fails { geo_core.GeoError, geo_io.IoError } {
    let lim = geo_core.ParseLimits.default()

    // Linear zero-copy mmap handle — compiler enforces cleanup via defer
    let ds = geo_io.RasterDataset.open(in_path, lim)?
    defer geo_io.RasterDataset.close_quiet(move ds)

    // Read only a 256x256 window from the mmap without decoding the whole file
    let win = geo_core.RasterWindow.new(0, 0, 256, 256)?
    let sub = ds.read_window(win)?

    // Parallel deterministic Welford/Chan statistics (via PoolTasks)
    let cfg = geo_core.ExecConfig.default()
    if geo_raster.band_stats_par(sub.bands[0], cfg)? is .Some(st) {
        let _mean = st.mean
        let _std = st.std_pop
    }

    // 2x Bilinear downsampling in parallel with NoData weight renormalization
    let dst_gt = geo_core.AffineTransform.north_up(
        sub.transform.c,
        sub.transform.f,
        sub.transform.a * 2.0,
        (-sub.transform.e) * 2.0,
    )?
    let resampled_band = geo_raster.resample_band_par(
        sub.bands[0],
        sub.transform,
        128,
        128,
        dst_gt,
        .Bilinear,
        geo_core.NoData.Float(-9999.0),
        cfg,
    )?
    let out_raster = geo_raster.Raster.single_band(dst_gt, sub.crs.clone(), move resampled_band)?

    // Write tiled DEFLATE-compressed Classic GeoTIFF 1.1
    let write_opts = geo_io.GeoTiffWriteOptions {
        compression: .Deflate
        tiled: true
        tile_width: 64
        tile_height: 64
        rows_per_strip: 64
        horizontal_predictor: false
    }
    geo_io.write_geotiff(out_path, out_raster, write_opts)?
}
```

### 3. Computational Geometry & Vector I/O (`geo_geometry`, `geo_vector`, `geo_io`)

Parse WKT/WKB/GeoJSON, run exact Shewchuk spatial predicates, measure UTM-safe polygon areas, validate topology, compute convex hulls, and serialize RFC 7946 GeoJSON:

```blood
namespace my_gis_app

pub fn geometry_example(out_geojson: str) -> () needs { std.sys.Fs } fails { geo_core.GeoError, geo_io.IoError } {
    let lim = geo_core.ParseLimits.default()

    // Parse OGC WKT polygon with an interior hole
    let poly = geo_io.from_wkt(
        "POLYGON ((0 0, 10 0, 10 10, 0 10, 0 0), (3 3, 3 7, 7 7, 7 3, 3 3))",
        lim,
    )?
    let pt_in = geo_geometry.Geometry.point(1.0, 1.0)?
    let pt_hole = geo_geometry.Geometry.point(5.0, 5.0)?

    // Exact predicates & measurements (area = 100 - 16 = 84.0)
    assert geo_geometry.validate(poly) == .Valid
    assert (geo_geometry.planar_area(poly) - 84.0).abs() < 1e-10
    assert geo_geometry.within(pt_in, poly)
    assert geo_geometry.disjoint(pt_hole, poly)

    // Encode to ISO WKB (little-endian) or compute convex hull
    let _wkb_bytes = geo_io.to_wkb(poly, true)
    let _hull = geo_geometry.convex_hull(poly)?

    // Build a FeatureCollection (HashDoS-safe SecureMap properties) and write GeoJSON
    let fc = geo_vector.FeatureCollection.new(geo_core.Crs.wgs84())
    let feat = geo_vector.Feature.new(.Some(move poly))
    feat.set_prop("name", .Str("parcel-A"))
    feat.set_prop("area_m2", .Float(84.0))
    fc.push(move feat)
    geo_io.write_geojson(out_geojson, fc)?
}
```

### 4. Coordinate Transformations & Geodesy (`geo_crs`)

Transform coordinates between WGS84 (`EPSG:4326`), Web Mercator (`EPSG:3857`), and any WGS84 UTM Northern/Southern zone (`EPSG:32601..32660` / `32701..32760`), and compute sub-millimeter ellipsoidal distances:

```blood
namespace my_gis_app

pub fn crs_example() -> () fails { geo_core.GeoError, geo_crs.CrsError } {
    // WGS84 (lon, lat) -> UTM Zone 48S (Jakarta)
    let tx = geo_crs.Transformer.from_epsg(4326, 32748)?
    let jakarta_wgs84 = geo_core.Coord2D { x: 106.8456, y: -6.2088 }
    let jakarta_utm = tx.transform_point(jakarta_wgs84)?
    // jakarta_utm ≈ (704207.17 m, 9313358.34 m)

    // Densified bounding-box reprojection (16 segments per edge)
    let bb = geo_core.BBox.new(106.5, -6.5, 107.1, -6.0)?
    let _bb_utm = tx.transform_bbox(bb, 16)?

    // Ellipsoidal geodesic distance (Vincenty on WGS84, < 0.02 mm vs PROJ Geod)
    let singapore = geo_core.Coord2D { x: 103.8198, y: 1.3521 }
    let dist_m = geo_crs.geodesic_distance_m(jakarta_wgs84, singapore, geo_core.ELLIPSOID_WGS84)?
    assert dist_m > 890000.0 && dist_m < 910000.0
}
```

### 5. Spatial Indexing: STR-Tree, R-Tree & Geohash (`geo_index`)

Use `StrTree` for fast immutable bulk-loaded spatial queries and exact k-NN, or `RTree` for mutable workloads (`insert`, `update`, `delete`):

```blood
namespace my_gis_app

pub fn index_example() -> () fails { geo_core.GeoError } {
    // Bulk-loaded flat-arena STR-Tree (iterative traversal, zero recursion)
    let entries: Vec<geo_index.IndexEntry> = [
        geo_index.IndexEntry { bounds: geo_core.BBox.new(0.0, 0.0, 5.0, 5.0)?, id: 1 },
        geo_index.IndexEntry { bounds: geo_core.BBox.new(10.0, 10.0, 15.0, 15.0)?, id: 2 },
        geo_index.IndexEntry { bounds: geo_core.BBox.new(4.0, 4.0, 12.0, 12.0)?, id: 3 },
    ]
    let tree = geo_index.StrTree.build(entries.view_of(), 16)

    // Bounding-box intersection query
    let hits = Vec.new<u64>()
    tree.search_bbox(geo_core.BBox.new(3.0, 3.0, 6.0, 6.0)?, mut hits)

    // Exact best-first k-nearest-neighbor search
    let neighbors = tree.nearest_k(geo_core.Coord2D { x: 11.0, y: 11.0 }, 2)
    assert neighbors[0].id == 2 || neighbors[0].id == 3

    // Dynamic R-Tree with live insert/update/delete
    let rt = geo_index.RTree.new(16)
    rt.insert(entries[0])
    let _moved = rt.update(1, entries[0].bounds, geo_core.BBox.new(50.0, 50.0, 55.0, 55.0)?)

    // Geohash encode & decode
    let gh = geo_index.geohash_encode(106.8456, -6.2088, 7)?
    let gh_box = geo_index.geohash_decode_bbox(gh)?
    assert gh_box.contains_point(geo_core.Coord2D { x: 106.8456, y: -6.2088 })
}
```

### 6. Remote Sensing Indices & Change Detection (`geo_remote`)

Compute spectral indices with automatic NoData / NaN / zero-denominator masking, and run grid/CRS-enforced multitemporal spectral change detection:

```blood
namespace my_gis_app

pub fn remote_sensing_example(nir_tif: str, red_tif: str, before_ndvi_tif: str, after_ndvi_tif: str) -> () needs { std.sys.Fs } fails { geo_core.GeoError, geo_io.IoError } {
    let lim = geo_core.ParseLimits.default()

    // Compute NDVI from aligned NIR & Red rasters (fails CrsMismatch/GridMismatch if misaligned)
    let nir = geo_io.read_geotiff(nir_tif, lim)?
    let red = geo_io.read_geotiff(red_tif, lim)?
    let ndvi_raster = geo_remote.ndvi_rasters(nir, red)?
    geo_io.write_geotiff("ndvi_out.tif", ndvi_raster, geo_io.GeoTiffWriteOptions.default())?

    // Multitemporal spectral index differencing (after - before)
    let t1 = geo_io.read_geotiff(before_ndvi_tif, lim)?
    let t2 = geo_io.read_geotiff(after_ndvi_tif, lim)?
    let opts = geo_remote.ChangeDetectOptions.symmetric(0.2)?
    let res = geo_remote.detect_index_change(t1, t2, opts)?

    // Outputs: continuous Float32 delta raster, UInt8 class map (0=NoData, 1=Decrease, 2=Stable, 3=Increase), and summary
    geo_io.write_geotiff("delta.tif", res.delta, geo_io.GeoTiffWriteOptions.default())?
    geo_io.write_geotiff("classes.tif", res.classes, geo_io.GeoTiffWriteOptions.default())?
}
```

Available spectral indices in `geo_remote`: `ndvi`, `ndwi`, `mndwi`, `ndbi`, `nbr`, `bsi`, `savi`, `evi`.

### 7. Numerical Computing & Zero-Alloc Kernels (`geo_numeric`)

For high-throughput inner loops, use the zero-allocation `*_into` kernels (verified with `@budget(max_heap_allocs: 0)`):

```blood
namespace my_gis_app

pub fn zero_alloc_ndvi(nir: [f32], red: [f32], mut out: [f32]) -> () fails { geo_core.GeoError } {
    let nd = geo_core.NoData.Float(-9999.0)
    geo_numeric.normalized_diff_f32_into(nir, red, nd, nd, -9999.0f32, 1e-12f32, mut out)?
}
```

### 8. Untrusted Input Safety (`ParseLimits`)

All file parsers accept an explicit `geo_core.ParseLimits` struct to defend against malformed files, decompression bombs, cyclic IFDs, and vertex-bomb OOM attacks:

```blood
let strict_limits = geo_core.ParseLimits {
    max_raster_width: 16384
    max_raster_height: 16384
    max_in_memory_bytes: 256 * 1024 * 1024
    max_tile_bytes: 32 * 1024 * 1024
    max_geometry_depth: 32
    max_vertices_per_geometry: 1_000_000
    ..geo_core.ParseLimits.default()
}
```

---

## Command-Line Interface (`bloodgeo`)

All commands support both human-readable output and structured `--json` output for scripting and pipelines:

```sh
# Inspect registered native drivers
bloodgeo drivers --json

# Inspect raster or GeoJSON summary metadata
bloodgeo info scene.tif --json
bloodgeo info parcels.geojson --json

# Detailed GeoTIFF IFD layout, tile grid, compression & predictor inspection
bloodgeo inspect scene.tif --json

# Parallel per-band statistics (min, max, mean, std, p25/p50/p75)
bloodgeo stats scene.tif --json

# Element-wise raster calculator (add | sub | mul | div | min | max)
bloodgeo calc --a b1.tif --b b2.tif --op sub -o diff.tif --json

# Clip raster to world bounding box (minx,miny,maxx,maxy)
bloodgeo clip scene.tif clipped.tif --bbox 500000,9299000,502000,9301000 --json

# Translate formats & recompress (GeoTIFF <-> ASCII Grid, GeoJSON -> WKT/WKB)
bloodgeo translate raw.tif tiled_zstd.tif --compression zstd --tiled --json
bloodgeo translate parcels.geojson parcels.wkt --json

# Reproject a point or an entire GeoJSON FeatureCollection
bloodgeo transform --from 4326 --to 32748 --point 106.8456,-6.2088 --json
bloodgeo transform --from 4326 --to 3857 --in parcels.geojson -o parcels_3857.geojson --json

# Compute spectral indices (ndvi | ndwi | mndwi | ndbi | nbr)
bloodgeo ndvi --nir b08_nir.tif --red b04_red.tif -o ndvi.tif --index ndvi --json

# Multitemporal spectral change detection (continuous delta + UInt8 class map)
bloodgeo change-detect ndvi_2024.tif ndvi_2025.tif -o delta.tif --classes classes.tif --threshold 0.2 --json

# Run built-in native micro-benchmarks
bloodgeo benchmark --json
```

---

## Verification, Differential Validation & Benchmarks

### Run Full Local Verification Gate

```sh
blood check                                   # Typecheck & ownership check (0 errors)
blood lint                                    # Static soundness & hygiene linter (0 findings)
blood test                                    # All 48 unit, property, CLI, security & fuzz tests
blood bench --samples 10                      # Native -O3 microbenchmarks

# Coverage-guided VM fuzzing on untrusted binary/text parsers
blood test 'geo_io.fuzz: GeoTIFF & LZW decoders never trap on arbitrary bytes' --fuzz 200
blood test 'geo_io.fuzz: WKB, WKT, and GeoJSON parsers never trap on arbitrary bytes' --fuzz 200
```

### Run Differential Validation Suites (Optional: Python 3.12+ with `numpy`, `shapely`, `pyproj`)

```sh
python3 tests/differential/verify_phase1_numpy.py
python3 tests/differential/verify_phase2_raster.py
python3 tests/differential/verify_phase3a_geos.py
python3 tests/differential/verify_phase456_v01.py
```

### Verified Accuracy & Performance Baselines (`blood 0.0.27`, Apple Silicon arm64, `-O3`)

| Validation / Benchmark | Result |
|---|---|
| Web Mercator (`EPSG:4326↔3857`) vs PROJ `9.5.1` | Max error **`3.73e-9 m`** |
| UTM (6 global N/S zones) vs PROJ `9.5.1` | Max error **`1.58e-7 m`** |
| WGS84 Vincenty Geodesic vs PROJ `Geod` | Max error **`1.19e-5 m`** |
| 8 Spectral Indices + Change Detection vs NumPy `2.4.6` | Max error **`0.00e+00`** (bit-exact `f32`) |
| 500-box `StrTree` & `RTree` bbox + 5-NN vs Shapely `2.1.2` | **100% exact match** |
| `geo_numeric.bench_add_f32_64k` | **8.58 µs/iter** (~7.64 Gpx/s, 2.3 MiB RSS) |
| `geo_numeric.bench_normalized_diff_f32_64k` | **44.25 µs/iter** (~1.48 Gpx/s, 2.3 MiB RSS) |
| `geo_raster.bench_resample_bilinear_256` | **329.3 µs/iter** (~49.7 Mpx/s output, 2.0 MiB RSS) |
| `geo_geometry.bench_pip_64v` | **118.0 µs/iter** (~2.17M PIP queries/s, 1.5 MiB RSS) |
| `geo_crs.bench_transform_utm_10k` | **1.785 ms/iter** (~5.60M UTM transforms/s, 1.9 MiB RSS) |
| `geo_index.bench_strtree_10k` | **18.13 µs/iter** (~5.51M bbox queries/s, 2.9 MiB RSS) |

---

## Current Status & Roadmap

| Phase | Scope | Status |
|---|---|---|
| **Phase 0** | Blood `0.0.27` feasibility & executable PoCs (`poc/`) | Completed |
| **Phase 1** | Core model (`pkg/geo_core`) & 10-dtype numerical engine (`pkg/geo_numeric`) | **Validated** (vs NumPy `2.4.6`) |
| **Phase 2** | Raster engine (`pkg/geo_raster`) & GeoTIFF 1.1 / ASCII Grid / mmap (`pkg/geo_io`) | **Validated** (vs NumPy & TIFF 6.0/zlib) |
| **Phase 3a** | OGC Simple Features (`pkg/geo_geometry`), vector (`pkg/geo_vector`), WKT/WKB/GeoJSON/CSV | **Validated** (vs Shapely `2.1.2` / GEOS `3.13.1`) |
| **Phase 4a** | Native CRS (`4326`, `3857`, UTM N/S 60 zones) & geodesic distance (`pkg/geo_crs`) | **Validated** (vs PROJ `9.5.1`) |
| **Phase 5a** | `StrTree`, dynamic `RTree`, exact k-NN & Geohash (`pkg/geo_index`) | **Validated** (vs Shapely `2.1.2` `STRtree`) |
| **Phase 6a** | 8 spectral indices & spectral change detection (`pkg/geo_remote`) + `bloodgeo` CLI (`cli/`) | **Validated** (vs NumPy `2.4.6`) |
| **Phases 3b–11** | Full DE-9IM & boolean overlays, WKT2/LCC/Albers, COG/BigTIFF/Shapefile/GeoPackage/GeoParquet, terrain & hydrology, C/Python/Rust/WASM bindings | Planned |

---

## Contributing & Releasing

See [CONTRIBUTING.md](CONTRIBUTING.md) and [AGENTS.md](AGENTS.md) for engineering standards, capability isolation rules, and verification gates. See [RELEASE.md](RELEASE.md) for the complete release and package distribution runbook.
