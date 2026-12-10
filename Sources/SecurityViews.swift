import SwiftUI

struct VaultLockedView: View {
    @ObservedObject var store: PocketStore
    var body: some View {
        VStack(spacing: 17) {
            Spacer()
            Image(systemName: "lock.shield.fill").font(.system(size: 42)).foregroundStyle(.secondary)
            Text("Your pocket is locked").font(.title3.weight(.semibold))
            Text("Unlock your encrypted library to see or copy your saved words.").font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 270)
            if store.authBusy { ProgressView("Verifying…").controlSize(.small) }
            Button("Unlock with passphrase") { store.error = ""; store.authMode = "unlock" }.buttonStyle(.borderedProminent).disabled(store.authBusy || store.loadBlocked)
            if store.biometricEnabled { Button("Touch ID / Mac password") { store.unlockWithApple() }.disabled(store.authBusy || store.loadBlocked) }
            Button("Restore encrypted backup…") { store.restoreEncryptedBackup() }.font(.caption).disabled(store.authBusy)
            Text("There is no master password or online reset.\nKeep your passphrase and an encrypted backup safe.").font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.top, 8)
            Spacer()
        }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct VaultSetupSheet: View {
    @ObservedObject var store: PocketStore
    @PocketState private var passphrase = ""
    @PocketState private var confirmation = ""
    @PocketState private var acknowledged = false
    var enabling: Bool { store.authMode == "enable" }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(enabling ? "Encrypt your library" : "Unlock your vault", systemImage: "lock.shield").font(.headline)
            Text(enabling ? "Choose a unique passphrase of at least 12 characters. A long passphrase is safer than a short numeric code." : "Enter your vault passphrase. This is not necessarily your Mac login password.").font(.callout).foregroundStyle(.secondary)
            SecureField("Vault passphrase", text: $passphrase).textFieldStyle(.roundedBorder).disabled(store.authBusy)
            if enabling {
                SecureField("Confirm passphrase", text: $confirmation).textFieldStyle(.roundedBorder).disabled(store.authBusy)
                Text("The app will encrypt and verify your library, then remove its old entries.json and local plaintext recovery files. External exports, system backups and storage remnants may still contain plaintext.").font(.caption).foregroundStyle(.secondary)
                Toggle("I understand there is no password reset. I will keep this passphrase safe.", isOn: $acknowledged).font(.caption).disabled(store.authBusy)
            }
            if !store.error.isEmpty { Text(store.error).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            if store.authBusy { ProgressView("Working securely on your Mac…").controlSize(.small) }
            HStack {
                Button("Cancel") { passphrase = ""; confirmation = ""; store.authMode = "" }.disabled(store.authBusy)
                Spacer()
                Button(enabling ? "Encrypt library" : "Unlock") {
                    let secret = passphrase
                    passphrase = ""; confirmation = ""
                    if enabling { store.enableEncryption(passphrase: secret) } else { store.unlockWithPassphrase(secret) }
                }.keyboardShortcut(.defaultAction).disabled(store.authBusy || passphrase.isEmpty || (enabling && (passphrase.count < 12 || passphrase != confirmation || !acknowledged)))
            }
        }.padding(24).frame(width: 370).onDisappear { passphrase = ""; confirmation = "" }
    }
}

struct SecuritySettingsView: View {
    @ObservedObject var store: PocketStore
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PocketSectionHeader("Privacy & security")
            if store.vaultEnabled {
                Label("Encrypted library · AES-256-GCM", systemImage: "lock.shield.fill").font(.callout)
                Toggle("Use Touch ID / Mac password", isOn: Binding(get: { store.biometricEnabled }, set: { store.setAppleUnlock($0) })).disabled(store.authBusy)
                Text("Apple verification is an optional unlock method. Keep your vault passphrase for recovery and encrypted backups. Availability depends on your Mac and app-signing setup.").font(.caption).foregroundStyle(.secondary)
                Button("Lock vault now") { store.lockVault() }.disabled(store.authBusy)
                Text("Locks when collapsed, after 5 minutes without activity in this app, and on system sleep/session changes. Copy-button text is cleared after 60 seconds or on locking, only if the clipboard has not since changed. Native text-selection copies and other clipboard tools may retain text.").font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Your library is currently stored as plaintext on this Mac. The edit lock only prevents accidental changes; it is not encryption.").font(.caption).foregroundStyle(.secondary)
                Button("Enable encrypted vault…") { store.error = ""; store.authMode = "enable" }.disabled(store.loadBlocked || store.authBusy)
                Text("Use a passphrase first. You can then opt in to Apple verification. Encryption is not enabled until you complete setup.").font(.caption).foregroundStyle(.secondary)
            }
            Text("No backend or cloud sync. Not unhackable: unlocked text and copied text may be accessible to the OS, clipboard tools, or malware. Use a trusted, up-to-date Mac.").font(.caption).foregroundStyle(.secondary)
        }
    }
}
