#!/usr/bin/env bash
# Deterministic, strictly validated BloodGeo release artifact assembly script.
#
# Shared identically by both production (`release.yml`) and dry-run
# (`release-dry-run.yml`) pipelines via `_release-pipeline.yml`.
#
# Explicit Artifact Directory Contract:
#   <incoming-dir>/
#     <host>/                                    (one subdir per expected platform)
#       bloodgeo-<tag>-<host>.tar.gz             (non-empty gzip tar containing 'bloodgeo')
#       bloodgeo-<tag>-<host>.tar.gz.sha256      (upload-time SHA-256 digest of archive)
#       bloodgeo-<tag>-bench-<host>.txt          (non-empty benchmark report)
#
# Output Bundle Layout:
#   <output-dir>/
#     release-assets/
#       bloodgeo-<tag>-<host>.tar.gz             (for every expected host)
#       bloodgeo-<tag>-bench-<host>.txt          (for every expected host)
#       bloodgeo-<tag>-src.tar.gz                (clean git archive of HEAD)
#       bloodgeo-<module>-<tag>.tar.gz           (for every pkg/* module)
#       SHA256SUMS.txt                           (generated & verified last)
#     release-notes.md
set -euo pipefail

TAG=""
INCOMING_DIR="incoming"
OUTPUT_DIR="release-bundle"
PLATFORMS_CSV=""
REPO=""
BLOOD_VERSION=""
GIT_REF="HEAD"
REPO_ROOT="$(pwd)"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --tag) TAG="$2"; shift 2 ;;
    --incoming-dir) INCOMING_DIR="$2"; shift 2 ;;
    --output-dir) OUTPUT_DIR="$2"; shift 2 ;;
    --platforms) PLATFORMS_CSV="$2"; shift 2 ;;
    --repo) REPO="$2"; shift 2 ;;
    --blood-version) BLOOD_VERSION="$2"; shift 2 ;;
    --git-ref) GIT_REF="$2"; shift 2 ;;
    --repo-root) REPO_ROOT="$2"; shift 2 ;;
    -h|--help)
      echo "Usage: $0 --tag <vX.Y.Z> --platforms <host1[,host2]> --repo <owner/repo> --blood-version <X.Y.Z> [--incoming-dir DIR] [--output-dir DIR] [--git-ref REF] [--repo-root DIR]"
      exit 0
      ;;
    *)
      echo "ERROR: unknown argument: $1" >&2
      exit 2
      ;;
  esac
done

if [[ -z "$TAG" || -z "$PLATFORMS_CSV" || -z "$REPO" || -z "$BLOOD_VERSION" ]]; then
  echo "ERROR: --tag, --platforms, --repo, and --blood-version are required" >&2
  exit 2
fi

SEMVER_RE='^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-(0|[1-9][0-9]*|[0-9]*[A-Za-z-][0-9A-Za-z-]*)(\.(0|[1-9][0-9]*|[0-9]*[A-Za-z-][0-9A-Za-z-]*))*)?$'
if [[ ! "$TAG" =~ $SEMVER_RE ]]; then
  echo "ERROR: invalid SemVer tag '${TAG}'" >&2
  exit 1
fi

sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1"
  else
    shasum -a 256 "$1"
  fi
}

sha256_check() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum -c "$1"
  else
    shasum -a 256 -c "$1"
  fi
}

verify_tar_gz() {
  local archive="$1"
  local required_member="${2:-}"

  if [[ ! -f "$archive" || ! -s "$archive" ]]; then
    echo "ERROR: archive missing or empty: ${archive}" >&2
    exit 1
  fi
  if ! gzip -t "$archive" 2>/dev/null; then
    echo "ERROR: corrupt gzip stream: ${archive}" >&2
    exit 1
  fi

  local listing
  if ! listing="$(tar -tzf "$archive" 2>/dev/null)"; then
    echo "ERROR: unreadable tar archive: ${archive}" >&2
    exit 1
  fi
  if [[ -z "$listing" ]]; then
    echo "ERROR: tar archive contains zero entries: ${archive}" >&2
    exit 1
  fi

  # Guard against path traversal, absolute paths, and macOS AppleDouble metadata files
  if printf '%s\n' "$listing" | grep -Eq '(^/|^\.\./|/\.\./|/\.\.$|(^\./|^|/)(\._))'; then
    echo "ERROR: unsafe or AppleDouble entry detected in ${archive}:" >&2
    printf '%s\n' "$listing" >&2
    exit 1
  fi

  if [[ -n "$required_member" ]]; then
    if ! printf '%s\n' "$listing" | grep -Eq "^(\./)?${required_member}$"; then
      echo "ERROR: expected member '${required_member}' not found in ${archive}:" >&2
      printf '%s\n' "$listing" >&2
      exit 1
    fi
  fi
}

