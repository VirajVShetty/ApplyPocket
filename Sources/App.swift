import AppKit
import SwiftUI
import ServiceManagement
import Carbon

final class PocketStore: ObservableObject {
    @Published var document: PocketDocument {
        didSet { if deferNextPersist { deferNextPersist = false; schedulePersist() } else { persist() } }
    }
    @Published var editLocked = true { didSet { if oldValue != editLocked { securityGeneration += 1 } } }
    var securityGeneration: UInt64 = 0
    @Published var reordering = false
    @Published var vaultEnabled = false
    @Published var vaultLocked = false
    @Published var authBusy = false
    @Published var authMode = ""
    @Published var biometricEnabled = false
    var vaultSession: VaultSession?
    var vaultEnvelope: VaultEnvelope?
    var suppressPersistence = false
    var failedUnlockAttempts = 0
    var retryAfter: Date?
    var lastActivity = Date()
    var lockAfterAuth = false
    var ownedClipboard: NSPasteboard?
    var ownedClipboardChange: Int?
    var vaultURL: URL { fileURL.deletingPathExtension().appendingPathExtension("pocket") }
    var editsBlocked: Bool { editLocked || loadBlocked || vaultLocked || authBusy }
    @Published var query = ""
    @Published var section = 0
    @Published var settings = false
    @Published var toast = ""
    @Published var error = ""
    @Published var loadBlocked = false
    @Published var loginEnabled = false
    @Published var loginNote = ""
    @Published var shortcutIndex = UserDefaults.standard.integer(forKey: "shortcutIndex")
    @Published var shortcutNote = ""
    let fileURL: URL
    var toggle: (() -> Void)?
    var updateShortcut: (() -> Void)?
    var openCompanyResearch: (() -> Void)?
    @Published var questionSummaryEnabled = false
    var setQuestionSummary: ((Bool) -> Void)?
    @Published var wheelShortcut = WheelShortcut.load(from: .standard)
    @Published var wheelShortcutStatus = ""
    @Published var wheelRecording = false
    let preferenceDefaults: UserDefaults
    @Published var quickCopy = QuickCopyPreferences() { didSet { quickCopy.save(to: preferenceDefaults) } }
    @Published var fieldShortcuts = FieldShortcutPreferences() { didSet { fieldShortcuts.save(to: preferenceDefaults) } }
    @Published var fieldShortcutErrors: [String:String] = [:]
    @Published var fieldShortcutsStatus = ""
    @Published var fieldRecordingID: String?
    var anyShortcutRecording: Bool { wheelRecording || fieldRecordingID != nil }
    var requestFieldShortcut: ((String,WheelShortcut) -> Void)?
    var removeFieldShortcut: ((String) -> Void)?
    var fieldRecordingChanged: ((String?) -> Void)?
    @Published var showDockIcon = false
    var requestDockVisibility: ((Bool) -> Void)?
    var changeWheelShortcut: ((WheelShortcut) -> Void)?
    var wheelRecordingChanged: ((Bool) -> Void)?
    private var toastTask: DispatchWorkItem?

    init(fileURL: URL? = nil, preferences: UserDefaults = .standard) {
        self.preferenceDefaults = preferences
        self.quickCopy = QuickCopyPreferences.load(from: preferences)
        self.fieldShortcuts = FieldShortcutPreferences.load(from: preferences)
        self.showDockIcon = preferences.bool(forKey: "showDockIcon")
        self.wheelShortcut = WheelShortcut.load(from: preferences)
        self.shortcutIndex = preferences.integer(forKey: "shortcutIndex")
        self.fileURL = fileURL ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Apply Pocket/entries.json")
        self.document = .blank
        if FileManager.default.fileExists(atPath: self.vaultURL.path) {
            vaultEnabled = true; vaultLocked = true
            document = PocketDocument(commonValues: [], cards: [])
            do { let envelope = try PocketVault.load(from: vaultURL); vaultEnvelope = envelope; biometricEnabled = VaultKeychain.isConfigured(envelope) }
            catch { self.error = "Could not open the encrypted vault. It has not been changed. Restore a valid encrypted backup to recover. \(error.localizedDescription)"; loadBlocked = true }
        } else if FileManager.default.fileExists(atPath: self.fileURL.path) {
            do { document = try PocketFile.load(from: self.fileURL) }
            catch { self.error = "Could not open saved entries. The original file has not been changed. Export a copy or import a valid backup to recover.\n\(error.localizedDescription)"; loadBlocked = true }
        }
        refreshLogin()
    }
    func persist() {
        cancelPendingSave()
        guard !loadBlocked, !suppressPersistence, !vaultLocked else { return }
        do {
            if vaultEnabled { try saveVaultNow() }
            else { try PocketFile.save(document, to: fileURL) }
            saveCount += 1
        }
        catch { self.error = "Your latest changes could not be saved: \(error.localizedDescription). Keep the app open and export a backup." }
    }
    private(set) var saveCount = 0
    /// Keystroke edits mark the next document change as deferrable; everything else saves immediately.
    var deferNextPersist = false
    private var pendingSave: DispatchWorkItem?
    static let typingSaveDelay: TimeInterval = 0.6
    var hasPendingSave: Bool { pendingSave != nil }
    func schedulePersist() {
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.pendingSave = nil
            // Never write while a migration, unlock or re-key is running; retry once it settles.
            if self.authBusy { self.schedulePersist() } else { self.persist() }
        }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.typingSaveDelay, execute: work)
    }
    func cancelPendingSave() { pendingSave?.cancel(); pendingSave = nil }
    /// Write any coalesced typing edits now (before security work, export, lock or quit).
    func flushPendingSave() { if pendingSave != nil { persist() } }
    func copy(_ text: String, pasteboard: NSPasteboard = .general) {
        guard !text.isEmpty, !vaultLocked, !authBusy else { return }
        pasteboard.clearContents()
        if pasteboard.setString(text, forType: .string) { notice("Copied"); if vaultEnabled { trackClipboard(pasteboard) } }
        else { error = "Could not write to the clipboard. Please try again." }
    }
    func notice(_ message: String) {
        toastTask?.cancel(); toast = message
        let work = DispatchWorkItem { [weak self] in self?.toast = "" }
        toastTask = work; DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }
    func addCard() {
        guard !editsBlocked else { return }
        query = ""; section = 1
        document.cards.insert(AnswerCard(id: UUID(), question: "", answer: "", tags: ""), at: 0)
    }
    func addValue() {
        guard !editsBlocked else { return }
        query = ""; section = 0
        document.commonValues.append(CommonValue(id: UUID(), label: "New value", value: ""))
    }
    func refreshLogin() {
        loginEnabled = SMAppService.mainApp.status == .enabled
        loginNote = SMAppService.mainApp.status == .requiresApproval ? "Approve Apply Pocket in System Settings → General → Login Items." : ""
    }
    func setLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            refreshLogin()
        } catch { refreshLogin(); self.error = "Launch at login could not be changed: \(error.localizedDescription). Install the app in Applications and try again." }
    }
    func exportBackup() {
        flushPendingSave()
        if vaultEnabled { exportEncryptedBackup(); return }
        let panel = NSSavePanel(); panel.title = "Export Apply Pocket backup"
        panel.nameFieldStringValue = "Apply-Pocket-backup.json"; panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            if loadBlocked { try Data(contentsOf: fileURL).write(to: url, options: .atomic) }
            else { try PocketBackup.write(document, to: url) }
            notice("Backup exported")
        } catch { self.error = "Export failed: \(error.localizedDescription)" }
    }
    func importBackup() {
        guard !editsBlocked else { return }
        flushPendingSave()
        if vaultEnabled { importIntoVault(); return }
        let panel = NSOpenPanel(); panel.title = "Import Apply Pocket backup"
        panel.allowedContentTypes = [.json]; panel.allowsMultipleSelection = false; panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let incoming = try PocketFile.load(from: url)
            let alert = NSAlert(); alert.messageText = "Replace your current library?"
            alert.informativeText = "This backup contains \(incoming.commonValues.count) common values and \(incoming.cards.count) answers. Export first if you want to keep your current entries."
            alert.addButton(withTitle: "Cancel"); alert.addButton(withTitle: "Replace library")
            guard alert.runModal() == .alertSecondButtonReturn else { return }
            // Preserve the old on-disk library before a replacement, including unreadable files.
            if FileManager.default.fileExists(atPath: fileURL.path) {
                let recovery = fileURL.deletingLastPathComponent().appendingPathComponent("before-import-\(UUID().uuidString).json")
                try FileManager.default.copyItem(at: fileURL, to: recovery)
            }
            try PocketBackup.write(incoming, to: fileURL)
            loadBlocked = false; document = incoming; error = ""; query = ""; notice("Backup imported")
        } catch { self.error = "Import failed. Your existing library is unchanged.\n\(error.localizedDescription)" }
    }
}

