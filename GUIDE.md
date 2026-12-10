# Apply Pocket user guide

A native macOS clipboard library for job applications and other text you prefer to reuse, review, and paste yourself. The core library works offline, with no account, subscription, paid API, browser extension, backend service, or cloud sync. Optional company research looks up names directly with public providers after you click **Find company**. An optional on-device question-summary overlay reads only the question you explicitly select or copy.

This guide documents version 1.5.2, build 10. Recent changes: typing is saved once you pause (structural edits, lock, export, import, sleep and quit still save immediately), Apple-style panels and grouped settings, and wheel hover tracking restored on macOS 27. No features were removed.

## Install

Download `Apply-Pocket.dmg` from the website or `docs/downloads/`, open it and drag **Apply Pocket** onto the **Applications** folder shortcut, then eject the disk image. You can also drag it to `~/Applications` to install for your account only. Quit before moving or replacing a copy. Moving the app does not remove its separate local library. Avoid running duplicate installations.

Requires Apple Silicon and macOS 13+. Releases are ad-hoc signed with hardened runtime, **not notarized by Apple**, so the first launch may show "Apple could not verify…". Click Done, then go to **System Settings → Privacy & Security → Open Anyway**. Only install software you trust, or build it yourself with `bash build.sh`. The Dock icon is off by default: use the floating button or the two-squares menu-bar icon, which also has recovery, settings and Quit. Enable **Settings → Show in Dock** if you prefer a Dock icon with a native right-click Quit action.

## Everyday workflow

- Click the floating button to open/collapse; drag it to move. The panel stays above normal browser windows and does not dismiss on an outside click. Click **−** to collapse. Drag the panel header or resize its edges. Button position and panel size are remembered.
- **Control–Option–J** toggles globally; Escape collapses while the panel has focus. Settings offers alternatives for conflicts.
- Search the current Values, Answers, or Quick replies section. Personal values start blank. Generic quick replies include N/A, Not applicable, None, Not available, Available upon request, Please see my resume, To be discussed, Flexible, and No additional information.
- Copy here, review and paste yourself elsewhere. No automatic pasting, form filling, screen capture/OCR, answer generation or submission. Paragraph breaks remain exact. Optional research and question summaries can read selected text through Accessibility only when you explicitly request it; see below.

### Edit lock, paste and reorder

The library starts **Editing locked** and returns to read-only when collapsed. Search, expand and copy still work. Click **Unlock editing** to edit, paste, add, duplicate, delete or reorder. This safeguard prevents accidental edits; **it is not authentication**.

Standard **⌘V/C/X/A/Z** and **⇧⌘Z** route to the active editor through native Edit commands. The clipboard button beside a common value explicitly pastes into it; expanded cards offer **Paste question** and **Paste answer**. Buttons replace that entire field; keyboard Paste respects the cursor/selection. Clipboard text is read only in response to an explicit Paste, research clipboard-import or Summarize clipboard action, never polled in the background.

Saved cards have a question/title, multiline answer and optional category/tags. Click headings to expand. Question/Answer/Both copy the chosen parts; Both adds a blank line between question and answer. Unlock editing, then choose **Answers → Reorder** to reveal visible Up/Down controls. Done exits reorder mode. The `…` menu also provides duplicate, moves and deletion. Filtered moves affect the full library order.

## Floating quick-copy buttons

Open the gear → **Floating quick-copy buttons**, then turn on **Show buttons below the floating button**. This option starts off so an update does not change your existing setup.

Search and check the values, saved answers, or generic quick replies you want nearby. For example, select LinkedIn to show a small **LinkedIn** button below the floating button. Clicking its title copies the current saved URL; it never pastes or submits anything. Saved answers copy the answer text, including paragraph breaks. Use the Up/Down arrows to arrange the buttons or × to unpin one. Editing the underlying text still requires **Unlock editing** in the library.

Click the small **arrow-only dropdown** below the floating button to expand or collapse a compact list of your enabled (pinned) items. The collapsed control is 28 × 26 points, without a Quick copy label or card-style header. The app remembers the collapsed state, pins and order. The list follows the floating button when dragged. It scrolls when long and fits within the visible screen; if there is no room below, it appears above. Empty values stay disabled. A brief **Copied** message appears in the clicked row without dismissing the list. Turning the option off keeps your choices for later. With no selections, **Choose buttons…** opens settings.

Vault locking or authentication hides the list and prevents stale clicks from copying. Only the on/off and collapsed preferences and item IDs are saved in UserDefaults, not labels or values; these UI preferences stay on this Mac and are separate from library backups. The radial shortcut below remains available independently.

### Right-click to hide or quit

Right-click the floating button for **Collapse links / Expand links**, **Hide floating button**, and **Quit Apply Pocket**. Hide closes the floating button, quick-copy list and library panel while leaving the menu-bar icon and shortcuts available. Bring it back with the menu-bar icon → **Recover floating button**. Quit exits the app completely.

