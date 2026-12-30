#!/usr/bin/env bash
# End-to-end validation of BloodGeo package installation, transitive dependency
# resolution, compilation, and execution from clean external Blood projects
# using the official `blood pkg` package manager.
set -euo pipefail

TAG="v0.0.0-verify"
USE_WORKING_TREE="false"
REPO_DIR="$(pwd)"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --tag)
      TAG="$2"
      shift 2
      ;;
    --working-tree)
      USE_WORKING_TREE="true"
      shift
      ;;
    --repo-dir)
      REPO_DIR="$2"
      shift 2
      ;;
    -h|--help)
      echo "Usage: $0 [--tag <vX.Y.Z>] [--working-tree] [--repo-dir <dir>]"
      exit 0
      ;;
    *)
      echo "ERROR: unknown argument: $1" >&2
      exit 2
      ;;
  esac
done

if ! command -v blood >/dev/null 2>&1; then
  echo "ERROR: 'blood' compiler not found in PATH" >&2
  exit 1
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/bloodgeo-ext-verify.XXXXXX")"
cleanup() {
  rm -rf "$WORK"
}
trap cleanup EXIT

REPO_MIRROR="${WORK}/BloodGeo.git"
if [[ "$USE_WORKING_TREE" == "true" ]]; then
  echo "=== Creating temporary Git snapshot of working tree at tag ${TAG} ==="
  mkdir -p "$REPO_MIRROR"
  git -C "$REPO_MIRROR" init --quiet -b main
  # Copy workspace files (excluding .git and local caches)
  extra_dirs=()
  [[ -d "${REPO_DIR}/bindings" ]] && extra_dirs+=(bindings)
  tar -C "$REPO_DIR" --exclude='.git' --exclude='.blood' -cf - \
    workspace.blood package.lock pkg cli tests README.md CHANGELOG.md "${extra_dirs[@]}" | tar -C "$REPO_MIRROR" -xf -
  git -C "$REPO_MIRROR" add -A
  git -C "$REPO_MIRROR" -c user.name="BloodGeo Verify" -c user.email="verify@bloodgeo.local" \
    commit --quiet -m "snapshot for external consumer verification"
  git -C "$REPO_MIRROR" tag "$TAG"
else
  echo "=== Cloning committed HEAD into temporary Git repo at tag ${TAG} ==="
  git clone --quiet --no-hardlinks "$REPO_DIR" "$REPO_MIRROR"
  git -C "$REPO_MIRROR" tag -f "$TAG"
fi

REPO_URL="file://${REPO_MIRROR}"
export BLOOD_PKG_ALLOW_LOCAL=1

# ----------------------------------------------------------------------------
# Test 1: Pure package installation + transitive sibling resolution (geo_crs -> geo_core)
# ----------------------------------------------------------------------------
echo ""
echo "=== [1/3] Clean external project: pure package (geo_crs -> transitive geo_core) ==="
mkdir -p "${WORK}/ext_pure"
(
  cd "${WORK}/ext_pure"
  blood new . --name ext_pure >/dev/null
  blood pkg add "$REPO_URL" --tag "$TAG" --path pkg/geo_crs

  grep -q 'name: "geo_crs"' package.lock || { echo "ERROR: geo_crs missing from package.lock"; exit 1; }
  grep -q 'name: "geo_core"' package.lock || { echo "ERROR: transitive geo_core missing from package.lock"; exit 1; }

  cat > main.blood <<'EOF'
namespace ext_pure

pub fn main() -> u8 {
    let res = run()
    match res {
        .Ok(()) => 0
        .Err(_) => 1
    }
}

priv fn run() -> Result<(), geo_crs.CrsError> {
    let epsg = geo_crs.utm_epsg_for_lon_lat(106.8456, -6.2088) catch { e => return .Err(e) }
    assert epsg == 32748
    let pt = geo_crs.wgs84_to_utm(106.8456, -6.2088, 48, false) catch { e => return .Err(e) }
    assert pt.x > 704000.0 && pt.x < 704500.0
    assert pt.y > 9313000.0 && pt.y < 9313600.0
    .Ok(())
}
EOF
  rm -f main_tests.blood
  blood check
  blood lint
  blood build ext_pure.main -o ./ext_pure_bin
  ./ext_pure_bin
  echo "PASS [1/3]: pure external consumer compiled and executed cleanly"
)