# Parse & deduplicate expected platforms
IFS=',' read -r -a RAW_PLATFORMS <<< "${PLATFORMS_CSV// /,}"
PLATFORMS=()
for p in "${RAW_PLATFORMS[@]}"; do
  [[ -z "$p" ]] && continue
  for existing in "${PLATFORMS[@]:-}"; do
    if [[ "$existing" == "$p" ]]; then
      echo "ERROR: duplicate platform '${p}' in --platforms '${PLATFORMS_CSV}'" >&2
      exit 1
    fi
  done
  PLATFORMS+=("$p")
done

if [[ "${#PLATFORMS[@]}" -eq 0 ]]; then
  echo "ERROR: --platforms resolved to empty list" >&2
  exit 1
fi

echo "=== Release Assembly Configuration ==="
echo "  Tag:          ${TAG}"
echo "  Platforms:    ${PLATFORMS[*]}"
echo "  Incoming dir: ${INCOMING_DIR}"
echo "  Output dir:   ${OUTPUT_DIR}"
echo "  Git ref:      ${GIT_REF}"

if [[ ! -d "$INCOMING_DIR" ]]; then
  echo "ERROR: incoming artifact directory does not exist: ${INCOMING_DIR}" >&2
  exit 1
fi

echo "=== Diagnostic Inventory of ${INCOMING_DIR} ==="
(
  cd "$INCOMING_DIR"
  find . -maxdepth 3 -ls | LC_ALL=C sort
)

# 1. Strictly validate top-level structure of INCOMING_DIR:
#    - No stray files at root (detects flat extraction mismatch!)
#    - Only directories matching expected PLATFORMS are allowed
while IFS= read -r entry; do
  base="$(basename "$entry")"
  if [[ ! -d "$entry" ]]; then
    echo "ERROR: unexpected top-level file '${entry}' in ${INCOMING_DIR}." >&2
    echo "       Artifact contract requires per-platform subdirectories '${INCOMING_DIR}/<host>/'." >&2
    exit 1
  fi
  matched="false"
  for host in "${PLATFORMS[@]}"; do
    if [[ "$base" == "$host" ]]; then
      matched="true"
      break
    fi
  done
  if [[ "$matched" != "true" ]]; then
    echo "ERROR: unexpected platform directory '${entry}' (expected only: ${PLATFORMS[*]})" >&2
    exit 1
  fi
done < <(find "$INCOMING_DIR" -mindepth 1 -maxdepth 1 | LC_ALL=C sort)

# Prepare clean staging directory (only written atomically when all checks succeed)
rm -rf "$OUTPUT_DIR"
OUT_ASSETS="${OUTPUT_DIR}/release-assets"
mkdir -p "$OUT_ASSETS"

