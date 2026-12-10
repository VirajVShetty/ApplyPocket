# Security model for Apply Pocket

The core library is a local utility, not a hosted service. There is no application API server, cloud database, remote account, or network sync. Version 1.5.2 (10) includes optional, explicit company-provider requests and an optional on-device question-topic overlay that reads highlighted text only while it is switched on; the app as a whole is not network-free. Summaries do not use the network. The website is a separate static download site and never receives a library.

## Two different locks

- **Edit lock** is for accidental clicks. It keeps the library readable and copyable but prevents editing, pasting, deleting, adding, duplicating, and reordering. It is not authentication.
- **Vault lock**, available after encryption is enabled, removes the library from the interface and releases the application's current key reference. Reopening requires the vault passphrase or an explicitly configured Apple Keychain authentication path. This is not a claim of guaranteed zeroization of all Swift/OS memory copies.

## Encryption design

The optional encrypted library uses Apple's CryptoKit AES-256-GCM. A fresh random nonce protects each save. A password-derived key uses PBKDF2-HMAC-SHA256 with a random salt and 600,000 iterations. Authenticated data binds the envelope format, version, salt and work factor. Validation rejects unsupported settings and oversized inputs before expensive operations. Labels, questions, tags and answers are all inside the encrypted payload, not plaintext metadata.

A minimum 12-character passphrase is required. Prefer a long, unique random passphrase. A short numeric PIN is deliberately not offered: a person who copies the file can try passwords offline and bypass any UI attempt limit. The derivation cost slows guessing; it does not make weak passwords safe. Failed attempts in the running app also trigger a cooldown.

Apple unlock is an optional **additional** way to use the same vault, not a replacement for the recovery passphrase. The key is stored in the local, non-synchronizing, device-only, when-unlocked Apple Keychain with a user-presence access control. macOS handles biometric or Mac-password verification. No Touch ID template, fingerprint, or Mac login password is collected by this app. Authentication is enforced on retrieval by the Keychain, not just by hiding a freely readable key behind a dialog. Availability depends on the Mac, macOS configuration and the app's signing environment.

Enabling encryption must first write and verify an encrypted vault. Only after success may the app remove its old `entries.json` and its own local `before-import-*.json` recovery files. Existing external exports, Time Machine/APFS snapshots and storage remnants may still contain plaintext. File deletion is not guaranteed secure erasure, especially on SSDs.

Encrypted-library exports remain encrypted. Importing older plaintext JSON into an unlocked encrypted library re-encrypts the imported document. Old plaintext libraries remain supported until the user explicitly enables encryption. Installing an update does not silently select a password or encrypt the user's data.

## Floating quick-copy titles and field shortcuts

The optional arrow-only dropdown expands a compact list of pinned titles beside the floating button while the library is available. It hides on vault lock, authentication, or a blocked library load; stale clicks are rejected. UserDefaults stores only the enabled/collapsed UI preferences and selected item IDs/order, never private titles, values, or answers. Collapsing the links is not authentication; vault locking hides the dropdown as well. The right-click Hide action requests vault locking before hiding the controls and keeps the library visible if saving or locking fails. The existing library remains the source of text and is resolved again at each deliberate copy action. Quick-copy uses the same encrypted-mode clipboard tracking and conditional clearing as the main library. Its titles are visible while unlocked, so choose which ones to display. Edit lock still permits copying and is not an authentication boundary.

Per-field shortcuts start unassigned and copy only after an explicit key combination. They work with the dropdown hidden or collapsed, but never bypass a locked vault. Shortcut preferences identify the selected item and keys, not a separate copy of the saved text. Recording rejects conflicts without replacing an existing assignment. The optional Dock icon adds another native Quit route; showing it does not change the library's security model.

## Optional company-research boundary

Company research is separate from the offline library. Manual input or an explicit clipboard import stages a company for review. **Read selected text** requests only the focused selection through Accessibility when clicked; permission is required, and typing remains available. There is no screen capture/OCR, synthesized Copy command, background selection reading or clipboard polling. Importing text does not send a request. Review the company, choose **H-1B filings** or **Salary (6figr)** and click **Find company**.

The company goes directly to the selected provider's own name lookup: H1Bdata.info or the public salary website 6figr.com. Returned names are presented for the user to choose, not automatically opened as a first guess. Choosing a match opens the provider's company page inside the mini browser, not the default browser. No search-engine pages, queries or fallbacks are used. Role/location filters apply only to H-1B filings; 6figr has its own page filters. Use the legal employer name for filings. Official DOL data opens without sending company or filters.

