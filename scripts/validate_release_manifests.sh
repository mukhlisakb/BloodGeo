#!/usr/bin/env bash
# Validates BloodGeo release tag format, workspace toolchain pin, package.blood
# manifest versions, CLI VERSION constant, and package capability isolation.
set -euo pipefail

TAG=""
BLOOD_VERSION=""
STRICT_TAG_VERSION="false"
GITHUB_OUTPUT_FILE=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --tag)
      TAG="$2"
      shift 2
      ;;
    --blood-version)
      BLOOD_VERSION="$2"
      shift 2
      ;;
    --strict-tag-version)
      STRICT_TAG_VERSION="true"
      shift
      ;;
    --github-output)
      GITHUB_OUTPUT_FILE="$2"
      shift 2
      ;;
    -h|--help)
      echo "Usage: $0 --tag <vX.Y.Z[-pre]> --blood-version <X.Y.Z> [--strict-tag-version] [--github-output <file>]"
      exit 0
      ;;
    *)
      echo "ERROR: unknown argument: $1" >&2
      exit 2
      ;;
  esac
done

if [[ -z "$TAG" || -z "$BLOOD_VERSION" ]]; then
  echo "ERROR: --tag and --blood-version are required" >&2
  exit 2
fi

# 1. Strict Semantic Versioning 2.0.0 tag check (with leading 'v', optional prerelease, no '+' build metadata)
SEMVER_RE='^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-(0|[1-9][0-9]*|[0-9]*[A-Za-z-][0-9A-Za-z-]*)(\.(0|[1-9][0-9]*|[0-9]*[A-Za-z-][0-9A-Za-z-]*))*)?$'
if [[ ! "$TAG" =~ $SEMVER_RE ]]; then
  echo "ERROR: tag '${TAG}' is not a valid Semantic Version tag (expected vMAJOR.MINOR.PATCH or vMAJOR.MINOR.PATCH-prerelease)" >&2
  exit 1
fi

VERSION="${TAG#v}"
BASE_VERSION="${VERSION%%-*}"
IS_PRERELEASE="false"
if [[ "$VERSION" == *-* ]]; then
  IS_PRERELEASE="true"
fi
echo "OK: SemVer tag '${TAG}' (version=${VERSION}, base=${BASE_VERSION}, prerelease=${IS_PRERELEASE})"

