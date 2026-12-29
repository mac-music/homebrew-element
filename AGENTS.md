# AGENTS.md

Guidance for AI agents and contributors working in this repository.

## Overview

`homebrew-element` is the `mac-music/element` Homebrew tap with casks for [Kushview Element](https://github.com/kushview/element) — a modular audio plugin host (VST/VST3/AU/LV2/CLAP) for macOS.

Kushview does not publish macOS binaries for every release, so this repository builds them from source once during the version's MR, stores the archive in GitHub Packages, and promotes it to a GitHub Release when the version tag is pushed. The casks in this tap install those release assets.

## Repository layout

- `Casks/kushview-element.rb` — main cask, always points at the latest published version.
- `Casks/kushview-element@<version>.rb` — versioned cask for installing an arbitrary released version (e.g. `kushview-element@1.2.0`).
- `scripts/build-macos.sh` — builds Element from an upstream tag and packages the macOS archive (used locally and by CI).
- `.github/workflows/build.yml` — reusable workflow that runs the build script, uploads the archive as a workflow artifact, and publishes it to GitHub Packages (`ghcr.io/mac-music/homebrew-element:<version>`).
- `.github/workflows/ci.yml` — pull-request workflow; builds the distribution for the version in `Casks/kushview-element.rb` (skips the build when no cask exists yet; `workflow_dispatch` accepts a `version` input).
- `.github/workflows/release.yml` — tag workflow; downloads the archive built during the MR from GitHub Packages, verifies its checksum against the cask, and publishes it as a GitHub Release asset (no rebuild).
- `README.md` — user-facing documentation.

## Process

1. **Fetch upstream sources.** Check out `https://github.com/kushview/element` at the target tag, including submodules (e.g. `git clone --depth 1 --branch <tag> --recursive`).
2. **Build once and publish.** During the version's MR, a GitHub Actions workflow builds the universal macOS distribution (arm64 + x86_64) for that tag once and publishes it to GitHub Packages as `ghcr.io/mac-music/homebrew-element:<version>`. Pushing the version tag then promotes that exact archive to a GitHub Release in this repository as `element-<version>-macos-universal.zip`; the release tag matches the upstream tag (e.g. `1.2.0`).
3. **Update the latest cask.** `Casks/kushview-element.rb` points at the newest published release: `version` is the upstream version, `url` is the release asset, and `sha256` is its checksum.
4. **Maintain versioned casks.** Every built version gets a `Casks/kushview-element@<version>.rb` that points at the corresponding release asset, so users can install any specific version.

## Version rollout

Versions are processed one at a time in ascending order. The oldest supported tag is currently `1.2.0`; newer upstream tags are added as they are released. Each new version is published through its own merge request, and each version is built, published and cask-ed on its own so it can be verified independently.

Builds are reproducible: the same version built on the same GitHub runner image yields an identical archive and SHA-256. The cask checksum can therefore be taken from the MR build before the tag is pushed; the tag workflow verifies it and fails on a mismatch.

For each version:

1. Open the version MR; the MR CI builds the macOS distribution once and publishes it to GitHub Packages.
2. Take the SHA-256 from the MR build and add `Casks/kushview-element@<version>.rb` with it.
3. Update `Casks/kushview-element.rb` to the new version.
4. Verify the casks (e.g. `brew audit --cask` / `brew style`, and a local install from the tap where possible).
5. Merge the MR, then push the version tag; the tag workflow verifies the checksum and publishes the prebuilt archive to Releases without rebuilding.

## Publishing guard and recovery

`build.yml` skips publishing to GitHub Packages when a GitHub Release for the version already exists (checked via `gh api repos/<owner>/<repo>/releases/tags/<version>`). This prevents PR/workflow runs for an already released version from overwriting `ghcr.io/mac-music/homebrew-element:<version>`. Before a release exists, every build freely overwrites the package, so a broken MR build is fixed by rebuilding.

If a published version needs to be rebuilt or repaired after its Release exists:

1. Produce an archive whose SHA-256 matches the cask (e.g. from the CI artifact of a rebuild, or by running `scripts/build-macos.sh` on the same runner image).
2. Republish the package manually with a PAT that has package write access:

   ```sh
   oras login ghcr.io -u <github-user> --password-stdin
   cd <dir-with-archive>
   oras push --artifact-type application/vnd.element.distribution \
     ghcr.io/mac-music/homebrew-element:<version> \
     element-<version>-macos-universal.zip:application/zip
   ```

3. Update the Release asset, then re-run the Release workflow for the tag (or re-push the tag):

   ```sh
   gh release upload <version> element-<version>-macos-universal.zip --clobber
   ```

4. If the checksum changes, update both casks in a separate MR; the Release workflow refuses assets whose SHA-256 does not match the cask.

Deleting the GitHub Release (the tag may remain) also makes the guard allow package publishing again.

A future refinement is a `force_publish` input on `workflow_dispatch` (plus a `version` input on the Release workflow); until then use the manual steps above.

## Git workflow

- **Agents make edits in the working tree only.** Do not commit, push, or open/merge MRs unless the user explicitly asks for it ("only on command").
- **Every change goes through a merge request (MR / pull request)** against `main`. Never commit or push directly to `main`.
- Keep one logical change per MR — for example, each new version is rolled out in its own MR, and workflow changes go in a separate MR.
- **Commit messages follow Conventional Commits and must be a single line**: subject only, no body, no details, no footers.
  - `feat: add macos release build workflow`
  - `feat(cask): add kushview-element@1.2.0`
  - `fix(cask): correct sha256 for kushview-element@1.2.0`
- MR titles follow the same Conventional Commits format.
