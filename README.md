<p align="center"><img src="docs/assets/icon.png" width="96" height="96" alt="Apply Pocket icon"></p>

<h1 align="center">Apply Pocket</h1>

<p align="center"><strong>A little help. Not an autopilot.</strong><br>
A free, open-source floating clipboard library for macOS: keep the details and answers you reuse within reach, copy them, and paste them yourself.</p>

<p align="center">
  <a href="docs/downloads/Apply-Pocket.dmg"><strong>Download for Mac (.dmg)</strong></a> ·
  <a href="GUIDE.md">User guide</a> ·
  <a href="SECURITY.md">Security model</a> ·
  <a href="LICENSE">MIT License</a>
</p>

---

## What it does

- **Floating library.** A small draggable button stays above your browser. Click it for your saved values (name, email, LinkedIn…), long answers and quick replies. Search, copy, paste.
- **You stay in control.** No automatic pasting, form filling, screen capture or submission. Copy here, review and paste yourself.
- **Shortcuts that fit your hands.** Global panel toggle (⌃⌥J), a hold-to-copy radial wheel, and optional per-field shortcuts (for example ⌃⌥L for LinkedIn).
- **Pinned quick-copy list.** Pin your most-used items to a compact dropdown under the floating button.
- **Optional company research.** Look up H-1B filings (H1Bdata) or reported salaries (6figr) for a company you review, in a sandboxed mini browser. Only runs when you click it.
- **Optional question topics.** While switched on, a highlighted application question gets a short on-device topic label (Apple Intelligence, macOS 26+), with the exact original wording one click away. It never picks an answer.
- **Private by design.** No account, subscription, analytics or cloud sync. The library saves locally, and an optional AES-256-GCM passphrase vault encrypts it at rest.

## Install

1. Download **[Apply-Pocket.dmg](docs/downloads/Apply-Pocket.dmg)** and double-click it.
2. Drag **Apply Pocket** onto the **Applications** folder in the window that opens, then eject the disk image.
3. Open Apply Pocket from Applications. The first time, macOS may say it *could not verify* the app. Click **Done**, then open **System Settings → Privacy & Security**, scroll down and click **Open Anyway**. You only do this once.

Requires **Apple Silicon** and **macOS 13 or later** (question topics need macOS 26+ with Apple Intelligence).

> **Why the warning?** Releases are ad-hoc signed, not notarized: notarization requires a paid Apple Developer membership. If you are comfortable with Terminal, `xattr -dr com.apple.quarantine "/Applications/Apply Pocket.app"` removes the download flag instead. Prefer not to trust a binary at all? Build from source below.

## Build from source

No Xcode project, package manager or third-party dependencies are needed. The free Command Line Tools are enough:

```sh
xcode-select --install                 # once, if you don't have the Command Line Tools
bash build.sh                          # compiles, signs ad-hoc and runs the full self-test suite
open "dist/Apply Pocket.app"
```

To produce the drag-to-Applications disk image and refresh the website download:

```sh
python3 -m pip install dmgbuild        # optional: Finder layout and background; falls back to plain hdiutil without it
bash Tools/release.sh                  # build.sh → Tools/make_dmg.sh → docs/downloads + checksum on the site
```

`build.sh` runs about 600 automated checks: model tests, native AppKit integration tests, vault and encryption tests, and wheel geometry. They use synthetic data, private pasteboards and scratch directories, and never touch your real library or clipboard.

## Project layout

| Path | What's there |
| --- | --- |
| `Sources/` | The app: SwiftUI views hosted in AppKit floating panels, storage, vault, shortcuts, research and question topics |
| `Tests/` | Swift model and native integration tests, run by `build.sh`; website checks |
| `Tools/` | DMG builder, release script, icon and artwork generators |
| `Assets/` | App icon, brand palette and DMG background |
| `docs/` | The static website served by GitHub Pages, including `downloads/Apply-Pocket.dmg` |

## Website (GitHub Pages)

The site is plain HTML/CSS/JS in `docs/`, with no build step. To publish it: **Settings → Pages → Build and deployment → Deploy from a branch → `main` / `/docs` → Save.** The "View source on GitHub" links work out your repository from the Pages address automatically. If you use a custom domain, set `<meta name="github-repo" content="owner/repo">` in `docs/index.html`.

## Privacy

The core app makes no network requests. Company research contacts H1Bdata.info or 6figr.com only after you review a company name and click **Find company**. Question topics run fully on-device, with no cloud fallback. See [docs/privacy.html](docs/privacy.html) and [SECURITY.md](SECURITY.md) for the details and limits, including what the clipboard and macOS itself can still see.

## Contributing

Issues and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE) © 2026 Viraj Shetty
