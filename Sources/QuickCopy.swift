import AppKit
import SwiftUI
import Combine

final class QuickCopyState: ObservableObject {
    @Published var copiedID: String?
}

final class QuickCopyPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class QuickCopyHostingView: NSHostingView<QuickCopyListView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class QuickCopyController {
    let panel: QuickCopyPanel
    let state = QuickCopyState()
    private let store: PocketStore
    private weak var anchor: NSWindow?
    private let pasteboard: NSPasteboard
    private var subscriptions = Set<AnyCancellable>()
    private var pendingRefresh: DispatchWorkItem?
    private var confirmation: DispatchWorkItem?
    private var confirmationToken: UUID?
    private var stopped = false
    var onConfigure: (() -> Void)?
    var onLayoutChanged: (() -> Void)?

    init(store: PocketStore, anchor: NSWindow, pasteboard: NSPasteboard = .general) {
        self.store = store; self.anchor = anchor; self.pasteboard = pasteboard
        panel = QuickCopyPanel(contentRect: NSRect(x:0,y:0,width:QuickCopyLayout.width,height:48), styleMask:[.borderless,.nonactivatingPanel], backing:.buffered, defer:false)
        panel.level = .floating; panel.hidesOnDeactivate = false
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true
        panel.isReleasedWhenClosed = false; panel.isMovable = false
        panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]
        panel.contentView = QuickCopyHostingView(rootView: QuickCopyListView(store:store,state:state,copy:{ [weak self] id in
            self?.copyEntry(id:id)
        },configure:{ [weak self] in
            guard let self = self, self.store.quickCopy.enabled, self.store.quickCopyAvailable else { return }
            self.onConfigure?()
        },toggleCollapsed:{ [weak self] in self?.toggleCollapsed() }))
        // objectWillChange precedes mutations; defer ordinary layout until values have changed.
        store.objectWillChange.sink { [weak self] _ in self?.scheduleRefresh() }.store(in:&subscriptions)
        // Sensitive transitions hide synchronously, before the next SwiftUI render/layout turn.
        Publishers.CombineLatest3(store.$vaultLocked,store.$authBusy,store.$loadBlocked).sink { [weak self] locked,busy,blocked in
            if locked || busy || blocked { self?.hide() } else { self?.scheduleRefresh() }
        }.store(in:&subscriptions)
        NotificationCenter.default.publisher(for:NSWindow.didMoveNotification,object:anchor).sink { [weak self] _ in self?.refresh() }.store(in:&subscriptions)
        NotificationCenter.default.publisher(for:NSWindow.willCloseNotification,object:anchor).sink { [weak self] _ in self?.hide() }.store(in:&subscriptions)
        refresh()
    }
    private func scheduleRefresh() {
        pendingRefresh?.cancel()
        let task = DispatchWorkItem { [weak self] in self?.refresh() }
        pendingRefresh = task; DispatchQueue.main.async(execute:task)
    }
    func refresh() {
        guard !stopped, store.quickCopy.enabled, store.quickCopyAvailable,
              let anchor = anchor, anchor.isVisible else { hide(); return }
        let screen = NSScreen.screens.first { $0.visibleFrame.contains(NSPoint(x:anchor.frame.midX,y:anchor.frame.midY)) }
            ?? NSScreen.screens.first { $0.visibleFrame.intersects(anchor.frame) } ?? NSScreen.main
        guard let screen = screen else { hide(); return }
        let entries = store.pinnedQuickCopyEntries
        if let id = state.copiedID, !entries.contains(where: { $0.id == id }) { state.copiedID = nil }
        let frame = QuickCopyLayout.frame(anchor:anchor.frame,visibleFrame:screen.visibleFrame,itemCount:entries.count,collapsed:store.quickCopy.collapsed)
        let changed = panel.frame != frame || !panel.isVisible
        if panel.frame != frame { panel.setFrame(frame,display:true) }
        if !panel.isVisible { panel.orderFrontRegardless() }
        if changed { onLayoutChanged?() }
    }
    @discardableResult
    func copyEntry(id:String) -> Bool {
        guard !stopped, !store.quickCopy.collapsed, panel.isVisible, anchor?.isVisible == true,
              store.copyQuickCopyItem(id:id,pasteboard:pasteboard) else { return false }
        confirmation?.cancel()
        let token = UUID(); confirmationToken = token; state.copiedID = id
        let task = DispatchWorkItem { [weak self] in
            guard let self = self, self.confirmationToken == token else { return }
            self.state.copiedID = nil; self.confirmationToken = nil
        }
        confirmation = task; DispatchQueue.main.asyncAfter(deadline:.now()+1.3,execute:task)
        return true
    }
    func toggleCollapsed() {
        guard !stopped, panel.isVisible, anchor?.isVisible == true, store.quickCopy.enabled, store.quickCopyAvailable else { return }
        confirmation?.cancel(); confirmationToken = nil; state.copiedID = nil
        store.quickCopy.collapsed.toggle()
        store.lastActivity = Date()
        refresh()
    }
    private func hide() {
        let wasVisible = panel.isVisible
        if wasVisible { panel.orderOut(nil) }
        confirmation?.cancel(); confirmationToken = nil; state.copiedID = nil
        if wasVisible { onLayoutChanged?() }
    }
    func stop() {
        stopped = true; pendingRefresh?.cancel(); subscriptions.removeAll(); hide()
    }
    deinit { pendingRefresh?.cancel(); confirmation?.cancel(); panel.orderOut(nil) }
}

