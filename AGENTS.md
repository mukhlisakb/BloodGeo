# AGENTS.md — BloodGeo Engineering Guide

This repository uses the **Blood programming language** pinned to **`toolchain: "0.0.27"`**.

## Mandatory Rules for AI Agents & Contributors

1. **Never invent Blood syntax, stdlib APIs, or CLI commands.** Verify every symbol against:
   - `.agents/skills/blood/SKILL.md` and `.agents/skills/blood/references/*.md`
   - `docs/references/blood/guides/*.txt`
   - Live compiler inspection: `blood map --sig 'std.*<kw>*'`, `blood show --docs <SYM>`, `blood pkg search <kw>`
2. **Respect Blood's real semantics (verified on `0.0.27`):**
   - No imports: use fully qualified paths (`geo_core.Coord2D`, `std.f64.sin`), except `@prelude` items (`Vec`, `Box`, `Option`, `Result`, `Map`, `Set`, `Ordering`, `NotFound`, `Shared`, `Mutex`, `Atomic`).
   - No `let mut`, no `as` casts, no `/* */` comments, no arithmetic operator overloading, no `dyn` trait objects, no associated types, no generic trait methods.
   - Use `pub` for exports and `priv` for hidden items/fields; never leave new helpers bare.
   - Prefer borrowing (`v[i]`, `get_view`, `view_of`) and `move` over `.clone()`; never put `Clone` in `@derive(...)`.
   - Use `std.SecureMap` (not `std.Map`/`std.Set`) whenever keys come from untrusted geospatial files.
   - Use `linear` handles with `defer` cleanup for files, memory maps (`std.ReadMap`), and FFI handles.
   - Never use recursive enum `match move` on large trees/geometries (causes $O(N^2)$ tail cloning); use `Vec` index arenas or explicit `Box<T>`.
3. **Capability discipline:**
   - Pure computation packages (`geo_core`, `geo_numeric`, `geo_geometry`, `geo_crs`, `geo_index`, `geo_vector`, `geo_terrain`, `geo_hydrology`, `geo_analysis`) MUST declare `caps: []` and ZERO `ffi:` blocks.
   - Parallel compute packages exposing `std.tasks.Tasks` APIs (`geo_raster`, `geo_remote`) MUST declare at most `caps: [.Scheduler]` (compute-only parallelism; ZERO host I/O caps like `.Fs`/`.Net`/`.Env`/`.Random` and ZERO `ffi:` blocks).
   - Only `geo_io`, `drivers/*`, `backends/*`, `bindings/*`, and `cli` may declare host I/O `caps` or `ffi:`.
4. **Verification gate (every change):**
   - `blood check` — 0 errors.
   - `blood lint` — 0 findings (no `silent_catch`, `unwired_export`, `silent_try_discard`).
   - `blood test` — all unit, integration, and property tests passing.
   - Differential validation against PROJ / GEOS / GDAL / NumPy where applicable.
   - Update `docs/FEATURE_MATRIX.md` and `docs/ROADMAP.md` statuses honestly.
5. **Untrusted input safety:**
   - All file parsers (GeoTIFF, GeoJSON, WKB, WKT, Shapefile, etc.) MUST enforce explicit resource limits (max dimensions, max nesting depth, checked byte offsets, `max_out` on `std.compress.*`).
6. **Honesty about status:**
   - Never mark a feature `Validated` or `Production Ready` from compilation alone.
   - Never fabricate benchmark numbers or claim GDAL/GEOS/PROJ parity without passing conformance tests.