Navigation and HTTP(S) page resources are limited to supported source hosts on default-port HTTPS using a fail-closed compiled WebKit policy. Unsupported destinations, local addresses, credentials in URLs and custom ports are rejected. This is a hostname boundary, not DNS pinning or source-content sanitization; approved providers and their infrastructure remain trusted. Lookup responses are limited to 2 MB, with 15-second request and 20-second resource timeouts. Input/source changes and closing research cancel stale lookups and clear obsolete matches.

The app does not automatically include private library values, answers, tags or vault keys. Review all fields: providers may log requests and queries under their own policies, and vault encryption cannot protect text after sending it. Research fields, matches and validation messages are RAM-only. The mini browser uses a nonpersistent web-data store; closing research clears those fields and browsing, not provider logs or OS/network traces. This is not guaranteed zeroization of all memory copies.

No public source covers every position, and results are not verified employer reports. H1Bdata.info indexes LCA filings; the official DOL disclosure link is the primary verification route. Source headers distinguish LCA base wages from 6figr reported total compensation, which may include stock and bonus. Neither is interchangeable with posted base pay. A filing is not a visa approval, current opening or sponsorship guarantee. Providers can be incomplete, out of date, paywalled or block requests; the app does not bypass restrictions. Research is optional and requires no API key.

## Optional on-device question summaries

The **Question summary overlay** starts off each launch. Header, settings, right-click and menu-bar controls enable a selected-text watcher. While on, it polls the focused selection through Accessibility and labels new stable highlights locally. It never reads the rest of the page, captures the screen or uses OCR. Turning it off stops the timer and clears pending text and results. Permission is requested only through the explicit **Enable selected-text access…** button. **Summarize selection** refreshes manually; **Summarize clipboard** explicitly reads copied text. The clipboard is never polled.

Generation uses Apple's on-device Foundation Models only on macOS 26+ when Apple Intelligence is enabled and the model is available. Availability is checked; no cloud fallback, network request, account or API key is used for summaries. The macOS 13+ core library remains available independently.

The short topic label is not a full interpretation or an answer recommendation. It may omit conditions, so exact important wording such as “not,” “ever” and “future” is shown separately and users must check the expandable original. The overlay does not select Yes/No, paste, fill or submit answers.

Question and result are held only in RAM, with no saved question history. Closing/off, hiding, sleep and quitting cancel generation, clear app state and invalidate stale callbacks. Releasing references is not guaranteed secure zeroization of Swift/OS/model memory copies. The summary feature neither clears nor overwrites the shared clipboard. Existing conditional clearing of vault-owned copies is separate. Other apps and clipboard history may retain the question; text displayed in the overlay remains visible to screen capture or shoulder surfing.

## Limits — not an unhackable guarantee

- While unlocked, the app must have access to readable text and its working key. Malware, an administrator, a compromised OS, injected code, or an attacker controlling an unlocked session may defeat that boundary.
- Copy is an explicit escape from the vault: macOS's clipboard, Universal Clipboard and clipboard managers can expose or retain that text. Clearing the app-owned clipboard later cannot erase other applications' copies. The app clears only a clipboard it still owns, never newer clipboard contents.
- Screen capture, accessibility tools and shoulder surfing can see text the user chooses to display. Apply Pocket does not capture the screen; its optional research and summary actions read a focused selection through Accessibility only when requested.
- Files use owner-only permissions, but permissions do not defeat an administrator or physical compromise. Use FileVault, macOS updates and a strong Mac login password as additional protection.
- There is no password recovery service or universal reset key. Losing the passphrase and Apple unlock access can make a vault unrecoverable. Keep a protected encrypted backup and remember its passphrase.
- This is a locally signed, non-notarized build. Local tests are not a third-party security audit.

## Verification scope

Automated checks must use disposable synthetic fixtures, a private named pasteboard and scratch files. They must not enable encryption on the real user library, request a real biometric approval, or store user secrets in test logs. Real-device Touch ID and a logout/login cycle require user verification; cryptographic round trips and an authentication API configuration test do not prove a completed biometric unlock.

## Primary design references

- Apple CryptoKit AES.GCM authenticated encryption: https://developer.apple.com/documentation/cryptokit/aes/gcm
- Apple Security user-presence access control: https://developer.apple.com/documentation/security/secaccesscontrolcreateflags/userpresence
- OWASP Password Storage Cheat Sheet, PBKDF2 work factors: https://cheatsheetseries.owasp.org/cheatsheets/Password_Storage_Cheat_Sheet.html
