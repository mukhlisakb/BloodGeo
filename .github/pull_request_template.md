## Summary

<!-- Briefly explain what changed and why. -->

## Package & Capability Impact

- [ ] Pure compute packages (`pkg/geo_core`, `pkg/geo_numeric`, `pkg/geo_raster`, `pkg/geo_geometry`, `pkg/geo_vector`) keep `caps: []` and zero `ffi:`
- [ ] All untrusted input parsers enforce explicit `ParseLimits` and `max_out` decompression caps
- [ ] No `docs/` files are staged or committed

## Verification Checklist

- [ ] `blood check` passes (0 errors)
- [ ] `blood lint` passes (0 findings)
- [ ] `blood test` passes (all unit, property & fuzz tests)
- [ ] Relevant differential validation suites pass (`verify_phase1_numpy.py`, `verify_phase2_raster.py`, `verify_phase3a_geos.py`)
- [ ] `CHANGELOG.md` updated if user-facing behavior changed
