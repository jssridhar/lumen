# Homebrew Tap Setup

Once `jssridhar/lumen` is public and a release (e.g. `v1.1.1`) is published by `.github/workflows/release.yml`:

1. Create a public GitHub repository named `jssridhar/homebrew-tap`.
2. Copy `packaging/homebrew/Casks/lumen.rb` to `Casks/lumen.rb` in that repository.
3. Update `version` and replace `sha256 :no_check` with the exact hash from `Lumen-v<version>-arm64.dmg.sha256`.
4. Commit and push to `jssridhar/homebrew-tap`.

Users can then install and update with:

```bash
brew install --cask jssridhar/tap/lumen
```

Because Lumen is ad-hoc signed (no Apple Developer ID), the cask includes a `postflight` step that removes `com.apple.quarantine` from `/Applications/Lumen.app`.