// Explicit property-wrapper alias supports the CommandLineTools SDK without Xcode macro plugins.
// Declared in PocketTheme.swift so theme-only test builds share it.

struct PocketView: View {
    @ObservedObject var store: PocketStore
    @PocketState private var expanded: Set<UUID> = []
    @PocketState private var deleting: UUID?
    @FocusState private var searchFocused: Bool
    private let accent = PocketTheme.accent
    private var filteredReplies: [String] { QuickReplies.search(store.query) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "square.on.square.fill").foregroundStyle(accent).font(.title2)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Apply Pocket").font(.title3.weight(.semibold))
                    Text("Your words, within reach").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing: 2) {
                    Button { store.setQuestionSummary?(!store.questionSummaryEnabled) } label: { Image(systemName: store.questionSummaryEnabled ? "text.bubble.fill" : "text.bubble") }
                        .buttonStyle(PocketToolbarButtonStyle(active: store.questionSummaryEnabled))
                        .help(store.questionSummaryEnabled ? "Turn off question topics" : "Turn on question topics · labels highlighted questions on this Mac").accessibilityLabel("Question topics").accessibilityValue(store.questionSummaryEnabled ? "On" : "Off").disabled(store.anyShortcutRecording && !store.questionSummaryEnabled)
                    Button { store.openCompanyResearch?() } label: { Image(systemName: "building.2") }.buttonStyle(PocketToolbarButtonStyle()).help("Company H-1B filings and salary research").accessibilityLabel("Company research").disabled(store.anyShortcutRecording)
                    Button { store.settings.toggle() } label: { Image(systemName: store.settings ? "gearshape.fill" : "gearshape") }.buttonStyle(PocketToolbarButtonStyle(active: store.settings)).help("Settings and backups").accessibilityLabel("Settings").disabled(store.vaultLocked || store.authBusy)
                    Button { store.toggle?() } label: { Image(systemName: "minus") }.buttonStyle(PocketToolbarButtonStyle()).help("Collapse panel · Escape").accessibilityLabel("Collapse panel")
                }
            }.padding(.horizontal, 14).padding(.vertical, 12).background(.bar).background(DragArea())
            Divider()
            HStack(spacing: 7) {
                Image(systemName: store.editLocked ? "lock.fill" : "lock.open").font(.caption).foregroundStyle(.secondary)
                Text(store.vaultLocked ? "Vault locked · Unlock to view entries" : store.editLocked ? "Editing locked · Copy is still available" : "Editing enabled").font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 2)
                Button(store.editLocked ? "Unlock editing" : "Lock editing") { store.editLocked.toggle(); if store.editLocked { store.reordering = false } }.controlSize(.small).disabled(store.vaultLocked || store.authBusy)
                if store.vaultEnabled && !store.vaultLocked { Button { store.lockVault() } label: { Image(systemName: "lock.shield") }.buttonStyle(PocketToolbarButtonStyle()).help("Lock encrypted vault").accessibilityLabel("Lock encrypted vault").disabled(store.authBusy) }
            }.padding(.horizontal, 14).padding(.vertical, 8)
            if !store.error.isEmpty {
                HStack(alignment: .top) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text(store.error).font(.caption).textSelection(.enabled)
                    if !store.loadBlocked { Button("Dismiss") { store.error = "" }.font(.caption) }
                }.padding(10).background(Color.orange.opacity(0.09))
            }
            if store.vaultLocked { VaultLockedView(store: store) }
            else if store.settings { settingsView }
            else {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search values, answers, tags…", text: $store.query)
                        .textFieldStyle(.plain).focused($searchFocused).accessibilityLabel("Search library")
                    if !store.query.isEmpty { Button { store.query = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).accessibilityLabel("Clear search") }
                }.padding(10).background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 9)).padding(.horizontal, 14).padding(.top, 14)
                Picker("Library section", selection: $store.section) {
                    Text("Values").tag(0); Text("Answers").tag(1); Text("Quick replies").tag(2)
                }.pickerStyle(.segmented).labelsHidden().padding(14)
                if store.section == 1 {
                    HStack {
                        Text(store.reordering ? "Use the arrows to move prompts" : "Your reusable questions & answers").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button { store.reordering.toggle() } label: { Label(store.reordering ? "Done" : "Reorder", systemImage: "arrow.up.arrow.down") }.controlSize(.small).disabled(store.editsBlocked)
                    }.padding(.horizontal, 14).padding(.bottom, 10)
                }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        if store.section == 0 {
                            let values = store.document.filteredValues(store.query)
                            ForEach(values) { item in valueRow(item) }
                            if values.isEmpty { emptyState }
                        } else if store.section == 1 {
                            let cards = store.document.filteredCards(store.query)
                            ForEach(cards) { card in answerRow(card) }
                            if cards.isEmpty { emptyState }
                        } else {
                            let replies = filteredReplies
                            Text("Ready-to-copy text. Choose only what fits the question.").font(.caption).foregroundStyle(.secondary).padding(.bottom, 4)
                            ForEach(replies, id: \.self) { reply in
                                HStack {
                                    Text(reply).font(.body)
                                    Spacer()
                                    Button { store.copy(reply) } label: { Label("Copy", systemImage: "doc.on.doc") }.buttonStyle(PocketCopyButtonStyle()).controlSize(.small).accessibilityLabel("Copy \(reply)")
                                }.padding(12).background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.06)))
                            }
                            if replies.isEmpty { emptyState }
                        }
                    }.padding(.horizontal, 14).padding(.bottom, 14)
                }
                Divider()
                HStack {
                    if store.section != 2 {
                        Button { if store.section == 0 { store.addValue() } else { store.addCard(); if let id = store.document.cards.first?.id { expanded.insert(id) } } } label: {
                            Label(store.section == 0 ? "Add value" : "New answer", systemImage: "plus")
                        }.disabled(store.editsBlocked)
                    } else {
                        Image(systemName: "text.quote").foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !store.toast.isEmpty { Label(store.toast, systemImage: "checkmark.circle.fill").foregroundStyle(accent).font(.caption).accessibilityLabel(store.toast) }
                    else { Text("Copy here. Paste yourself.").font(.caption).foregroundStyle(.secondary) }
                }.padding(.horizontal, 14).padding(.vertical, 10).background(.bar)
            }
        }.frame(minWidth: 340, minHeight: 400).background(Color(nsColor: .windowBackgroundColor))
        .tint(accent)
        .sheet(isPresented: Binding(get: { !store.authMode.isEmpty }, set: { if !$0 && !store.authBusy { store.authMode = "" } })) { VaultSetupSheet(store: store) }
        .onExitCommand { store.toggle?() }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("PocketSearch"))) { _ in searchFocused = true }
        .alert("Delete this answer?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Cancel", role: .cancel) { deleting = nil }
            Button("Delete", role: .destructive) { if let id = deleting { store.deleteCard(id: id) }; deleting = nil }
        } message: { Text("This cannot be undone. Export a backup to keep a copy.") }
    }
    var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: store.query.isEmpty ? "text.bubble" : "magnifyingglass").font(.system(size: 34, weight: .light)).foregroundStyle(.secondary)
            Text(store.query.isEmpty ? "A little less rewriting." : "No matches").font(.title3.weight(.semibold))
            Text(store.query.isEmpty ? "Save an answer once, then reuse it on your next application. Start with New answer below." : "Try a different phrase, or switch library sections.").font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 260)
        }.padding(.vertical, 36).padding(.horizontal, 18).frame(maxWidth: .infinity)
    }
    func valueBinding(_ id: UUID, label: Bool) -> Binding<String> {
        Binding(get: { guard let v = store.document.commonValues.first(where: { $0.id == id }) else { return "" }; return label ? v.label : v.value }, set: { text in
            store.updateValue(id: id, label: label, text: text)
        })
    }
    func cardBinding(_ id: UUID, _ field: Int) -> Binding<String> {
        Binding(get: { guard let c = store.document.cards.first(where: { $0.id == id }) else { return "" }; return field == 0 ? c.question : field == 1 ? c.answer : c.tags }, set: { text in
            store.updateCard(id: id, field: field, text: text)
        })
    }
    func valueRow(_ value: CommonValue) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            TextField("Label", text: valueBinding(value.id, label: true)).textFieldStyle(.plain).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).accessibilityLabel("Value label").disabled(store.editsBlocked)
            HStack(alignment: .top, spacing: 10) {
                TextField("Enter your value", text: valueBinding(value.id, label: false), axis: .vertical).textFieldStyle(.plain).lineLimit(1...5).font(.body).accessibilityLabel(value.label).disabled(store.editsBlocked)
                Button { store.pasteValue(id: value.id) } label: { Image(systemName: "doc.on.clipboard") }.buttonStyle(.borderless).foregroundStyle(.secondary).help("Paste clipboard text into this value").accessibilityLabel("Paste \(value.label)").disabled(store.editsBlocked)
                Button { store.copy(value.value) } label: { Image(systemName: "doc.on.doc") }.buttonStyle(PocketCopyButtonStyle()).controlSize(.small).help("Copy \(value.label)").accessibilityLabel("Copy \(value.label)").disabled(value.value.isEmpty)
            }
        }.padding(12).background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.06))).disabled(store.loadBlocked)
    }
    func answerRow(_ card: AnswerCard) -> some View {
        let isExpanded = expanded.contains(card.id)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                Button { if isExpanded { expanded.remove(card.id) } else { expanded.insert(card.id) } } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                        Text(card.question.isEmpty ? "Untitled answer" : card.question).font(.headline).multilineTextAlignment(.leading).lineLimit(isExpanded ? nil : 2)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.buttonStyle(.plain).help("Expand to read or edit")
                Menu {
                    Button("Edit / expand") { expanded.insert(card.id) }
                    Button("Duplicate") { store.duplicateCard(id: card.id) }
                    Button("Move up") { store.moveCard(id: card.id, offset: -1) }.disabled(store.document.cards.first?.id == card.id)
                    Button("Move down") { store.moveCard(id: card.id, offset: 1) }.disabled(store.document.cards.last?.id == card.id)
                    Divider()
                    Button("Delete…", role: .destructive) { deleting = card.id }
                } label: { Image(systemName: "ellipsis.circle") }.menuStyle(.borderlessButton).menuIndicator(.hidden).tint(.secondary).fixedSize().help("Answer actions").accessibilityLabel("Answer actions").disabled(store.editsBlocked)
            }
            if store.reordering {
                HStack {
                    Label("Move prompt", systemImage: "arrow.up.arrow.down").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button { store.moveCard(id: card.id, offset: -1) } label: { Label("Up", systemImage: "arrow.up") }.disabled(store.editsBlocked || store.document.cards.first?.id == card.id)
                    Button { store.moveCard(id: card.id, offset: 1) } label: { Label("Down", systemImage: "arrow.down") }.disabled(store.editsBlocked || store.document.cards.last?.id == card.id)
                }.controlSize(.small)
            }
            if isExpanded {
                TextField("Question or title", text: cardBinding(card.id, 0), axis: .vertical).textFieldStyle(.roundedBorder).accessibilityLabel("Question or title").disabled(store.editsBlocked)
                HStack {
                    Text("Answer").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Spacer()
                    Button("Paste question") { store.pasteCard(id: card.id, field: 0) }.disabled(store.editsBlocked)
                    Button("Paste answer") { store.pasteCard(id: card.id, field: 1) }.disabled(store.editsBlocked)
                }.controlSize(.small)
                TextEditor(text: cardBinding(card.id, 1)).font(.body).frame(minHeight: 130, maxHeight: 260).padding(5).background(Color.primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 6)).overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.12))).accessibilityLabel("Multiline answer").disabled(store.editsBlocked)
                TextField("Category or tags (optional)", text: cardBinding(card.id, 2)).textFieldStyle(.roundedBorder).font(.caption).accessibilityLabel("Category or tags").disabled(store.editsBlocked)
            } else {
                Text(card.answer.isEmpty ? "Expand to write your answer…" : card.answer).font(.callout).foregroundStyle(.secondary).lineLimit(3)
                if !card.tags.isEmpty { Text(card.tags).font(.caption.weight(.medium)).foregroundStyle(accent) }
            }
            HStack(spacing: 8) {
                Button("Question") { store.copy(card.copyText(.question)) }.disabled(card.question.isEmpty).help("Copy question")
                Button("Answer") { store.copy(card.copyText(.answer)) }.buttonStyle(PocketCopyButtonStyle()).disabled(card.answer.isEmpty).help("Copy answer")
                Button("Both") { store.copy(card.copyText(.both)) }.disabled(card.question.isEmpty && card.answer.isEmpty).help("Copy question and answer")
                Spacer(minLength: 0)
                Image(systemName: "doc.on.doc").foregroundStyle(.tertiary).accessibilityHidden(true)
            }.font(.subheadline).controlSize(.small)
        }.padding(12).background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.06))).disabled(store.loadBlocked)
    }
    var settingsView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Settings & backups").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                PocketSettingsGroup { FieldShortcutsView(store: store) }
                PocketSettingsGroup { QuickCopySettingsView(store: store) }
                PocketSettingsGroup { WheelSettingsView(store: store) }
                PocketSettingsGroup { DockSettingsView(store: store) }
                PocketSettingsGroup {
                    PocketSectionHeader("Question topics")
                    Toggle("Question summary overlay",isOn:Binding(get:{store.questionSummaryEnabled},set:{store.setQuestionSummary?($0)})).disabled(store.anyShortcutRecording && !store.questionSummaryEnabled)
                    Text("While on, each new question you highlight gets a short topic label from the on-device model. Only highlighted text is read, never the whole page. Off each launch. You choose the answer; check the original wording.").font(.caption).foregroundStyle(.secondary)
                }
                PocketSettingsGroup { SecuritySettingsView(store: store) }
                PocketSettingsGroup {
                    PocketSectionHeader("Panel shortcut")
                    Picker("Toggle panel", selection: $store.shortcutIndex) {
                        Text("⌃⌥J  ·  Control Option J").tag(0)
                        Text("⌘⇧9  ·  Command Shift 9").tag(1)
                        Text("⌃⌥Space  ·  Control Option Space").tag(2)
                    }.onChange(of: store.shortcutIndex) { _ in store.preferenceDefaults.set(store.shortcutIndex, forKey: "shortcutIndex"); store.updateShortcut?() }
                    Text(store.shortcutNote).font(.caption).foregroundStyle(.secondary)
                    Divider().padding(.vertical, 2)
                    Toggle("Launch at login", isOn: Binding(get: { store.loginEnabled }, set: { store.setLogin($0) }))
                    if !store.loginNote.isEmpty {
                        Text(store.loginNote).font(.caption)
                        Button("Open Login Items settings") { SMAppService.openSystemSettingsLoginItems() }
                    }
                }
                PocketSettingsGroup {
                    PocketSectionHeader("Library & backups")
                    HStack { Button("Import backup…") { store.importBackup() }.disabled(store.editsBlocked); Button(store.vaultEnabled ? "Export encrypted…" : "Export backup…") { store.exportBackup() }.disabled(store.authBusy) }
                    Text(store.vaultEnabled ? "Exports and recovery copies remain encrypted. Imports accept plaintext JSON or encrypted .pocket files; imported text is encrypted in your current vault." : "Backups are plain JSON and may contain personal information. Keep them somewhere private. Unlock editing to import. Imports replace the library after confirmation; a recovery copy is kept locally.").font(.caption).foregroundStyle(.secondary)
                    Button("Show local storage in Finder") { NSWorkspace.shared.activateFileViewerSelecting([store.vaultEnabled ? store.vaultURL : store.fileURL]) }
                }
                Text("Offline by design. No account, tracking, screenshots, form submission, or automatic pasting. Highlighted text is read only when you ask, or while Question topics is on. Copying places text on the macOS clipboard, where other tools may retain it. Optional encryption protects your saved library at rest, not text you choose to copy or display.").font(.caption).foregroundStyle(.secondary)
                HStack { Button("Back to library") { store.settings = false }; Spacer(); Button("Quit Apply Pocket") { NSApp.terminate(nil) } }
                if !store.toast.isEmpty { Text(store.toast).font(.caption).foregroundStyle(accent) }
            }.padding(18)
        }.onAppear { store.refreshLogin() }
    }
}