Hide requests a vault lock if encryption is enabled. If saving or locking fails, the library stays visible with its error instead of silently hiding it unlocked. Collapsing only the links is a layout preference, not a security lock.

## Hold-to-copy text wheel

While the app is running, hold **Control–Option–W (⌃⌥W)**. A circle opens near your pointer, above normal windows. Keep the combination held, click **Values**, **Answers** or **Quick replies**, then click an entry to copy it. Releasing the combination dismisses the wheel. No text is pasted automatically.

Larger libraries show six entries per page; use the centre arrows while holding the shortcut. Blank values are disabled. Answers copy the answer only, with paragraph breaks intact. The centre Sections control returns to the three-way circle.

Change the combination in **Settings → Hold-to-copy text wheel → Change…**. The recorder accepts a modifier combination plus a key; Escape cancels. App hotkeys are temporarily suspended while recording and restored afterward. Conflicts are reported without replacing the previously saved shortcut. The separate panel-toggle shortcut remains Control–Option–J unless changed.

The edit lock does not prevent wheel copying. A locked vault shows only an unlock prompt, never its saved titles or text. Locking or beginning authentication dismisses an already-open wheel.

## Per-field copy shortcuts

Open **Settings → Field shortcuts → Add shortcut…**, search for a value, saved answer or quick reply, then use its suggestion or click **Record…** and press your combination. For example, **Control–Option–L** is a suggestion for LinkedIn, not an active default. No field shortcuts are assigned until you choose them.

Escape cancels recording. Conflicts keep your previous assignment; the app does not silently replace it. A field shortcut copies the current saved text even when the quick-copy dropdown is collapsed or hidden. You still paste it yourself. A locked vault blocks copying. Remove a binding with its × control. These shortcuts are separate from the panel toggle and hold-to-copy wheel.

## Optional company research

Open **Company research…** from the floating button's right-click menu or menu-bar icon, or click the building icon in the library header. The window fits near the floating button within the screen. Type a company, click **Read clipboard**, or choose **Read selected text**. Selected-text import requires Accessibility permission and reads only on that action. It does not capture the screen, use OCR, synthesize ⌘C, or monitor the clipboard. Importing text only stages an editable company preview; it does not send a request.

Choose **H-1B filings** or **Salary (6figr)**, review the company, then click **Find company**. The selected provider's own lookup returns company names for you to choose; the app does not automatically open the first guess. Selecting a name opens that provider's company page in the in-app mini browser, not your default browser. There are no search-engine queries, result pages or search-engine fallbacks.

- **H-1B filings:** H1Bdata.info LCA records, with an **Official DOL data** link for verification. Use the legal employer name; a brand name may have no matches. Role/location filters apply only to H-1B filings; the source also offers its own filters. Filed LCA base wages are not visa approvals, current vacancies or promises of sponsorship. Check the employer entity, occupation, year and wage unit.
- **Salary (6figr):** the public salary website 6figr.com. Its company page has its own filters. Reported total compensation can include stock and bonus; it is not the same as an LCA base wage or posted base pay. Check dates, location, currency and source definitions.

The source headers distinguish LCA base wages from reported total compensation. No public source covers every position. Blank filters do not make results complete; old filings do not establish current hiring or sponsorship. Providers may log queries, require login/payment, be paywalled or block requests. The app does not bypass restrictions or require an API key. Official DOL data opens without sending the company or filters.

Research needs internet access. The reviewed company goes directly to the selected provider's lookup; choosing a match loads its page, with optional H-1B filters. The app does not automatically send your private library. You are responsible for text in those fields. In-app navigation and page resources are restricted to supported source hosts over HTTPS; unsupported destinations are blocked rather than opened automatically. This hostname policy is not DNS pinning or a content guarantee.

Lookup responses are capped at 2 MB with 15-second request and 20-second resource timeouts. Changing input or source, or closing research, cancels stale lookups and clears obsolete matches. The company, filters and results are RAM-only, not local history. The mini browser uses a nonpersistent web-data store. Closing research clears all fields, matches and browsing; it cannot erase provider logs or OS/network traces. Core library use remains local and offline.

## Optional question summary overlay

Use the header's text-bubble icon, **Settings → Question summary overlay**, the floating button's **Turn question summary on/off** right-click action, or the menu-bar control. It starts **off each launch**. While enabled, it automatically labels new highlighted questions after a short pause. It reads only the focused selection through Accessibility, not the rest of the page, and never polls the clipboard. **Enable selected-text access…** requests macOS permission only when clicked. **Summarize selection** can refresh manually; **Summarize clipboard** explicitly reads copied question text. Turning it off stops selection polling and clears the overlay.

Summaries use Apple's on-device Foundation Models on **macOS 26+**, with Apple Intelligence enabled and its model available. Availability is checked; there is no cloud fallback, network request, account or API key for summaries. The core library still supports macOS 13+.

The overlay provides only a short topic label, with the exact original expandable for comparison. It is not a full paraphrase. Important phrases such as “not,” “ever” and “future” are shown separately from the original. A topic label is **not guaranteed faithful** and cannot retain every condition: check the original before answering. It does not recommend answers, select Yes/No, paste, fill or submit anything.

