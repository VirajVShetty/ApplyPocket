import SwiftUI

struct QuickCopySettingsView: View {
    @ObservedObject var store: PocketStore
    @PocketState private var search = ""
    private var pinned: [QuickCopyEntry] { store.pinnedQuickCopyEntries }
    private var matching: [QuickCopyEntry] { store.availableQuickCopyEntries.filter { search.isEmpty || $0.title.localizedStandardContains(search) } }

    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            PocketSectionHeader("Floating quick-copy buttons")
            Toggle("Show buttons below the floating button",isOn:$store.quickCopy.enabled).toggleStyle(.switch)
                .accessibilityLabel("Show floating quick-copy buttons")
            Text("Click a title to copy its saved text. Paste it yourself. Your radial shortcut stays available.").font(.caption).foregroundStyle(.secondary)
            if store.quickCopy.enabled {
                if !pinned.isEmpty {
                    Text("Button order").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(Array(pinned.enumerated()),id:\.element.id) { index,entry in
                        HStack(spacing:7) {
                            Text(entry.title).lineLimit(1).font(.subheadline)
                            Spacer(minLength:2)
                            Button { store.moveQuickCopyPin(id:entry.id,offset:-1) } label: { Image(systemName:"arrow.up") }
                                .disabled(index==0).accessibilityLabel("Move \(entry.title) up")
                            Button { store.moveQuickCopyPin(id:entry.id,offset:1) } label: { Image(systemName:"arrow.down") }
                                .disabled(index==pinned.count-1).accessibilityLabel("Move \(entry.title) down")
                            Button { store.setQuickCopyPinned(entry.id,false) } label: { Image(systemName:"xmark") }
                                .accessibilityLabel("Unpin \(entry.title)")
                        }.controlSize(.small)
                    }
                }
                Divider()
                TextField("Find a value, answer, or quick reply",text:$search).textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Search items to pin")
                Text("Choose buttons").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(QuickCopyKind.allCases,id:\.rawValue) { kind in
                    let entries = matching.filter { $0.kind == kind }
                    if !entries.isEmpty {
                        Text(kind.title).font(.subheadline.weight(.semibold)).foregroundStyle(PocketTheme.accent)
                        ForEach(entries) { entry in
                            HStack(alignment:.firstTextBaseline,spacing:5) {
                                Toggle(isOn:Binding(get:{ store.quickCopy.pinnedIDs.contains(entry.id) },set:{ store.setQuickCopyPinned(entry.id,$0) })) {
                                    Text(entry.title).lineLimit(2).font(.subheadline)
                                }.toggleStyle(.checkbox).accessibilityLabel("Pin \(entry.title)")
                                if entry.payload.isEmpty { Text("Empty").font(.caption).foregroundStyle(.secondary) }
                            }
                        }
                    }
                }
                if matching.isEmpty { Text("No matching items.").font(.caption).foregroundStyle(.secondary) }
                Text("Edit the text in your library. Click the Quick copy header to expand or collapse links. Right-click the floating button to hide it. Empty items cannot be copied. The list follows the floating button and hides while your vault is locked; near the bottom of the screen it appears above the button.").font(.system(size:10)).foregroundStyle(.secondary)
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}
