# Contributing to BloodGeo

## Prerequisites

- **Blood toolchain:** `0.0.27` (pinned in `workspace.blood`). Install via `blood toolchain install 0.0.27` or the official installer (`https://blood-lang.org/`).
- **C compiler:** Clang 16+ (Apple Clang 21 verified on macOS arm64).
- **Reference tools (optional, for differential tests & benchmarks):**
  - PROJ 9.x (`libproj`, `pyproj`)
  - GEOS 3.12+ (`libgeos_c`, `shapely`)
  - GDAL 3.8+ (`gdalinfo`, `rasterio`)
  - Python 3.12+ with `numpy`

## Standard Workflow

1. Read the relevant architecture and specification docs in `docs/`.
2. Check Blood stdlib and first-party packages before writing new helpers (`blood map --sig`, `blood pkg search`).
3. Write unit, edge-case, and property tests before or alongside implementation.
4. Implement the smallest correct native solution.
5. Run the local verification gate:
   ```sh
   blood check
   blood lint
   blood test
   ```
6. For numeric, geometry, raster, or CRS work, run differential validation against the reference implementation (NumPy, GEOS, GDAL, PROJ) and record tolerances.
7. For performance-sensitive paths, run `blood bench` and `blood profile --alloc`, ensuring no unintended heap allocations or buffer copies.
8. Update `docs/FEATURE_MATRIX.md`, `CHANGELOG.md`, and relevant ADRs if introducing architectural changes.

## Code Standards

- Follow `blood guide style` and `blood guide naming` (UpperCamel types/variants/traits/services, snake_case functions/vars, no package-name stutter).
- Keep pure packages strictly `caps: []`.
- Explicitly document formulas, units (degrees vs meters), axis ordering, NoData semantics, and edge cases in `///` doc comments.
- Treat every external file and byte stream as hostile untrusted input.
- Review third-party licenses before adapting any algorithm, table, or fixture.
