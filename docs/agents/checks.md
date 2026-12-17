# Checks

Every command here must pass before an agent hands a PR to the owner. Run them from the repo root.

## Checks

```bash
swift test --package-path ios/Packages/BloomKit
```

This is `make test-kit`: the BloomKit domain model and prediction engine, which build on Linux. Swift is installed in the cloud environment.

The iOS app itself (`make test`) needs Xcode and the iOS Simulator, so it can't be built here. CI is the only proof that it builds and its tests pass.

## On GitHub

For a PR that touches `ios/`, `.github/workflows/ios.yml` runs two jobs. Both must have completed successfully on the PR's current head:

- `BloomKit tests (Linux)`: a few minutes.
- `App build & tests (iOS Simulator)`: a macOS runner; wait up to about 30 minutes.

A PR that doesn't touch `ios/` has no checks. Visual changes can't be checked by an agent: say what to look at under "Check manually".