# ----------------------------------------------------------------------------
# Test 2: High-level I/O package + transitive sibling + .Blood (csv) + Grant resolution
# ----------------------------------------------------------------------------
echo ""
echo "=== [2/3] Clean external project: geo_io transitive resolution (with Grant for geo_raster) ==="
mkdir -p "${WORK}/ext_io"
(
  cd "${WORK}/ext_io"
  blood new . --name ext_io >/dev/null

  # Pre-declare required transitive Grant for geo_raster (.Scheduler) as printed by blood pkg add
  cat > package.blood <<EOF
Package {
    name: "ext_io"
    version: "0.1.0"
    entry: "ext_io.main"
    caps: [.Fs, .Stdio, .Scheduler]
    grants: [
        Grant { via: ["geo_io", "geo_raster"], source: .Git { url: "${REPO_URL}", path: "pkg/geo_raster" }, caps: [.Scheduler] }
    ]
}
EOF

  blood pkg add "$REPO_URL" --tag "$TAG" --path pkg/geo_io --caps .Fs,.Scheduler

  for expected in geo_io geo_raster geo_core geo_numeric geo_geometry geo_vector csv; do
    grep -q "name: \"${expected}\"" package.lock || {
      echo "ERROR: expected transitive dependency '${expected}' missing from package.lock" >&2
      cat package.lock >&2
      exit 1
    }
  done

  cat > main.blood <<'EOF'
namespace ext_io

pub fn main() -> u8 {
    let drivers = geo_io.list_drivers()
    assert drivers.len() >= 7
    let found = geo_io.find_driver("GTiff")
    assert found.is_some()
    0
}
EOF
  rm -f main_tests.blood
  blood check
  blood lint
  blood build ext_io.main -o ./ext_io_bin
  ./ext_io_bin
  echo "PASS [2/3]: transitive geo_io consumer compiled and executed cleanly"
)