struct DragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { HeaderDragView() }
    func updateNSView(_ view: NSView, context: Context) {}
}
final class HeaderDragView: NSView {
    override var mouseDownCanMoveWindow: Bool { true }
}
final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == [.command, .shift], event.charactersIgnoringModifiers?.lowercased() == "z", NSApp.sendAction(NSSelectorFromString("redo:"), to: nil, from: self) { return true }
        if flags == .command, let key = event.charactersIgnoringModifiers?.lowercased(),
           let selector = ["v": "paste:", "c": "copy:", "x": "cut:", "a": "selectAll:", "z": "undo:"][key],
           NSApp.sendAction(NSSelectorFromString(selector), to: nil, from: self) { return true }
        return super.performKeyEquivalent(with: event)
    }
}
final class BubbleView: NSView {
    var toggle: (() -> Void)?
    var moved: (() -> Void)?
    var makeContextMenu: (() -> NSMenu)?
    private var startMouse = NSPoint.zero
    private var startOrigin = NSPoint.zero
    private var dragged = false
    override var acceptsFirstResponder: Bool { false }
    override func menu(for event: NSEvent) -> NSMenu? { makeContextMenu?() }
    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 4, dy: 4)
        let oval = NSBezierPath(ovalIn: rect)
        // Subtle top-lit gradient and hairline rim, like macOS control surfaces.
        let top = PocketTheme.vividNS.blended(withFraction: 0.18, of: .white) ?? PocketTheme.vividNS
        let bottom = PocketTheme.vividNS.blended(withFraction: 0.08, of: .black) ?? PocketTheme.vividNS
        NSGradient(starting: top, ending: bottom)?.draw(in: oval, angle: -90)
        NSColor.black.withAlphaComponent(0.12).setStroke(); oval.lineWidth = 1; oval.stroke()
        let rim = NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1))
        NSColor.white.withAlphaComponent(0.28).setStroke(); rim.lineWidth = 0.75; rim.stroke()
        let config = NSImage.SymbolConfiguration(pointSize: 21, weight: .medium)
        if let image = NSImage(systemSymbolName: "square.on.square", accessibilityDescription: "Toggle Apply Pocket")?.withSymbolConfiguration(config) {
            let tinted = NSImage(size: image.size, flipped: false) { rect in image.draw(in: rect); PocketTheme.onVividNS.set(); rect.fill(using: .sourceAtop); return true }
            tinted.draw(in: NSRect(x: (bounds.width-image.size.width)/2, y: (bounds.height-image.size.height)/2, width: image.size.width, height: image.size.height))
        }
    }
    override func mouseDown(with event: NSEvent) { startMouse = NSEvent.mouseLocation; startOrigin = window?.frame.origin ?? .zero; dragged = false }
    override func mouseDragged(with event: NSEvent) {
        let mouse = NSEvent.mouseLocation
        if hypot(mouse.x-startMouse.x, mouse.y-startMouse.y) > 3 { dragged = true }
        if dragged { window?.setFrameOrigin(NSPoint(x: startOrigin.x + mouse.x-startMouse.x, y: startOrigin.y + mouse.y-startMouse.y)) }
    }
    override func mouseUp(with event: NSEvent) { if dragged { moved?() } else { toggle?() } }
    override func accessibilityPerformPress() -> Bool { toggle?(); return true }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var store: PocketStore!
    var bubble: NSPanel!
    var panel: FloatingPanel!
    var status: NSStatusItem!
    var hotKey: EventHotKeyRef?
    var eventHandler: EventHandlerRef?
    var securityTimer: Timer?
    var activityMonitor: Any?
    var textWheel: TextWheelController?
    var quickCopyController: QuickCopyController?
    var companyResearchController: CompanyResearchController?
    var companyResearchPasteboard: NSPasteboard = .general
    var questionSummaryController: QuestionSummaryController?
    var questionSummaryPasteboard: NSPasteboard = .general
    var questionSummarySelectionReader:()->CompanyResearchSelection = { CompanyResearchSelectionReader.read() }
    var wheelHotKey: EventHotKeyRef?
    var panelHotKeyHeld = false
    var pendingWheelShortcut: WheelShortcut?
    var fieldHotkeys: [String:EventHotKeyRef] = [:]
    var fieldHotkeyIDs: [UInt32:String] = [:]
    var heldFieldHotkeys = Set<UInt32>()
    var nextFieldHotkeyID: UInt32 = 100
    var pendingFieldShortcut: (String,WheelShortcut)?
    var fieldShortcutPasteboard: NSPasteboard = .general
    let defaults = UserDefaults.standard
    let selfTest = CommandLine.arguments.contains("--self-test")

    func applicationDidFinishLaunching(_ notification: Notification) {
        if selfTest { runSelfTest(); return }
        // A second launch reopens the already running utility rather than creating more bubbles.
        let siblings = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "local.applypocket.app").filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
        if !siblings.isEmpty { DistributedNotificationCenter.default().postNotificationName(Notification.Name("ApplyPocketToggle"), object: nil); NSApp.terminate(nil); return }
        store = PocketStore()
        configureWindows()
        store.toggle = { [weak self] in self?.togglePanel() }
        store.updateShortcut = { [weak self] in self?.registerShortcut() }
        configureMenu(); registerShortcut(); configureSecurityLifecycle(); configureTextWheel(); configureFieldShortcuts(); configureDockSupport()
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(togglePanel), name: Notification.Name("ApplyPocketToggle"), object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(screenChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        bubble.orderFrontRegardless()
        quickCopyController?.refresh()
        if !defaults.bool(forKey: "hasOpened") { togglePanel(); defaults.set(true, forKey: "hasOpened") }
    }
    func configureWindows(pasteboard: NSPasteboard = .general) {
        companyResearchController?.stop(); companyResearchController = nil
        companyResearchPasteboard = pasteboard
        questionSummaryController?.stop();questionSummaryController=nil
        questionSummaryPasteboard=pasteboard;store.questionSummaryEnabled=false
        if selfTest { questionSummarySelectionReader = { .unavailable } }
        store.setQuestionSummary = { [weak self] enabled in self?.setQuestionSummaryEnabled(enabled) }
        store.openCompanyResearch = { [weak self] in self?.openCompanyResearch() }
        bubble = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 56, height: 56), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        bubble.level = .floating; bubble.hidesOnDeactivate = false; bubble.isOpaque = false; bubble.backgroundColor = .clear; bubble.hasShadow = true
        bubble.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]; bubble.isReleasedWhenClosed = false
        let view = BubbleView(frame: NSRect(x: 0, y: 0, width: 56, height: 56)); view.toggle = { [weak self] in self?.togglePanel() }; view.moved = { [weak self] in self?.saveBubblePosition() }
        view.makeContextMenu = { [weak self] in self?.floatingButtonContextMenu() ?? NSMenu() }
        view.toolTip = "Apply Pocket · click to open, drag to move, right-click for options"; view.setAccessibilityElement(true); view.setAccessibilityRole(.button); view.setAccessibilityLabel("Toggle Apply Pocket")
        bubble.contentView = view
        let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let x = defaults.object(forKey: "bubbleX") == nil ? visible.maxX-82 : defaults.double(forKey: "bubbleX")
        let y = defaults.object(forKey: "bubbleY") == nil ? visible.midY : defaults.double(forKey: "bubbleY")
        bubble.setFrameOrigin(NSPoint(x: x, y: y)); clampBubble()
        panel = FloatingPanel(contentRect: NSRect(x: 0, y: 0, width: 400, height: 600), styleMask: [.titled, .resizable, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "Apply Pocket"; panel.titleVisibility = .hidden; panel.titlebarAppearsTransparent = true
        panel.standardWindowButton(.closeButton)?.isHidden = true; panel.standardWindowButton(.miniaturizeButton)?.isHidden = true; panel.standardWindowButton(.zoomButton)?.isHidden = true
        panel.level = .floating; panel.hidesOnDeactivate = false; panel.isFloatingPanel = true; panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]; panel.isReleasedWhenClosed = false; panel.isMovableByWindowBackground = true
        panel.contentMinSize = NSSize(width: 340, height: 400); panel.contentMaxSize = NSSize(width: 750, height: 1100)
        panel.contentView = NSHostingView(rootView: PocketView(store: store))
        let w = defaults.double(forKey: "panelWidth"), h = defaults.double(forKey: "panelHeight")
        if w >= 340 && h >= 400 { panel.setContentSize(NSSize(width: min(w,750), height: min(h,1100))) }
        panel.delegate = self
        quickCopyController?.stop()
        quickCopyController = QuickCopyController(store: store, anchor: bubble, pasteboard: pasteboard)
        quickCopyController?.onConfigure = { [weak self] in self?.openSettings() }
        quickCopyController?.onLayoutChanged = { [weak self] in
            guard let self = self, self.panel.isVisible else { return }
            self.positionPanel()
        }
    }
    func configureMenu() {
        installEditingMenu()
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "square.on.square", accessibilityDescription: "Apply Pocket")
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Show / hide panel", action: #selector(togglePanel), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Recover floating button", action: #selector(recoverBubble), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Company research…", action: #selector(openCompanyResearch), keyEquivalent: ""))
        let summary=questionSummaryMenuItem();menu.addItem(summary)
        menu.addItem(NSMenuItem(title: "Settings & backups…", action: #selector(openSettings), keyEquivalent: ""))
        menu.addItem(.separator()); menu.addItem(NSMenuItem(title: "Quit Apply Pocket", action: #selector(quitApp), keyEquivalent: "q"))
        for item in menu.items { item.target = self }; status.menu = menu
    }
    func registerShortcut() {
        if let key = hotKey { UnregisterEventHotKey(key); hotKey = nil }
        if store.anyShortcutRecording { return }
        if eventHandler == nil {
            let events = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)), EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
            let result = events.withUnsafeBufferPointer { buffer in
                InstallEventHandler(GetApplicationEventTarget(), { _, event, pointer in
                    guard let pointer = pointer, let event = event else { return OSStatus(eventNotHandledErr) }
                    let delegate = Unmanaged<AppDelegate>.fromOpaque(pointer).takeUnretainedValue()
                    var identifier = EventHotKeyID()
                    let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &identifier)
                    guard status == noErr, identifier.signature == 0x4150504B else { return OSStatus(eventNotHandledErr) }
                    delegate.handleApplicationHotKey(identifier.id, kind: GetEventKind(event))
                    return noErr
                }, buffer.count, buffer.baseAddress, Unmanaged.passUnretained(self).toOpaque(), &eventHandler)
            }
            if result != noErr { store.shortcutNote = "Could not install shortcut handler (\(result))."; return }
        }
        let options: [(UInt32, UInt32)] = [(UInt32(kVK_ANSI_J), UInt32(controlKey | optionKey)), (UInt32(kVK_ANSI_9), UInt32(cmdKey | shiftKey)), (UInt32(kVK_Space), UInt32(controlKey | optionKey))]
        let choice = options[min(max(store.shortcutIndex, 0), options.count-1)]
        let result = RegisterEventHotKey(choice.0, choice.1, EventHotKeyID(signature: 0x4150504B, id: 1), GetApplicationEventTarget(), 0, &hotKey)
        store.shortcutNote = result == noErr ? "Works while you use another app. Escape collapses the panel." : "This shortcut is unavailable (\(result)). Choose another option."
    }
    @objc func togglePanel() {
        if panel.isVisible { store.editLocked = true; store.reordering = false; store.lockVault(); panel.orderOut(nil) }
        else { positionPanel(); panel.orderFrontRegardless(); panel.makeKey(); NotificationCenter.default.post(name: Notification.Name("PocketSearch"), object: nil) }
    }
    func positionPanel() {
        let screen = NSScreen.screens.first(where: { $0.visibleFrame.intersects(bubble.frame) }) ?? NSScreen.main
        guard let bounds = screen?.visibleFrame else { return }
        let usable = bounds.insetBy(dx:10,dy:10)
        var anchor = bubble.frame
        if let quick = quickCopyController?.panel, quick.isVisible { anchor = anchor.union(quick.frame) }
        var size = panel.frame.size
        size.width = min(size.width,usable.width); size.height = min(size.height,usable.height)
        let leftSpace = max(0,anchor.minX-10-usable.minX)
        let rightSpace = max(0,usable.maxX-anchor.maxX-10)
        let useLeft = leftSpace >= size.width || (rightSpace < size.width && leftSpace >= rightSpace)
        // Use the other side before shrinking; preserve the compact minimum whenever space allows.
        size.width = min(size.width,max(1,useLeft ? leftSpace : rightSpace))
        let x = useLeft ? anchor.minX-size.width-10 : anchor.maxX+10
        let origin = NSPoint(x:min(max(x,usable.minX),usable.maxX-size.width),y:min(max(bubble.frame.maxY-size.height,usable.minY),usable.maxY-size.height))
        let frame = NSRect(origin:origin,size:size)
        if panel.frame != frame { panel.setFrame(frame,display:true) }
    }
    func clampBubble() {
        let screens = NSScreen.screens
        let screen = screens.first(where: { $0.visibleFrame.intersects(bubble.frame) }) ?? NSScreen.main
        guard let frame = screen?.visibleFrame else { return }
        bubble.setFrameOrigin(NSPoint(x: min(max(bubble.frame.minX, frame.minX+4),frame.maxX-60), y: min(max(bubble.frame.minY,frame.minY+4),frame.maxY-60)))
    }
    func saveBubblePosition() {
        clampBubble()
        if !selfTest { defaults.set(bubble.frame.minX, forKey: "bubbleX"); defaults.set(bubble.frame.minY, forKey: "bubbleY") }
        if panel.isVisible { positionPanel() }
    }
    @objc func screenChanged() { textWheel?.end(); saveBubblePosition(); quickCopyController?.refresh(); companyResearchController?.reposition();questionSummaryController?.reposition() }
    @objc func recoverBubble() { if let frame = NSScreen.main?.visibleFrame { bubble.setFrameOrigin(NSPoint(x: frame.maxX-82,y:frame.midY)); saveBubblePosition(); bubble.orderFrontRegardless(); quickCopyController?.refresh() } }
    func floatingButtonContextMenu() -> NSMenu {
        let menu = NSMenu(); menu.autoenablesItems = false
        if store.quickCopy.enabled {
            let links = NSMenuItem(title:store.quickCopy.collapsed ? "Expand links" : "Collapse links",action:#selector(toggleQuickCopyCollapsed),keyEquivalent:"")
            links.target = self; links.isEnabled = store.quickCopyAvailable
            menu.addItem(links); menu.addItem(.separator())
        }
        let research = NSMenuItem(title:"Company research…",action:#selector(openCompanyResearch),keyEquivalent:"")
        research.target = self; research.isEnabled = !store.anyShortcutRecording
        menu.addItem(research); menu.addItem(.separator())
        menu.addItem(questionSummaryMenuItem());menu.addItem(.separator())
        let hide = NSMenuItem(title:"Hide floating button",action:#selector(hideFloatingControls),keyEquivalent:"")
        hide.target = self; hide.toolTip = "Restore it from the Apply Pocket menu-bar icon → Recover floating button."
        menu.addItem(hide)
        let quit = NSMenuItem(title:"Quit Apply Pocket",action:#selector(quitApp),keyEquivalent:"")
        quit.target = self; menu.addItem(quit)
        return menu
    }
    @objc func toggleQuickCopyCollapsed() { quickCopyController?.toggleCollapsed() }
    @objc func hideFloatingControls() {
        questionSummaryController?.hide()
        companyResearchController?.hide()
        store.editLocked = true; store.reordering = false; store.lockVault()
        // Do not silently hide an unlocked encrypted library when saving/locking failed.
        if store.vaultEnabled && !store.vaultLocked && !store.authBusy && !store.lockAfterAuth {
            positionPanel(); panel.orderFrontRegardless(); panel.makeKey(); return
        }
        textWheel?.end(); panel.orderOut(nil); bubble.orderOut(nil); quickCopyController?.refresh()
    }
    @objc func openSettings() { if !store.vaultLocked { store.settings = true }; if !panel.isVisible { togglePanel() } }
    @objc func quitApp() { NSApp.terminate(nil) }
    func windowDidResize(_ notification: Notification) {
        if panel.isVisible { positionPanel() }
        guard !selfTest else { return }
        defaults.set(panel.frame.width, forKey: "panelWidth"); defaults.set(panel.frame.height, forKey: "panelHeight")
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { if !panel.isVisible { togglePanel() }; return true }
    func applicationWillTerminate(_ notification: Notification) { questionSummaryController?.stop(); companyResearchController?.stop(); if !selfTest { store?.persist(); store?.clearOwnedClipboard() }; unregisterFieldShortcuts(); quickCopyController?.stop(); securityTimer?.invalidate(); if let monitor = activityMonitor { NSEvent.removeMonitor(monitor) }; if let key = hotKey { UnregisterEventHotKey(key) }; if let key = wheelHotKey { UnregisterEventHotKey(key) }; textWheel?.end(); if let handler = eventHandler { RemoveEventHandler(handler) } }

    func runSelfTest() {
        var count = 0
        func check(_ condition: @autoclosure () -> Bool, _ name: String) { if !condition() { print("FAIL: \(name)"); exit(1) }; count += 1; print("PASS: \(name)") }
        let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["APPLYPOCKET_TEST_ROOT"] ?? NSHomeDirectory()+"/Library/Caches/Apply Pocket Tests").appendingPathComponent("applypocket-selftest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        do {
            let preferenceSuite = "local.applypocket.selftest.\(UUID())"
            let fixturePreferences = UserDefaults(suiteName: preferenceSuite)!
            defer { fixturePreferences.removePersistentDomain(forName: preferenceSuite) }
            store = PocketStore(fileURL: root.appendingPathComponent("entries.json"), preferences: fixturePreferences)
            store.editLocked = false
            check(store.document.commonValues.allSatisfy { $0.value.isEmpty }, "new common values are blank")
            store.addCard()
            let id = store.document.cards[0].id
            store.document.cards[0].question = "Test question"
            store.document.cards[0].answer = "Paragraph one\n\nParagraph two\nLine three"
            store.document.cards[0].tags = "analysis"
            let pasteboard = NSPasteboard.withUniqueName()
            defer { pasteboard.releaseGlobally() }
            store.copy(store.document.cards[0].copyText(.answer), pasteboard: pasteboard)
            check(pasteboard.string(forType: .string) == "Paragraph one\n\nParagraph two\nLine three", "real clipboard preserves paragraphs")
            check(store.toast == "Copied", "nonmodal copy confirmation")
            check(NSPasteboard.general.name != pasteboard.name, "self-test leaves user clipboard untouched")
            let reopened = PocketStore(fileURL: store.fileURL)
            check(reopened.document == store.document, "auto-save survives reopening")
            store.document.duplicateCard(id: id)
            check(store.document.cards.count == 2, "duplicate through observable store")
            store.document.moveCard(id: id, offset: 1)
            check(store.document.cards.last?.id == id, "reorder through observable store")
            store.document.deleteCard(id: id)
            check(store.document.cards.count == 1, "delete through observable store")
            configureWindows(pasteboard: pasteboard)
            store.toggle = { [weak self] in self?.togglePanel() }
            check(bubble.level == .floating && panel.level == .floating, "both native windows float")
            check(panel.styleMask.contains(.nonactivatingPanel), "panel does not activate application")
            check(panel.styleMask.contains(.resizable), "panel is resizable")
            check(bubble.collectionBehavior.contains(.canJoinAllSpaces), "bubble available on all Spaces")
            togglePanel(); check(panel.isVisible, "toggle opens panel")
            check(!panel.hidesOnDeactivate && !bubble.hidesOnDeactivate, "windows stay visible when browser is active")
            panel.resignKey()
            check(panel.isVisible, "losing keyboard focus does not collapse panel")
            if let snapshotPath = ProcessInfo.processInfo.environment["APPLYPOCKET_SNAPSHOT_DIR"] {
                try FileManager.default.createDirectory(atPath: snapshotPath, withIntermediateDirectories: true)
                for (name, section, settings) in [("Values", 0, false), ("Answers", 1, false), ("QuickReplies", 2, false), ("Settings", 0, true)] {
                    store.section = section; store.settings = settings
                    RunLoop.current.run(until: Date().addingTimeInterval(0.15))
                    panel.contentView?.layoutSubtreeIfNeeded()
                    if let content = panel.contentView, let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds) {
                        content.cacheDisplay(in: content.bounds, to: bitmap)
                        if let png = bitmap.representation(using: .png, properties: [:]) { try png.write(to: URL(fileURLWithPath: snapshotPath).appendingPathComponent(name+".png")) }
                    }
                }
            }
            togglePanel(); check(!panel.isVisible, "toggle collapses panel")
            let bad = root.appendingPathComponent("bad.json")
            try Data("not JSON".utf8).write(to: bad)
            let damagedStore = PocketStore(fileURL: bad)
            check(damagedStore.loadBlocked, "damaged library disables autosave")
            damagedStore.document = .blank
            let damagedContents = try String(contentsOf: bad, encoding: .utf8)
            check(damagedContents == "not JSON", "damaged library is not overwritten")
            panel.orderOut(nil); bubble.orderOut(nil)
            let featureChecks = try runFeatureIntegrationChecks()
            print("PASS: \(featureChecks) edit-lock, paste and reorder integration checks")
            _ = runPasteIntegrationChecks()
            print("PASS: \(runWheelModelChecks()) wheel model checks")
            print("PASS: \(try runWheelIntegrationChecks()) native wheel integration checks")
            print("PASS: \(try runQuickCopyIntegrationChecks()) floating quick-copy integration checks")
            print("PASS: \(try runBubbleMenuIntegrationChecks()) floating-button menu integration checks")
            print("PASS: \(try runFieldShortcutIntegrationChecks()) field-shortcut integration checks")
            print("PASS: \(try runDockIntegrationChecks()) Dock integration checks")
            print("PASS: \(try runCompanyResearchIntegrationChecks()) company-research integration checks")
            print("PASS: \(try runDirectCompanyLookupChecks()) direct-company lookup checks")
            print("PASS: \(try runCompanyLookupTransportChecks()) source-lookup transport checks")
            print("PASS: \(try runResearchActionsIntegrationChecks()) research-action integration checks")
            print("PASS: \(try runQuestionSummaryIntegrationChecks()) question-summary integration checks")
            print("PASS: \(try runSummaryActionsIntegrationChecks()) summary-action integration checks")
            print("PASS: \(try runAutomaticQuestionSummaryChecks()) automatic-highlight topic checks")
            let modalChecks = try runModalSecurityIntegrationChecks()
            print("PASS: \(modalChecks) modal security integration checks")
            let vaultChecks = try runVaultIntegrationChecks()
            print("PASS: \(vaultChecks) encrypted store integration checks")
            print("PASS: \(count) native app integration checks")
            exit(0)
        } catch { print("FAIL: \(error)"); exit(1) }
    }
}

@main
struct PocketApplication {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
