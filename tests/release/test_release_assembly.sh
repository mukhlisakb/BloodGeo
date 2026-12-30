#!/usr/bin/env bash
# Automated regression test suite for BloodGeo release artifact assembly
# (`scripts/assemble_release.sh`). Exercises single-platform, multi-platform,
# SemVer prerelease, flat-extraction regression (the v0.1.12 failure mode),
# missing/empty/corrupt/duplicate/unexpected artifact cases.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
ASSEMBLE="${REPO_ROOT}/scripts/assemble_release.sh"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/bloodgeo-release-test.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

sha256_write() {
  local dir="$1"
  local file="$2"
  (
    cd "$dir"
    if command -v sha256sum >/dev/null 2>&1; then
      sha256sum "$file" > "${file}.sha256"
    else
      shasum -a 256 "$file" > "${file}.sha256"
    fi
  )
}

make_valid_platform() {
  local base_dir="$1"
  local tag="$2"
  local host="$3"
  local pdir="${base_dir}/${host}"
  mkdir -p "$pdir"
  local bin_tmp="${WORK}/bin_${host}_${RANDOM}"
  mkdir -p "$bin_tmp"
  printf '#!/bin/sh\necho "bloodgeo %s (%s)"\n' "$tag" "$host" > "${bin_tmp}/bloodgeo"
  chmod +x "${bin_tmp}/bloodgeo"
  COPYFILE_DISABLE=1 tar -czf "${pdir}/bloodgeo-${tag}-${host}.tar.gz" -C "$bin_tmp" bloodgeo
  sha256_write "$pdir" "bloodgeo-${tag}-${host}.tar.gz"
  printf 'geo_numeric.bench_add_f32_64k 8580 ns/iter (%s)\n' "$host" > "${pdir}/bloodgeo-${tag}-bench-${host}.txt"
}

assert_pass() {
  local name="$1"
  shift
  if ! "$@" >"${WORK}/out.log" 2>&1; then
    echo "FAIL [${name}]: expected success, got failure:" >&2
    cat "${WORK}/out.log" >&2
    exit 1
  fi
  echo "PASS: ${name}"
}

assert_fail() {
  local name="$1"
  local expected_msg="$2"
  shift 2
  if "$@" >"${WORK}/out.log" 2>&1; then
    echo "FAIL [${name}]: expected failure, but succeeded unexpectedly!" >&2
    cat "${WORK}/out.log" >&2
    exit 1
  fi
  if ! grep -q "$expected_msg" "${WORK}/out.log"; then
    echo "FAIL [${name}]: failed, but output did not contain '${expected_msg}':" >&2
    cat "${WORK}/out.log" >&2
    exit 1
  fi
  echo "PASS: ${name}"
}

# 1. Single-platform (linux-x86_64) happy path — proves 1-platform assembly works identically
T1_IN="${WORK}/t1_in"; T1_OUT="${WORK}/t1_out"
make_valid_platform "$T1_IN" "v0.1.99" "linux-x86_64"
assert_pass "1. single-platform linux-x86_64 assembly" \
  bash "$ASSEMBLE" --tag "v0.1.99" --platforms "linux-x86_64" \
    --incoming-dir "$T1_IN" --output-dir "$T1_OUT" \
    --repo "mukhlisakb/BloodGeo" --blood-version "0.0.27" --repo-root "$REPO_ROOT"
[[ -s "${T1_OUT}/release-assets/bloodgeo-v0.1.99-linux-x86_64.tar.gz" ]]
[[ -s "${T1_OUT}/release-assets/bloodgeo-v0.1.99-src.tar.gz" ]]
[[ -s "${T1_OUT}/release-assets/SHA256SUMS.txt" ]]
[[ -s "${T1_OUT}/release-notes.md" ]]
head -n 1 "${T1_OUT}/release-notes.md" | grep -q '^## BloodGeo v0.1.99$'

