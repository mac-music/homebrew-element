# homebrew-element

Homebrew tap with a cask for [Kushview Element](https://kushview.net/element/) — modular audio plugin host (VST/VST3/AU/LV2/CLAP) for macOS.

## Installation

Tap this repository and install the cask:

```sh
brew tap mac-music/element
brew install --cask kushview-element
```

Or in one command:

```sh
brew install --cask mac-music/element/kushview-element
```

### Why `kushview-element` and not `element`?

Homebrew's main cask repository already has an `element` cask for the Matrix collaboration client, and both apps install a bundle named `Element.app`. Using the `kushview-element` token avoids ambiguity when installing and lets both casks coexist in the tap list.

### Installing a specific version

Versioned casks are kept for already published releases, so any built version can be installed explicitly:

```sh
brew install --cask mac-music/element/kushview-element@1.2.0
```

## Upgrading

```sh
brew upgrade --cask kushview-element
```

## Uninstalling

```sh
brew uninstall --cask kushview-element
brew untap mac-music/element   # optional: removes the tap as well
```

## How the cask is maintained

Kushview does not publish macOS binaries for every release, so this repository builds them from the upstream sources at the release tag via GitHub Actions and publishes the resulting universal (arm64 + x86_64) archive as a GitHub Release asset (`element-<version>-macos-universal.zip`). The archive is built once during the version's MR and stored in GitHub Packages; pushing the version tag promotes that exact archive to Releases without rebuilding. Builds are reproducible, so the archive checksum is stable across rebuilds on the same runner image. The cask (`Casks/kushview-element.rb`) downloads that release asset, verifies its SHA-256 checksum, and installs `Element.app` into `/Applications`.

When a new Element version is released, it is built and published to Releases, and the cask's `version`, `url` and `sha256` are updated to point at the new archive. Versioned casks (`kushview-element@<version>`) are kept for every built release so any specific version can be installed.