# 2. Validate & copy every expected platform's artifacts
for host in "${PLATFORMS[@]}"; do
  pdir="${INCOMING_DIR}/${host}"
  if [[ ! -d "$pdir" ]]; then
    echo "ERROR: missing required platform artifact directory: ${pdir}" >&2
    exit 1
  fi

  expected_tar="bloodgeo-${TAG}-${host}.tar.gz"
  expected_sha="bloodgeo-${TAG}-${host}.tar.gz.sha256"
  expected_bench="bloodgeo-${TAG}-bench-${host}.txt"

  # Ensure exact file set inside pdir (detects duplicates, misnamed tags/hosts, or stray files)
  actual_files=()
  while IFS= read -r f; do
    if [[ -d "$f" ]]; then
      echo "ERROR: unexpected nested directory '${f}' inside platform dir '${pdir}'" >&2
      exit 1
    fi
    actual_files+=("$(basename "$f")")
  done < <(find "$pdir" -mindepth 1 -maxdepth 1 | LC_ALL=C sort)

  expected_sorted="$(printf '%s\n' "$expected_tar" "$expected_sha" "$expected_bench" | LC_ALL=C sort)"
  actual_sorted="$(printf '%s\n' "${actual_files[@]:-}" | LC_ALL=C sort)"
  if [[ "$actual_sorted" != "$expected_sorted" ]]; then
    echo "ERROR: platform artifact contract mismatch in '${pdir}'!" >&2
    echo "  Expected exact files:" >&2
    printf '    %s\n' $expected_sorted >&2
    echo "  Actual files found:" >&2
    printf '    %s\n' ${actual_sorted:-<empty>} >&2
    exit 1
  fi

  # Verify non-empty benchmark report
  if [[ ! -s "${pdir}/${expected_bench}" ]]; then
    echo "ERROR: benchmark report is empty: ${pdir}/${expected_bench}" >&2
    exit 1
  fi

  # Verify upload-time SHA-256 digest of the binary archive
  (
    cd "$pdir"
    sha256_check "$expected_sha" >/dev/null
  ) || {
    echo "ERROR: SHA-256 integrity check failed for ${pdir}/${expected_tar}" >&2
    exit 1
  }

  # Verify gzip/tar archive structure and expected binary entry
  verify_tar_gz "${pdir}/${expected_tar}" "bloodgeo"

  # Refuse to overwrite existing destination file (collision guard)
  if [[ -e "${OUT_ASSETS}/${expected_tar}" || -e "${OUT_ASSETS}/${expected_bench}" ]]; then
    echo "ERROR: destination asset collision detected for platform '${host}'" >&2
    exit 1
  fi

  cp "${pdir}/${expected_tar}" "${OUT_ASSETS}/${expected_tar}"
  cp "${pdir}/${expected_bench}" "${OUT_ASSETS}/${expected_bench}"
  echo "OK: validated and staged platform '${host}' (${expected_tar}, ${expected_bench})"
done

# 3. Build & verify clean full-repository source archive via git archive
SRC_ARCHIVE="${OUT_ASSETS}/bloodgeo-${TAG}-src.tar.gz"
git -C "$REPO_ROOT" archive --format=tar.gz --prefix="bloodgeo-${TAG}/" \
  -o "$SRC_ARCHIVE" "$GIT_REF"
verify_tar_gz "$SRC_ARCHIVE" "bloodgeo-${TAG}/workspace.blood"
echo "OK: built and verified source archive bloodgeo-${TAG}-src.tar.gz"