# 2. Multi-platform (linux-x86_64 + macos-arm64) happy path — verifies zero cross-platform overwrite
T2_IN="${WORK}/t2_in"; T2_OUT="${WORK}/t2_out"
make_valid_platform "$T2_IN" "v0.2.0" "linux-x86_64"
make_valid_platform "$T2_IN" "v0.2.0" "macos-arm64"
assert_pass "2. multi-platform linux-x86_64 + macos-arm64 assembly" \
  bash "$ASSEMBLE" --tag "v0.2.0" --platforms "linux-x86_64,macos-arm64" \
    --incoming-dir "$T2_IN" --output-dir "$T2_OUT" \
    --repo "mukhlisakb/BloodGeo" --blood-version "0.0.27" --repo-root "$REPO_ROOT"
[[ -s "${T2_OUT}/release-assets/bloodgeo-v0.2.0-linux-x86_64.tar.gz" ]]
[[ -s "${T2_OUT}/release-assets/bloodgeo-v0.2.0-macos-arm64.tar.gz" ]]
# Ensure Linux and macOS archives have distinct digests (not overwritten)
L_HASH="$(grep 'bloodgeo-v0.2.0-linux-x86_64.tar.gz' "${T2_OUT}/release-assets/SHA256SUMS.txt" | awk '{print $1}')"
M_HASH="$(grep 'bloodgeo-v0.2.0-macos-arm64.tar.gz' "${T2_OUT}/release-assets/SHA256SUMS.txt" | awk '{print $1}')"
[[ "$L_HASH" != "$M_HASH" ]]

# 3. SemVer prerelease tag (no hardcoded version)
T3_IN="${WORK}/t3_in"; T3_OUT="${WORK}/t3_out"
make_valid_platform "$T3_IN" "v1.0.0-rc.2" "linux-x86_64"
assert_pass "3. SemVer prerelease tag v1.0.0-rc.2" \
  bash "$ASSEMBLE" --tag "v1.0.0-rc.2" --platforms "linux-x86_64" \
    --incoming-dir "$T3_IN" --output-dir "$T3_OUT" \
    --repo "mukhlisakb/BloodGeo" --blood-version "0.0.27" --repo-root "$REPO_ROOT"

# 4. Flat-extraction regression (the exact v0.1.12 download-artifact single-artifact bug!)
T4_IN="${WORK}/t4_in"; T4_OUT="${WORK}/t4_out"
mkdir -p "$T4_IN"
cp "${T1_IN}/linux-x86_64/"* "$T4_IN/"
assert_fail "4. rejects flat-extracted artifacts at incoming root (v0.1.12 regression)" \
  "unexpected top-level file" \
  bash "$ASSEMBLE" --tag "v0.1.99" --platforms "linux-x86_64" \
    --incoming-dir "$T4_IN" --output-dir "$T4_OUT" \
    --repo "mukhlisakb/BloodGeo" --blood-version "0.0.27" --repo-root "$REPO_ROOT"

# 5. Missing expected platform prevents partial release & produces no SHA256SUMS.txt
T5_IN="${WORK}/t5_in"; T5_OUT="${WORK}/t5_out"
make_valid_platform "$T5_IN" "v0.2.0" "linux-x86_64"
assert_fail "5. rejects missing expected platform (prevents partial release)" \
  "missing required platform artifact directory" \
  bash "$ASSEMBLE" --tag "v0.2.0" --platforms "linux-x86_64,macos-arm64" \
    --incoming-dir "$T5_IN" --output-dir "$T5_OUT" \
    --repo "mukhlisakb/BloodGeo" --blood-version "0.0.27" --repo-root "$REPO_ROOT"
[[ ! -f "${T5_OUT}/release-assets/SHA256SUMS.txt" ]]

