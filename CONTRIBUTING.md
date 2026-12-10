# Contributing to Apply Pocket

Thanks for helping. Apply Pocket is a small native macOS utility, and its principles are part of the product:

- **Human in the loop.** Never paste, fill or submit anything automatically. Copy is always an explicit action.
- **Offline core.** The library must work without an account, network or paid API. Network features stay optional and explicit.
- **Private by default.** Don't read the screen, the whole page or the clipboard in the background. Never log or upload library text.
- **Blank values.** Never prefill personal or eligibility answers.
- **Native feel.** Follow macOS conventions: system text styles, standard controls, keyboard access.

## Development

```sh
bash build.sh      # compile + full self-test suite (synthetic data, scratch paths, private pasteboards)
open "dist/Apply Pocket.app"
node Tests/website_github_links.test.js && python3 Tests/test_site.py   # website checks
```

Requirements: Apple Silicon Mac, macOS 13+, Command Line Tools (`xcode-select --install`). No Xcode project or third-party Swift packages.

## Pull requests

1. Add or update a test that fails before your change and passes after it. Integration tests live in `Tests/` and run from `build.sh`.
2. Keep tests away from real user data: use `PocketStore(fileURL:preferences:)` with a scratch directory, a unique `UserDefaults` suite and `NSPasteboard.withUniqueName()`.
3. Run `bash build.sh` and make sure it ends with `Built and verified`.
4. Describe user-visible changes and update `GUIDE.md` and `docs/` when behavior changes.

## Reporting security issues

Please don't open a public issue for vulnerabilities. Use GitHub's **Security → Report a vulnerability** (private advisory) on this repository. See [SECURITY.md](SECURITY.md) for the threat model.
