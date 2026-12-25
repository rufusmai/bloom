# Checks

Every command here must pass before an agent hands a PR to the owner. Run them from the repo root.

## Checks

```bash
swift test --package-path ios/Packages/BloomKit
```

This is `make test-kit`: the BloomKit domain model and prediction engine, which build on Linux.

The iOS app itself (`make test` in `ios/`) needs a Mac with Xcode and the iOS Simulator. Where that is missing, CI is the only proof that it builds and its tests pass.

## On GitHub

For a PR that touches `ios/`, `.github/workflows/ios.yml` runs two jobs. Both must have completed successfully on the PR's current head:

- `BloomKit tests (Linux)`: a few minutes.
- `App build & tests (iOS Simulator)`: a macOS runner; wait up to about 30 minutes.

A PR that doesn't touch `ios/` has no checks. If you can't run the app, say in the PR which screens to look at.
