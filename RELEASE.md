# Releasing BloodGeo

This document is the authoritative runbook for verifying, tagging, and publishing BloodGeo releases and packages.

---

## 1. Package Distribution Model

Blood (`0.0.27`, verified via `blood guide packages`) has **no central package registry**. Third-party Blood libraries are distributed natively through **Git repositories and Semantic Version Git tags**, consumed via the official Blood package manager:

```sh
blood pkg add github:mukhlisakb/BloodGeo@v0.1.0 --path pkg/<module>
```

**Why GitHub Packages is not used:**
GitHub Packages supports Container Registry (Docker/OCI), npm, Apache Maven, Gradle, NuGet, and RubyGems. It does **not** support native Blood packages. BloodGeo intentionally does not publish unrelated container images or invented registry metadata to populate the GitHub Packages sidebar. Instead:

- **Primary Blood library distribution:** Tagged Git releases (`vX.Y.Z` / `vX.Y.Z-prerelease`) consumed via `blood pkg add`.
- **Binary, archive & verification distribution:** Immutable **GitHub Releases** containing prebuilt `bloodgeo` CLI binaries (`linux-x86_64`, `macos-arm64`), a full workspace source archive, individual per-module source archives for every `pkg/*` module, benchmark reports, and a single verified `SHA256SUMS.txt`.

---

## 2. Pipeline Architecture & Security Model

BloodGeo uses a **single authoritative release pipeline** with zero `GITHUB_TOKEN` event chaining and no Personal Access Token (PAT) required:

| Workflow | Purpose | Permissions | Triggers |
|---|---|---|---|
| [`.github/workflows/release.yml`](.github/workflows/release.yml) | Authoritative release entry point | Top-level `{}`; `contents: read` on gate/pipeline; **`contents: write` only on final `publish` job** | `push` on `v*.*.*` tags; `workflow_dispatch` (`dry-run` default, explicit `publish`) |
| [`.github/workflows/_release-pipeline.yml`](.github/workflows/_release-pipeline.yml) | Reusable read-only verification, build, packaging & checksum workflow | `contents: read` only (cannot tag or publish) | `workflow_call` only |
| [`.github/workflows/release-dry-run.yml`](.github/workflows/release-dry-run.yml) | Dedicated read-only pre-release dry run | `contents: read` only | `workflow_dispatch` |
| [`.github/workflows/ci.yml`](.github/workflows/ci.yml) | Continuous integration on PRs & `main` | `contents: read` only | `pull_request`, `merge_group`, `push` (`main`), `workflow_dispatch` |

### Built-In Safety Guards

- **No chained `release: published` workflows:** All binaries, per-module tarballs, source archives, benchmark reports, release notes, and checksums are assembled in one pipeline and uploaded in a single atomic `gh release create` call using the built-in `GITHUB_TOKEN`.
- **No accidental manual releases:** `workflow_dispatch` on `release.yml` defaults to `mode: dry-run`. Switching to `mode: publish` requires BOTH an already-pushed remote SemVer Git tag AND the exact confirmation string `RELEASE <tag>`.
- **No duplicate releases or silent overwrites:** Both the `validate` job (pre-flight) and the `publish` job (pre-upload) abort if a GitHub Release already exists for `<tag>`. `--clobber` is never used, and `--verify-tag` enforces that the tag exists on the remote before creating the release.
- **Verification gates block publication:** The `publish` job runs ONLY if ALL of the following succeed:
  1. Strict SemVer 2.0.0 tag validation & prerelease detection
  2. `workspace.blood` Blood toolchain pin match (`0.0.27`)
  3. All 10 publishable manifests (`pkg/*/package.blood`, `cli/package.blood`) and `cli/main.blood` `VERSION` match the release version
  4. Capability isolation & zero-FFI checks
  5. Linux `x86_64` and macOS `arm64`: `blood check`, `blood lint`, `blood test`, VM fuzzing (`--fuzz 100`), PoC workspace regression, CLI smoke tests, and `blood bench --samples 5`
  6. Differential validation against NumPy, Shapely/GEOS, and PROJ (`tests/differential/verify_phase*.py`)
  7. External consumer validation (`scripts/verify_external_consumer.sh`): installs BloodGeo packages via `blood pkg add` in clean external projects, verifies transitive dependency resolution (`package.lock`), compiles, and executes
  8. Deterministic packaging and `sha256sum -c SHA256SUMS.txt` verification

---

## 3. Versioning Rules

- Tags must follow Semantic Versioning 2.0.0 with a leading `v`:
  - Stable release: `vMAJOR.MINOR.PATCH` (e.g., `v0.1.0`)
  - Prerelease: `vMAJOR.MINOR.PATCH-<prerelease>` (e.g., `v0.1.0-rc.1`, `v0.2.0-beta.1`)
- All 9 `pkg/*/package.blood` files, `cli/package.blood`, and `pub const VERSION` in `cli/main.blood` must share the exact same version:
  - For stable tags (`v0.1.0`), manifests must declare `"0.1.0"`.
  - For prerelease tags (`v0.1.0-rc.1`), manifests may declare either `"0.1.0"` or `"0.1.0-rc.1"` (all manifests must agree), and the GitHub Release is automatically marked `--prerelease`.
- `workspace.blood` `toolchain: "0.0.27"` must match `env.BLOOD_VERSION` in `.github/workflows/_release-pipeline.yml` and `.github/workflows/ci.yml`.

---

## 4. Expected Release Assets

For a tag `vX.Y.Z`, the GitHub Release publishes:

- **Prebuilt CLI binaries:**
  - `bloodgeo-vX.Y.Z-linux-x86_64.tar.gz`
  - `bloodgeo-vX.Y.Z-macos-arm64.tar.gz`
- **Full repository source archive:**
  - `bloodgeo-vX.Y.Z-src.tar.gz`
- **Per-module Blood package archives (all 9 `pkg/*` modules):**
  - `bloodgeo-geo_core-vX.Y.Z.tar.gz`
  - `bloodgeo-geo_crs-vX.Y.Z.tar.gz`
  - `bloodgeo-geo_geometry-vX.Y.Z.tar.gz`
  - `bloodgeo-geo_index-vX.Y.Z.tar.gz`
  - `bloodgeo-geo_io-vX.Y.Z.tar.gz`
  - `bloodgeo-geo_numeric-vX.Y.Z.tar.gz`
  - `bloodgeo-geo_raster-vX.Y.Z.tar.gz`
  - `bloodgeo-geo_remote-vX.Y.Z.tar.gz`
  - `bloodgeo-geo_vector-vX.Y.Z.tar.gz`
- **Benchmark reports:**
  - `bloodgeo-vX.Y.Z-bench-linux-x86_64.txt`
  - `bloodgeo-vX.Y.Z-bench-macos-arm64.txt`
- **Authoritative checksums:**
  - `SHA256SUMS.txt` (covers every file above)

---

## 5. Step-by-Step Release Checklist

### Step 1: Local Pre-Flight Verification

Ensure `main` is clean, up to date, and passes every local gate:

```sh
git checkout main
git pull --ff-only origin main
git status --short  # must be clean

# 1. Validate tag, manifests, CLI VERSION, toolchain pin & capabilities
bash scripts/validate_release_manifests.sh \
  --tag v0.1.0 \
  --blood-version 0.0.27 \
  --strict-tag-version

# 2. Run full Blood verification gate
blood check
blood lint
blood test
blood test 'geo_io.fuzz: GeoTIFF & LZW decoders never trap on arbitrary bytes' --fuzz 100
blood test 'geo_io.fuzz: WKB, WKT, and GeoJSON parsers never trap on arbitrary bytes' --fuzz 100
blood bench --samples 5

# 3. Validate external consumer installation & dependency resolution
bash scripts/verify_external_consumer.sh --tag v0.1.0
```

### Step 2: Run a CI Dry Run (No Tag, No Release)

Before cutting any production tag, run the full cross-platform pipeline in read-only dry-run mode:

```sh
gh workflow run release-dry-run.yml --ref main -f tag=v0.1.0-dryrun
```

Wait for the workflow to complete (`gh run watch`) and inspect the uploaded `dry-run-bundle-*` artifact to confirm all binaries, module archives, `SHA256SUMS.txt`, and `release-notes.md` look correct.

### Step 3: Cut and Push the Annotated SemVer Tag

Once CI and dry run are green and the release commit is reviewed:

```sh
# Create an annotated SemVer tag on the verified commit
git tag -a v0.1.0 -m "BloodGeo v0.1.0"

# Push the tag to trigger `.github/workflows/release.yml` automatically
git push origin v0.1.0
```

Monitor the release run:

```sh
gh run list --workflow=release.yml --limit 3
gh run watch
```

### Step 4: Cutting a Prerelease (Optional)

Prerelease tags automatically pass `--prerelease` to `gh release create`:

```sh
git tag -a v0.1.0-rc.1 -m "BloodGeo v0.1.0-rc.1"
git push origin v0.1.0-rc.1
```

### Step 5: Safe Manual Publish Fallback (Only if Tag Push Run Failed)

If a tag was already pushed to `origin` but the automatic workflow run failed due to a transient runner error (and no GitHub Release was created yet), you can trigger a manual publish without re-pushing the tag:

```sh
gh workflow run release.yml \
  --ref v0.1.0 \
  -f mode=publish \
  -f tag=v0.1.0 \
  -f confirm="RELEASE v0.1.0"
```

---

## 6. Post-Release Verification

After the release workflow finishes, verify the live GitHub Release and test installing packages directly from GitHub:

```sh
# 1. Inspect published release & asset inventory
gh release view v0.1.0 --json tagName,isPrerelease,assets \
  --jq '{tag: .tagName, prerelease: .isPrerelease, count: (.assets | length), assets: [.assets[].name]}'

# 2. Download assets and verify SHA256SUMS.txt
tmp="$(mktemp -d)"
gh release download v0.1.0 --dir "$tmp"
(cd "$tmp" && shasum -a 256 -c SHA256SUMS.txt)
rm -rf "$tmp"

# 3. Verify live Git-based installation from a clean external Blood project
tmp_app="$(mktemp -d)"
(
  cd "$tmp_app"
  blood new . --name verify_live
  blood pkg add github:mukhlisakb/BloodGeo@v0.1.0 --path pkg/geo_core
  blood pkg add github:mukhlisakb/BloodGeo@v0.1.0 --path pkg/geo_crs
  blood pkg add github:mukhlisakb/BloodGeo@v0.1.0 --path pkg/geo_raster --caps .Scheduler
  blood pkg add github:mukhlisakb/BloodGeo@v0.1.0 --path pkg/geo_io --caps .Fs,.Scheduler
  blood check
)
rm -rf "$tmp_app"
```

---

## 7. Immutability & Rollback Policy

Published SemVer tags and GitHub Releases are **immutable**. Because `blood pkg` locks external consumers to exact Git commit SHAs and BLAKE3 content hashes in `package.lock`, moving or deleting a published tag breaks downstream builds. If a defect is discovered after publication, fix it on `main` and cut the next patch version (e.g., `v0.1.1`).
