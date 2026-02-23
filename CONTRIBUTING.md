# Contributing to scrnr

Thanks for your interest in contributing. Here's how to get started.

## Reporting bugs

Open a [GitHub Issue](https://github.com/err2x/scrnr/issues) with:

- macOS version and chip (Apple Silicon or Intel)
- What you expected vs. what happened
- Steps to reproduce

## Suggesting features

Open a [GitHub Issue](https://github.com/err2x/scrnr/issues) and describe the use case. Explaining *why* you need something is more useful than prescribing *how* it should work.

## Pull requests

1. **Open an issue first** to discuss the change. This avoids wasted effort on something that might not fit the project direction.
2. Fork the repo and create a branch from `main`.
3. Make your changes. Keep commits focused and messages clear.
4. Test on your machine — there's no CI yet, so verify the build and basic functionality manually.
5. Open a PR against `main`.

### Building and running

```bash
# Build debug
xcodebuild -project scrnr.xcodeproj -scheme scrnr -configuration Debug build

# Run
open ~/Library/Developer/Xcode/DerivedData/scrnr-*/Build/Products/Debug/scrnr.app

# Kill and relaunch after changes
pkill -x scrnr; open ~/Library/Developer/Xcode/DerivedData/scrnr-*/Build/Products/Debug/scrnr.app
```

Requires Xcode 15+ and macOS 13 (Ventura) or later. No external dependencies.

### Guidelines

- Keep it simple. scrnr is intentionally small and focused.
- No external dependencies unless absolutely necessary.
- Private API usage should degrade gracefully — if an API disappears, the feature hides itself rather than crashing.

## Code of conduct

Be respectful. That's it.