# 4. Build & verify clean per-module Blood package archives for every pkg/* module
MODULES=()
for dir in "${REPO_ROOT}"/pkg/*/; do
  [[ -f "${dir}/package.blood" ]] || continue
  name="$(basename "$dir")"
  mod_archive="${OUT_ASSETS}/bloodgeo-${name}-${TAG}.tar.gz"
  if [[ -e "$mod_archive" ]]; then
    echo "ERROR: duplicate module archive path: ${mod_archive}" >&2
    exit 1
  fi
  git -C "$REPO_ROOT" archive --format=tar.gz --prefix="${name}/" \
    -o "$mod_archive" "${GIT_REF}:pkg/${name}"
  verify_tar_gz "$mod_archive" "${name}/package.blood"
  MODULES+=("$name")
done

if [[ "${#MODULES[@]}" -lt 9 ]]; then
  echo "ERROR: expected at least 9 BloodGeo modules under pkg/, packaged ${#MODULES[@]}" >&2
  exit 1
fi
echo "OK: built and verified ${#MODULES[@]} per-module archives: ${MODULES[*]}"

# 5. Generate authoritative SHA256SUMS.txt ONLY after all assets are validated, then self-verify
expected_asset_count=$(( ${#PLATFORMS[@]} * 2 + 1 + ${#MODULES[@]} ))
(
  cd "$OUT_ASSETS"
  : > SHA256SUMS.txt
  actual_count=0
  while IFS= read -r fname; do
    sha256_file "$fname" >> SHA256SUMS.txt
    actual_count=$((actual_count + 1))
  done < <(LC_ALL=C ls -1 | grep -v '^SHA256SUMS\.txt$')

  if [[ "$actual_count" -ne "$expected_asset_count" ]]; then
    echo "ERROR: asset count mismatch: expected ${expected_asset_count}, found ${actual_count}" >&2
    exit 1
  fi
  sha256_check SHA256SUMS.txt
)

echo "=== Verified Release Assets & SHA256SUMS.txt (${expected_asset_count} files) ==="
cat "${OUT_ASSETS}/SHA256SUMS.txt"

# 6. Generate clean, unindented Markdown release notes
NOTES_FILE="${OUTPUT_DIR}/release-notes.md"
{
cat <<EOF
## BloodGeo ${TAG}

- **Pinned Blood toolchain:** \`${BLOOD_VERSION}\`
- **Distribution model:** Native Git-based Blood packages (Blood has no central package registry; GitHub Packages does not support Blood packages).

### Install BloodGeo Packages via \`blood pkg\`

\`\`\`sh
# Pure geospatial compute packages (caps: [])
blood pkg add github:${REPO}@${TAG} --path pkg/geo_core
blood pkg add github:${REPO}@${TAG} --path pkg/geo_numeric
blood pkg add github:${REPO}@${TAG} --path pkg/geo_geometry
blood pkg add github:${REPO}@${TAG} --path pkg/geo_vector
blood pkg add github:${REPO}@${TAG} --path pkg/geo_crs
blood pkg add github:${REPO}@${TAG} --path pkg/geo_index

# Parallel compute packages (compute-only .Scheduler cap, zero host I/O)
blood pkg add github:${REPO}@${TAG} --path pkg/geo_raster --caps .Scheduler
blood pkg add github:${REPO}@${TAG} --path pkg/geo_remote --caps .Scheduler
blood pkg add github:${REPO}@${TAG} --path pkg/geo_terrain --caps .Scheduler
blood pkg add github:${REPO}@${TAG} --path pkg/geo_hydrology --caps .Scheduler
blood pkg add github:${REPO}@${TAG} --path pkg/geo_analysis --caps .Scheduler

# Native file format drivers (requires .Fs and transitive .Scheduler for geo_raster)
blood pkg add github:${REPO}@${TAG} --path pkg/geo_io --caps .Fs,.Scheduler
\`\`\`

> **Note:** If you add only \`geo_remote\`, \`geo_terrain\`, \`geo_hydrology\`, \`geo_analysis\`, or \`geo_io\` without adding \`geo_raster\` directly, declare the transitive \`Grant\` for \`geo_raster\` (\`caps: [.Scheduler]\`) in your \`package.blood\` (or \`workspace.blood\`) as printed by \`blood pkg add --dry-run\`.

### Prebuilt \`bloodgeo\` CLI Binaries
EOF
for host in "${PLATFORMS[@]}"; do
  echo "- \`bloodgeo-${TAG}-${host}.tar.gz\`"
done
cat <<EOF

### Source & Per-Module Archives
- \`bloodgeo-${TAG}-src.tar.gz\` (complete workspace source archive)
EOF
for mod in "${MODULES[@]}"; do
  echo "- \`bloodgeo-${mod}-${TAG}.tar.gz\`"
done
cat <<EOF

### Benchmarks & Verification Checksums
EOF
for host in "${PLATFORMS[@]}"; do
  echo "- \`bloodgeo-${TAG}-bench-${host}.txt\`"
done
cat <<EOF
- \`SHA256SUMS.txt\` — verify downloaded assets with:
  \`\`\`sh
  sha256sum -c SHA256SUMS.txt --ignore-missing
  \`\`\`
EOF
} > "$NOTES_FILE"

echo "OK: assembled complete release bundle at ${OUTPUT_DIR}"