# ----------------------------------------------------------------------------
# Test 3: Full 9-package BloodGeo suite (all modules installed & exercised)
# ----------------------------------------------------------------------------
echo ""
echo "=== [3/3] Clean external project: all 9 BloodGeo modules installed & executed ==="
mkdir -p "${WORK}/ext_all"
(
  cd "${WORK}/ext_all"
  blood new . --name ext_all >/dev/null

  for p in geo_core geo_numeric geo_crs geo_geometry geo_vector geo_index; do
    blood pkg add "$REPO_URL" --tag "$TAG" --path "pkg/${p}"
  done
  blood pkg add "$REPO_URL" --tag "$TAG" --path pkg/geo_raster --caps .Scheduler
  blood pkg add "$REPO_URL" --tag "$TAG" --path pkg/geo_remote --caps .Scheduler
  blood pkg add "$REPO_URL" --tag "$TAG" --path pkg/geo_io --caps .Fs,.Scheduler

  blood pkg info geo_io >/dev/null
  blood pkg why geo_core >/dev/null

  for expected in geo_core geo_numeric geo_crs geo_raster geo_geometry geo_vector geo_index geo_remote geo_io csv; do
    grep -q "name: \"${expected}\"" package.lock || {
      echo "ERROR: expected package '${expected}' missing from package.lock" >&2
      exit 1
    }
  done

  cat > main.blood <<'EOF'
namespace ext_all

pub fn main() -> u8 {
    provide { std.sys.Host, std.tasks.PoolTasks } {
        let res = run()
        match res {
            .Ok(()) => 0
            .Err(_) => 1
        }
    }
}

priv fn run() -> Result<(), geo_core.GeoError> needs { std.sys.Stdio, std.tasks.Tasks } {
    // 1. geo_core
    let bb = geo_core.BBox.new(0.0, 0.0, 10.0, 10.0) catch { e => return .Err(e) }
    let gt = geo_core.AffineTransform.north_up(0.0, 10.0, 1.0, 1.0) catch { e => return .Err(e) }

    // 2. geo_numeric
    let nir_vals: Vec<f32> = [0.8f32, 0.6f32, 0.4f32, 0.2f32]
    let red_vals: Vec<f32> = [0.2f32, 0.2f32, 0.2f32, 0.2f32]
    let out = Vec.filled<f32>(4, 0.0f32)
    let nd = geo_core.NoData.None
    geo_numeric.normalized_diff_f32_into(
        nir_vals.view_of(),
        red_vals.view_of(),
        nd,
        nd,
        -9999.0f32,
        1e-12f32,
        mut out.items.slice_mut(0, 4),
    ) catch { e => return .Err(e) }
    assert (out[0] - 0.6f32).abs() < 1e-6f32

    // 3. geo_raster + geo_remote (including parallel PoolTasks stats)
    let nir_buf = geo_numeric.TypedBuffer.F32(move nir_vals)
    let red_buf = geo_numeric.TypedBuffer.F32(move red_vals)
    let nir_band = geo_raster.RasterBand.new(1, 2, 2, move nir_buf, nd) catch { e => return .Err(e) }
    let red_band = geo_raster.RasterBand.new(2, 2, 2, move red_buf, nd) catch { e => return .Err(e) }
    let ndvi_band = geo_remote.ndvi(nir_band, red_band) catch { e => return .Err(e) }
    let stats = geo_raster.band_stats_par(ndvi_band, geo_core.ExecConfig.default()) catch { e => return .Err(e) }
    assert stats.is_some()
    let raster = geo_raster.Raster.single_band(gt, geo_core.Crs.wgs84(), move ndvi_band) catch { e => return .Err(e) }
    assert raster.width == 2 && raster.height == 2

    // 4. geo_geometry + geo_vector + geo_io
    let poly = geo_io.from_wkt("POLYGON ((0 0, 10 0, 10 10, 0 10, 0 0))", geo_core.ParseLimits.default()) catch {
        _ => return .Err(geo_core.GeoError.InvalidArgument)
    }
    assert (geo_geometry.planar_area(poly) - 100.0).abs() < 1e-9
    let fc = geo_vector.FeatureCollection.new(geo_core.Crs.wgs84())
    let feat = geo_vector.Feature.new(.Some(move poly))
    feat.set_prop("name", .Str("consumer-check"))
    fc.push(move feat)
    assert fc.len() == 1

    // 5. geo_crs
    let tx = geo_crs.Transformer.from_epsg(4326, 32748) catch {
        _ => return .Err(geo_core.GeoError.InvalidArgument)
    }
    let utm = tx.transform_point(geo_core.Coord2D { x: 106.8456, y: -6.2088 }) catch {
        _ => return .Err(geo_core.GeoError.InvalidArgument)
    }
    assert utm.x > 704000.0 && utm.y > 9313000.0

    // 6. geo_index
    let entries: Vec<geo_index.IndexEntry> = [geo_index.IndexEntry { bounds: bb, id: 7 }]
    let tree = geo_index.StrTree.build(entries.view_of(), 8)
    let hits = Vec.new<u64>()
    tree.search_bbox(bb, mut hits)
    assert hits.len() == 1 && hits[0] == 7

    // 7. geo_io driver registry
    assert geo_io.list_drivers().len() >= 7

    std.sys.Stdio.write_out("bloodgeo external consumer OK (all 9 modules verified)\n") catch {
        _ => return .Err(geo_core.GeoError.InvalidArgument)
    }
    .Ok(())
}
EOF
  rm -f main_tests.blood
  blood check
  blood lint
  blood build ext_all.main -o ./ext_all_bin
  ./ext_all_bin
  echo "PASS [3/3]: full 9-package external consumer compiled and executed cleanly"
)

echo ""
echo "ALL EXTERNAL CONSUMER VERIFICATION CHECKS PASSED (tag=${TAG})"