Closing or turning off the overlay, hiding the app, sleep or quitting cancels generation, rejects stale callbacks and clears the question and result from app state. No question history is saved. Releasing RAM references is not guaranteed secure zeroization. Summary actions neither overwrite nor clear the shared clipboard; existing vault-copy tracking remains separate.

## Optional encrypted vault

**Updating does not automatically encrypt your existing library.** Open the gear → Privacy & Security → **Enable encrypted vault…**. Enter and confirm a unique passphrase of at least **12 characters**, preferably a long random phrase rather than a numeric PIN. Acknowledge that there is no master reset/recovery password.

Setup writes and verifies the encrypted library before removing its old `entries.json` and local `before-import-*.json` files. External exports, Time Machine/APFS snapshots and storage remnants may retain plaintext. Deletion is not guaranteed secure erasure.

Encryption uses CryptoKit AES-256-GCM with random nonces, a random salt and PBKDF2-HMAC-SHA256 at 600,000 iterations. All labels, questions, tags and answers are encrypted. Encrypted-library backups and local import recovery files stay encrypted as `.pocket`. Plain JSON imports into an unlocked encrypted library are re-encrypted. An encrypted backup asks for its original passphrase. Locked-screen restore accepts encrypted backups only.

After setup, optionally enable **Use Touch ID / Mac password**. Apple's local, device-only, non-syncing, when-unlocked Keychain stores the key behind a user-presence ACL. The app collects no fingerprint or Mac login password. Signing, hardware or OS configuration can make this path unavailable; the vault passphrase remains the recovery/backup path. Keep it safe.

Vault locking removes the library from the UI and releases the working key reference. It occurs on collapse, after five minutes without activity in this app, and on sleep/session-change notifications. If saving fails, the app remains unlocked to avoid silently discarding edits: export an encrypted backup before retrying. Encrypted-mode Copy-button text clears after 60 seconds or on lock, only if the clipboard has not changed since. Native text-selection copies and other clipboard tools may retain text.

**Not unhackable:** encryption at rest cannot protect text while displayed/unlocked or once copied, nor defeat a compromised OS, administrator or malware. Offline guesses can bypass the UI cooldown; the KDF slows guessing but cannot save a weak passphrase. Lost passphrase plus lost Apple unlock access can mean permanent loss. See `SECURITY.md` for the threat model.

## Storage, backups and login

- Plain library: `~/Library/Application Support/Apply Pocket/entries.json`.
- Encrypted library: same folder, `entries.pocket`. It takes precedence over leftover JSON.
- UI preferences: defaults domain `local.applypocket.app`.
- Keys are not written into plaintext files or UserDefaults. Optional Apple unlock uses the protected Keychain.

Atomic writes and owner-only permissions protect saved files. Settings has import/export and Show local storage. Imports replace after confirmation and retain a recovery copy; invalid files are rejected. Damaged libraries are not silently overwritten with blank defaults. Plain-mode backups remain plaintext. Protect exported copies yourself. Clipboard managers and system clipboard features can retain copies independently of this app.

Launch at login is off by default. Enable it only after choosing the final app location; macOS may require Login Items approval. A real login cycle needs manual verification.

## Build and verification

```sh
bash build.sh
```

Uses Apple CommandLineTools without changing the system Xcode selection/license. No third-party app dependencies. Builds an optimized bundle, embeds the icon, signs with hardened runtime, runs core/backup/icon/cryptographic/native integration checks, and verifies the signature.

Tests use disposable synthetic libraries and a private named pasteboard, not real user data or the general clipboard. `APPLYPOCKET_TEST_ROOT` chooses the fixture directory; build.sh defaults to the Hermes scratch directory, while standalone tests default to `~/Library/Caches/Apply Pocket Tests`.

**Real Touch ID, Mac-password fallback and live Keychain save/remove remain manual checks.** Query-policy tests and AES/passphrase round trips do not prove a completed biometric unlock. This is not a third-party security audit. Tests never enable login items or encryption on the real library.

Artwork is in Assets. The Pocket Green palette in `Assets/BrandPalette.json` is shared by native colors and artwork, with bright green surfaces and dark ink for contrast. Optional regeneration with `python3 Tools/make_icon.py`, `iconutil -c icns .build/AppIcon.iconset -o Assets/AppIcon.icns`, then `python3 Tools/make_web_art.py` requires Pillow; ordinary builds copy the included ICNS. The static website is in docs/ and is published by GitHub Pages. It uses fictional demo text and never reads the app library. Preview it locally with `python3 -m http.server --directory docs` and check it with `python3 Tests/test_site.py`.

Answer generation and automatic form filling/pasting remain out of scope. Optional question summaries are reading aids, not answer recommendations. Saved sponsorship and salary entries remain your own reusable text; company research is a separate, user-initiated provider lookup, not a verified employer report.