# 6. Empty (0-byte) benchmark file rejected
T6_IN="${WORK}/t6_in"; T6_OUT="${WORK}/t6_out"
make_valid_platform "$T6_IN" "v0.2.0" "linux-x86_64"
: > "${T6_IN}/linux-x86_64/bloodgeo-v0.2.0-bench-linux-x86_64.txt"
assert_fail "6. rejects empty benchmark artifact" \
  "benchmark report is empty" \
  bash "$ASSEMBLE" --tag "v0.2.0" --platforms "linux-x86_64" \
    --incoming-dir "$T6_IN" --output-dir "$T6_OUT" \
    --repo "mukhlisakb/BloodGeo" --blood-version "0.0.27" --repo-root "$REPO_ROOT"

# 7. Tampered archive (SHA-256 mismatch) rejected
T7_IN="${WORK}/t7_in"; T7_OUT="${WORK}/t7_out"
make_valid_platform "$T7_IN" "v0.2.0" "linux-x86_64"
printf 'corrupted' >> "${T7_IN}/linux-x86_64/bloodgeo-v0.2.0-linux-x86_64.tar.gz"
assert_fail "7. rejects tampered archive failing SHA-256 check" \
  "SHA-256 integrity check failed" \
  bash "$ASSEMBLE" --tag "v0.2.0" --platforms "linux-x86_64" \
    --incoming-dir "$T7_IN" --output-dir "$T7_OUT" \
    --repo "mukhlisakb/BloodGeo" --blood-version "0.0.27" --repo-root "$REPO_ROOT"

# 8. Corrupt gzip stream (even with updated sha256) rejected
T8_IN="${WORK}/t8_in"; T8_OUT="${WORK}/t8_out"
make_valid_platform "$T8_IN" "v0.2.0" "linux-x86_64"
printf 'not-a-gzip-archive' > "${T8_IN}/linux-x86_64/bloodgeo-v0.2.0-linux-x86_64.tar.gz"
sha256_write "${T8_IN}/linux-x86_64" "bloodgeo-v0.2.0-linux-x86_64.tar.gz"
assert_fail "8. rejects corrupt gzip stream" \
  "corrupt gzip stream" \
  bash "$ASSEMBLE" --tag "v0.2.0" --platforms "linux-x86_64" \
    --incoming-dir "$T8_IN" --output-dir "$T8_OUT" \
    --repo "mukhlisakb/BloodGeo" --blood-version "0.0.27" --repo-root "$REPO_ROOT"

# 9. Duplicate / stray / misnamed file inside platform directory rejected
T9_IN="${WORK}/t9_in"; T9_OUT="${WORK}/t9_out"
make_valid_platform "$T9_IN" "v0.2.0" "linux-x86_64"
touch "${T9_IN}/linux-x86_64/bloodgeo-v0.2.0-linux-x86_64-copy.tar.gz"
assert_fail "9. rejects stray/duplicate file inside platform dir" \
  "platform artifact contract mismatch" \
  bash "$ASSEMBLE" --tag "v0.2.0" --platforms "linux-x86_64" \
    --incoming-dir "$T9_IN" --output-dir "$T9_OUT" \
    --repo "mukhlisakb/BloodGeo" --blood-version "0.0.27" --repo-root "$REPO_ROOT"

# 10. Unexpected extra platform directory rejected
T10_IN="${WORK}/t10_in"; T10_OUT="${WORK}/t10_out"
make_valid_platform "$T10_IN" "v0.2.0" "linux-x86_64"
make_valid_platform "$T10_IN" "v0.2.0" "windows-x86_64"
assert_fail "10. rejects unexpected extra platform directory" \
  "unexpected platform directory" \
  bash "$ASSEMBLE" --tag "v0.2.0" --platforms "linux-x86_64" \
    --incoming-dir "$T10_IN" --output-dir "$T10_OUT" \
    --repo "mukhlisakb/BloodGeo" --blood-version "0.0.27" --repo-root "$REPO_ROOT"

echo ""
echo "ALL 10 RELEASE ASSEMBLY REGRESSION TESTS PASSED!"