# 2. Verify workspace.blood toolchain pin matches BLOOD_VERSION
WS_TOOLCHAIN="$(sed -n 's/^[[:space:]]*toolchain:[[:space:]]*"\([^"]*\)".*/\1/p' workspace.blood | head -n 1)"
if [[ "$WS_TOOLCHAIN" != "$BLOOD_VERSION" ]]; then
  echo "ERROR: workspace.blood pins toolchain '${WS_TOOLCHAIN}', expected '${BLOOD_VERSION}'" >&2
  exit 1
fi
echo "OK: workspace.blood pins Blood toolchain ${WS_TOOLCHAIN}"

# 3. Validate all pkg/*/package.blood and cli/package.blood manifest versions
MANIFEST_SEMVER_RE='^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-(0|[1-9][0-9]*|[0-9]*[A-Za-z-][0-9A-Za-z-]*)(\.(0|[1-9][0-9]*|[0-9]*[A-Za-z-][0-9A-Za-z-]*))*)?$'
EXPECTED_MANIFEST_VERSION=""
MANIFEST_COUNT=0

for manifest in pkg/*/package.blood cli/package.blood; do
  if [[ ! -f "$manifest" ]]; then
    echo "ERROR: expected manifest '${manifest}' not found" >&2
    exit 1
  fi
  pkg_ver="$(sed -n 's/^[[:space:]]*version:[[:space:]]*"\([^"]*\)".*/\1/p' "$manifest" | head -n 1)"
  if [[ ! "$pkg_ver" =~ $MANIFEST_SEMVER_RE ]]; then
    echo "ERROR: ${manifest} has invalid or missing SemVer version '${pkg_ver}'" >&2
    exit 1
  fi
  if [[ -z "$EXPECTED_MANIFEST_VERSION" ]]; then
    EXPECTED_MANIFEST_VERSION="$pkg_ver"
  elif [[ "$pkg_ver" != "$EXPECTED_MANIFEST_VERSION" ]]; then
    echo "ERROR: manifest version drift: ${manifest} declares '${pkg_ver}', expected '${EXPECTED_MANIFEST_VERSION}'" >&2
    exit 1
  fi
  MANIFEST_COUNT=$((MANIFEST_COUNT + 1))
done

if [[ "$MANIFEST_COUNT" -lt 10 ]]; then
  echo "ERROR: expected at least 10 publishable manifests (9 pkg/* + cli), found ${MANIFEST_COUNT}" >&2
  exit 1
fi

# Verify cli/main.blood VERSION constant matches cli/package.blood
CLI_CONST_VER="$(sed -n 's/^pub const VERSION:[[:space:]]*str[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' cli/main.blood | head -n 1)"
if [[ "$CLI_CONST_VER" != "$EXPECTED_MANIFEST_VERSION" ]]; then
  echo "ERROR: cli/main.blood VERSION ('${CLI_CONST_VER}') does not match manifest version ('${EXPECTED_MANIFEST_VERSION}')" >&2
  exit 1
fi
echo "OK: all ${MANIFEST_COUNT} manifests and cli/main.blood agree on version ${EXPECTED_MANIFEST_VERSION}"

# Strict tag-to-manifest match (required for real releases; skipped only for dry-runs)
if [[ "$STRICT_TAG_VERSION" == "true" ]]; then
  if [[ "$IS_PRERELEASE" == "true" ]]; then
    if [[ "$EXPECTED_MANIFEST_VERSION" != "$VERSION" && "$EXPECTED_MANIFEST_VERSION" != "$BASE_VERSION" ]]; then
      echo "ERROR: manifests declare version '${EXPECTED_MANIFEST_VERSION}', expected '${VERSION}' or '${BASE_VERSION}' for prerelease tag '${TAG}'" >&2
      exit 1
    fi
  else
    if [[ "$EXPECTED_MANIFEST_VERSION" != "$VERSION" ]]; then
      echo "ERROR: manifests declare version '${EXPECTED_MANIFEST_VERSION}', expected '${VERSION}' for release tag '${TAG}'" >&2
      exit 1
    fi
  fi
  echo "OK: manifest versions strictly match tag '${TAG}'"
else
  echo "INFO: dry-run mode (${TAG}) — manifest internal consistency verified; tag-to-manifest lock skipped"
fi

# 4. Enforce package capability isolation & zero FFI on native packages
for pkg in geo_core geo_numeric geo_geometry geo_vector geo_crs geo_index; do
  manifest="pkg/${pkg}/package.blood"
  grep -q '^[[:space:]]*caps:[[:space:]]*\[\][[:space:]]*$' "$manifest" || {
    echo "ERROR: pure package ${manifest} MUST declare 'caps: []'" >&2
    exit 1
  }
  if grep -q 'ffi:' "$manifest"; then
    echo "ERROR: pure package ${manifest} MUST NOT declare ffi:" >&2
    exit 1
  fi
done

for pkg in geo_raster geo_remote geo_terrain geo_hydrology geo_analysis; do
  manifest="pkg/${pkg}/package.blood"
  if ! grep -Eq '^[[:space:]]*caps:[[:space:]]*(\[\]|\[\.Scheduler\])[[:space:]]*$' "$manifest"; then
    echo "ERROR: parallel compute package ${manifest} may only declare 'caps: []' or 'caps: [.Scheduler]'" >&2
    exit 1
  fi
  if grep -q 'ffi:' "$manifest"; then
    echo "ERROR: parallel compute package ${manifest} MUST NOT declare ffi:" >&2
    exit 1
  fi
done

if grep -q 'ffi:' pkg/geo_io/package.blood; then
  echo "ERROR: native driver package pkg/geo_io/package.blood MUST NOT declare ffi:" >&2
  exit 1
fi
echo "OK: capability isolation & zero-FFI checks passed for all pkg/* modules"

if [[ -n "$GITHUB_OUTPUT_FILE" ]]; then
  {
    echo "tag=${TAG}"
    echo "version=${VERSION}"
    echo "base_version=${BASE_VERSION}"
    echo "is_prerelease=${IS_PRERELEASE}"
    echo "manifest_version=${EXPECTED_MANIFEST_VERSION}"
  } >> "$GITHUB_OUTPUT_FILE"
fi