struct QuickCopyListView: View {
    @ObservedObject var store: PocketStore
    @ObservedObject var state: QuickCopyState
    let copy: (String) -> Void
    let configure: () -> Void
    let toggleCollapsed: () -> Void

    var body: some View {
        VStack(spacing:QuickCopyLayout.spacing) {
            if store.quickCopy.enabled && store.quickCopyAvailable {
                Button(action:toggleCollapsed) {
                    Image(systemName:store.quickCopy.collapsed ? "chevron.down" : "chevron.up")
                        .font(.system(size:11,weight:.semibold)).foregroundStyle(PocketTheme.accent)
                        .frame(maxWidth:.infinity,minHeight:QuickCopyLayout.headerHeight,maxHeight:QuickCopyLayout.headerHeight)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .help(store.quickCopy.collapsed ? "Expand quick-copy links" : "Collapse quick-copy links")
                    .accessibilityLabel(store.quickCopy.collapsed ? "Expand quick-copy links" : "Collapse quick-copy links")
                    .accessibilityIdentifier("quickCopy-toggle")
                if !store.quickCopy.collapsed {
                    if store.pinnedQuickCopyEntries.isEmpty {
                        Button(action:configure) {
                            Label("Choose buttons…",systemImage:"pin").frame(maxWidth:.infinity,minHeight:QuickCopyLayout.rowHeight)
                        }.buttonStyle(QuickCopyListButtonStyle())
                    } else {
                        ScrollView(.vertical) {
                            LazyVStack(spacing:QuickCopyLayout.spacing) {
                                ForEach(store.pinnedQuickCopyEntries) { entry in
                                    Button { [id=entry.id] in copy(id) } label: {
                                        HStack(spacing:6) {
                                            Text(state.copiedID == entry.id ? "Copied" : entry.title).lineLimit(1).truncationMode(.tail)
                                            Spacer(minLength:0)
                                            if state.copiedID == entry.id { Image(systemName:"checkmark").font(.system(size:10)) }
                                        }.padding(.horizontal,9).frame(maxWidth:.infinity,minHeight:QuickCopyLayout.rowHeight,maxHeight:QuickCopyLayout.rowHeight)
                                    }.buttonStyle(QuickCopyListButtonStyle())
                                        .disabled(entry.payload.isEmpty)
                                        .help(entry.title + (entry.payload.isEmpty ? " · Enter a value in the library first" : " · Click to copy"))
                                        .accessibilityLabel(state.copiedID == entry.id ? "Copied \(entry.title)" : "Copy \(entry.title)")
                                        .accessibilityIdentifier("quickCopy-\(entry.id)")
                                }
                            }
                        }
                    }
                }
            }
        }.padding(store.quickCopy.collapsed ? QuickCopyLayout.compactPadding : QuickCopyLayout.padding).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
            .background(Color(nsColor:.windowBackgroundColor).opacity(0.98),in:RoundedRectangle(cornerRadius:store.quickCopy.collapsed ? 6 : 9))
            .overlay(RoundedRectangle(cornerRadius:store.quickCopy.collapsed ? 6 : 9).stroke(Color.primary.opacity(0.12),lineWidth:1))
    }
}

struct QuickCopyListButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration:Configuration) -> some View {
        configuration.label.font(.system(size:11,weight:.medium))
            .foregroundStyle(isEnabled ? Color.primary : Color.secondary)
            .background(configuration.isPressed && isEnabled ? PocketTheme.vivid.opacity(0.2) : Color.clear,in:RoundedRectangle(cornerRadius:4))
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : 0.5)
    }
}
