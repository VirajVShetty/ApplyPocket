# Tests

`bash build.sh` (from the repository root) compiles every test target with the Command Line Tools and runs:

- Model tests: core document, quick replies, backups, vault cryptography, wheel geometry, quick-copy and field-shortcut models, company research parsing, question-topic validation.
- `dist/Apply Pocket.app/Contents/MacOS/ApplyPocket --self-test`: native AppKit/SwiftUI integration tests for windows, editing and paste routing, save coalescing, the wheel, quick-copy, shortcuts, the Dock, research, question topics, modal security and the encrypted store.

All tests use synthetic fixtures, unique `UserDefaults` suites, `NSPasteboard.withUniqueName()` and scratch directories (`APPLYPOCKET_TEST_ROOT`, default under `~/Library/Caches`). They never read your real library, clipboard or Keychain.

Website checks:

```sh
python3 Tests/test_site.py
node Tests/website_github_links.test.js
```

The live on-device question-topic test is opt-in because it needs Apple Intelligence (`QUESTION_SUMMARY_LIVE_MAIN`; see `Tests/QuestionSummaryEngineTests.swift`).
