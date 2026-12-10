import AppKit
import SwiftUI

struct FieldShortcutRecorder: NSViewRepresentable {
    let store:PocketStore
    let itemID:String
    let title:String
    let shortcut:WheelShortcut?
    let suggestion:WheelShortcut?

    func makeNSView(context:Context) -> ShortcutRecorderButton {
        let button=ShortcutRecorderButton(title:"Record…",target:nil,action:nil)
        button.bezelStyle = .rounded; button.controlSize = .small
        button.font = .systemFont(ofSize:11)
        button.shortcut=shortcut ?? suggestion ?? WheelShortcut.defaultShortcut
        button.target=button; button.action = #selector(ShortcutRecorderButton.startRecording)
        button.onCapture = { candidate in store.requestFieldShortcut?(itemID,candidate) }
        button.onRecording = { active in store.fieldRecordingChanged?(active ? itemID : nil) }
        button.setAccessibilityLabel("Record shortcut for \(title)")
        return button
    }
    func updateNSView(_ view:ShortcutRecorderButton,context:Context) {
        view.isEnabled=context.environment.isEnabled
        view.shortcut=shortcut ?? suggestion ?? WheelShortcut.defaultShortcut
        if !view.recording { view.title=shortcut.map { $0.displayName+" · Change…" } ?? "Record…" }
        view.toolTip="Click, then press your combination. Escape cancels."
    }
}

struct FieldShortcutRow: View {
    @ObservedObject var store:PocketStore
    let itemID:String
    let title:String
    let shortcut:WheelShortcut?
    let suggestion:WheelShortcut?
    var body:some View {
        VStack(alignment:.leading,spacing:7) {
            HStack {
                Text(title).font(.callout.weight(.medium)).lineLimit(2)
                Spacer(minLength:3)
                if shortcut != nil {
                    Button { store.removeFieldShortcut?(itemID) } label: { Image(systemName:"xmark.circle") }
                        .buttonStyle(.plain).help("Remove this field shortcut").accessibilityLabel("Remove shortcut for \(title)").disabled(store.anyShortcutRecording)
                }
            }
            HStack(spacing:8) {
                if shortcut == nil, let suggestion=suggestion {
                    Button("Use \(suggestion.displayName)") { store.requestFieldShortcut?(itemID,suggestion) }
                        .buttonStyle(PocketCopyButtonStyle()).disabled(store.anyShortcutRecording)
                        .help("Assign this suggested combination; nothing is copied yet")
                }
                FieldShortcutRecorder(store:store,itemID:itemID,title:title,shortcut:shortcut,suggestion:suggestion)
                    .frame(width:155,height:27).disabled(store.anyShortcutRecording && store.fieldRecordingID != itemID)
                Spacer(minLength:0)
            }
            if let error=store.fieldShortcutErrors[itemID] { Text(error).font(.caption).foregroundStyle(.red) }
        }.padding(10).frame(maxWidth:.infinity,alignment:.leading)
            .background(Color(nsColor:.controlBackgroundColor),in:RoundedRectangle(cornerRadius:8))
            .overlay(RoundedRectangle(cornerRadius:8).stroke(Color.primary.opacity(0.06)))
    }
}

struct FieldShortcutsView: View {
    @ObservedObject var store:PocketStore
    @PocketState private var choosing=false
    @PocketState private var search=""
    private var entries:[QuickCopyEntry] { store.availableQuickCopyEntries }
    private var candidates:[QuickCopyEntry] {
        let assigned=Set(store.fieldShortcuts.bindings.map(\.itemID))
        return entries.filter { !assigned.contains($0.id) && (search.isEmpty || $0.title.localizedStandardContains(search)) }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            PocketSectionHeader("Field shortcuts")
            Text("Copy a specific field from anywhere. For example, ⌃⌥L can copy LinkedIn. You still paste it yourself.").font(.caption).foregroundStyle(.secondary)
            if store.quickCopyAvailable {
                ForEach(store.fieldShortcuts.bindings) { binding in
                    FieldShortcutRow(store:store,itemID:binding.itemID,title:entries.first(where:{$0.id==binding.itemID})?.title ?? "Unavailable field",shortcut:binding.shortcut,suggestion:nil)
                }
                Button(choosing ? "Done adding shortcuts" : "Add shortcut…") { choosing.toggle(); if !choosing { search="" } }
                    .controlSize(.small).disabled(store.anyShortcutRecording)
                if choosing {
                    TextField("Find LinkedIn, email, a saved answer…",text:$search).textFieldStyle(.roundedBorder)
                        .accessibilityLabel("Search fields for a shortcut").disabled(store.anyShortcutRecording)
                    ForEach(Array(candidates.prefix(8))) { entry in
                        FieldShortcutRow(store:store,itemID:entry.id,title:entry.title,shortcut:nil,suggestion:FieldShortcutSuggestions.suggestion(for:entry))
                    }
                    if candidates.isEmpty { Text("No matching unassigned fields.").font(.caption).foregroundStyle(.secondary) }
                    else if candidates.count>8 { Text("Search to find more fields.").font(.caption).foregroundStyle(.secondary) }
                }
                if !store.fieldShortcutsStatus.isEmpty { Text(store.fieldShortcutsStatus).font(.caption).foregroundStyle(.secondary) }
                Text("Use a suggestion or click Record, then press your keys. Escape cancels. Shortcuts work even when QC is collapsed or hidden; an encrypted vault must be unlocked. Conflicts keep your previous assignment.").font(.caption).foregroundStyle(.secondary)
            } else { Text("Unlock the library to configure field shortcuts.").font(.caption).foregroundStyle(.secondary) }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}
