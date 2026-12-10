import AppKit
import SwiftUI
import Combine

final class WheelState: ObservableObject {
    @Published var section: WheelSection?
    @Published var page = 0
    @Published var hoveredID: String?
}

final class WheelPanel: NSPanel {
    var onMouseMotion: ((NSEvent) -> Void)?
    override func sendEvent(_ event: NSEvent) {
        if event.type == .mouseMoved || event.type == .leftMouseDragged || event.type == .rightMouseDragged { onMouseMotion?(event) }
        super.sendEvent(event)
    }
}

final class WheelHostingView: NSHostingView<TextWheelView> {
    var onPointerMoved: ((CGPoint?) -> Void)?
    private var wheelTrackingArea: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area = wheelTrackingArea { removeTrackingArea(area) }
        let area = NSTrackingArea(rect: bounds, options: [.activeAlways,.mouseEnteredAndExited,.mouseMoved,.inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area); wheelTrackingArea = area
    }
    // macOS 27 may not call updateTrackingAreas before the first pointer event; install eagerly.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { updateTrackingAreas() }
    }
    func reportPointer(_ event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        onPointerMoved?(CGPoint(x: point.x,y: isFlipped ? point.y : bounds.height-point.y))
    }
    override func mouseMoved(with event: NSEvent) { reportPointer(event); super.mouseMoved(with: event) }
    override func mouseEntered(with event: NSEvent) { reportPointer(event); super.mouseEntered(with: event) }
    override func mouseExited(with event: NSEvent) { onPointerMoved?(nil); super.mouseExited(with: event) }
}

final class TextWheelController {
    let store: PocketStore
    let state = WheelState()
    let panel: WheelPanel
    private let pasteboard: NSPasteboard
    private var subscriptions = Set<AnyCancellable>()
    private(set) var isHeld = false
    var onOpenLibrary: ((WheelSection?) -> Void)?
    var availableEntries: [WheelEntry] {
        guard !store.vaultLocked, !store.authBusy, let section = state.section else { return [] }
        return WheelCatalog.entries(in: store.document, section: section)
    }
    init(store: PocketStore, pasteboard: NSPasteboard = .general) {
        self.store = store; self.pasteboard = pasteboard
        panel = WheelPanel(contentRect: NSRect(x: 0,y: 0,width: 440,height: 440), styleMask: [.borderless,.nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .popUpMenu; panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true
        panel.hidesOnDeactivate = false; panel.isReleasedWhenClosed = false
        panel.acceptsMouseMovedEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]
        let host = WheelHostingView(rootView: TextWheelView(store: store, state: state, select: { [weak self] section in self?.chooseSection(section) }, copy: { [weak self] id in self?.copyEntry(id: id) }, openLibrary: { [weak self] in
            guard let self = self else { return }; let section = self.state.section; self.dismiss(); self.onOpenLibrary?(section)
        }))
        host.onPointerMoved = { [weak self] point in self?.updatePointer(point) }
        panel.onMouseMotion = { [weak host] event in host?.reportPointer(event) }
        panel.contentView = host
        store.$vaultLocked.sink { [weak self] locked in if locked { self?.dismiss() } }.store(in: &subscriptions)
        store.$authBusy.sink { [weak self] busy in if busy { self?.dismiss() } }.store(in: &subscriptions)
    }
    func begin(at point: NSPoint? = nil) {
        guard !isHeld else { return }
        isHeld = true
        guard !store.authBusy else { return }
        state.section = nil; state.page = 0
        let pointer = point ?? NSEvent.mouseLocation
        let frame = (NSScreen.screens.first { $0.visibleFrame.contains(pointer) } ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0,y: 0,width: 1000,height: 800)
        let size = panel.frame.size
        let origin = NSPoint(x: min(max(pointer.x-size.width/2, frame.minX+4),frame.maxX-size.width-4), y: min(max(pointer.y-size.height/2,frame.minY+4),frame.maxY-size.height-4))
        panel.setFrameOrigin(origin)
        store.lastActivity = Date()
        panel.orderFrontRegardless()
        refreshPointer()
    }
    func refreshPointer() {
        let pointer = NSEvent.mouseLocation
        let local = CGPoint(x: pointer.x-panel.frame.minX,y: panel.frame.maxY-pointer.y)
        updatePointer(local)
    }
    func updatePointer(_ point: CGPoint?) {
        var selected: String?
        if isHeld, panel.isVisible, !store.vaultLocked, !store.authBusy, let point = point {
            let geometry = WheelGeometry(size: panel.frame.size)
            if state.section == nil {
                if let index = geometry.index(at: point,count: WheelSection.allCases.count) { selected = "section-\(WheelSection.allCases[index].rawValue)" }
            } else {
                let entries = WheelCatalog.page(availableEntries,index: state.page)
                if let index = geometry.index(at: point,count: entries.count), !entries[index].payload.isEmpty { selected = entries[index].id }
            }
        }
        if state.hoveredID != selected { state.hoveredID = selected }
    }
    func chooseSection(_ section: WheelSection) {
        guard isHeld, !store.vaultLocked, !store.authBusy else { return }
        state.section = section; state.page = 0; state.hoveredID = nil; store.lastActivity = Date()
        refreshPointer()
    }
    func copyEntry(id: String) {
        guard isHeld, panel.isVisible, !store.vaultLocked, !store.authBusy,
              let entry = availableEntries.first(where: { $0.id == id }), !entry.payload.isEmpty else { return }
        store.copy(entry.payload, pasteboard: pasteboard); store.lastActivity = Date(); dismiss()
    }
    func dismiss() { panel.orderOut(nil); state.section = nil; state.page = 0; state.hoveredID = nil }
    func end() { isHeld = false; dismiss() }
}

struct WheelSector: Shape {
    let start: Double
    let end: Double
    func path(in rect: CGRect) -> Path {
        let geometry = WheelGeometry(size: rect.size)
        let center = CGPoint(x: rect.minX+geometry.center.x,y: rect.minY+geometry.center.y)
        let outside = geometry.outerRadius
        let inside = geometry.innerRadius
        let a = start * .pi/180
        var path = Path()
        path.move(to: CGPoint(x: center.x+inside*cos(a),y: center.y+inside*sin(a)))
        path.addLine(to: CGPoint(x: center.x+outside*cos(a),y: center.y+outside*sin(a)))
        path.addArc(center: center, radius: outside, startAngle: .degrees(start), endAngle: .degrees(end), clockwise: false)
        path.addLine(to: CGPoint(x: center.x+inside*cos(end * .pi/180),y: center.y+inside*sin(end * .pi/180)))
        path.addArc(center: center, radius: inside, startAngle: .degrees(end), endAngle: .degrees(start), clockwise: true)
        path.closeSubpath(); return path
    }
}

struct TextWheelView: View {
    @ObservedObject var store: PocketStore
    @ObservedObject var state: WheelState
    let select: (WheelSection) -> Void
    let copy: (String) -> Void
    let openLibrary: () -> Void
    private let green = PocketTheme.vivid
    var entries: [WheelEntry] {
        guard !store.vaultLocked, !store.authBusy, let section = state.section else { return [] }
        return WheelCatalog.entries(in: store.document, section: section)
    }
    var page: [WheelEntry] { WheelCatalog.page(entries, index: state.page) }
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Circle().fill(Color(nsColor: .windowBackgroundColor).opacity(0.98)).padding(WheelGeometry(size: geometry.size).outerInset)
                if store.vaultLocked || store.authBusy {
                    Circle().stroke(green.opacity(0.12), lineWidth: 1).padding(12)
                    VStack(spacing: 12) {
                        Image(systemName: "lock.shield").font(.system(size: 38)).foregroundStyle(PocketTheme.accent)
                        Text(store.authBusy ? "Verification in progress" : "Your vault is locked").font(.headline)
                        Text("No saved text is shown here.").font(.caption).foregroundStyle(.secondary)
                        Button("Open library to unlock") { openLibrary() }.controlSize(.small).disabled(store.authBusy)
                    }.frame(maxWidth: 250)
                } else if state.section == nil {
                    ForEach(Array(WheelSection.allCases.enumerated()), id: \.element.rawValue) { index, section in
                        sector(index: index, count: 3, id: "section-\(section.rawValue)", geometry: geometry, enabled: true, action: { select(section) }) {
                            VStack(spacing: 10) { Image(systemName: section.symbol).font(.system(size: 25)); Text(section.title).font(.system(size: 14,weight: .semibold)); Text("Choose section").font(.system(size: 9)).opacity(0.65) }
                        }
                    }
                    hub(geometry: geometry)
                } else if entries.isEmpty {
                    VStack(spacing: 13) {
                        Image(systemName: state.section?.symbol ?? "text.bubble").font(.largeTitle).foregroundStyle(PocketTheme.accent)
                        Text("No answers here yet").font(.headline)
                        Text("Add an answer in the main library.").font(.caption).foregroundStyle(.secondary)
                        Button("Open library") { openLibrary() }.controlSize(.small)
                        Button("← Sections") { state.section = nil; state.page = 0 }.buttonStyle(.plain).font(.caption)
                    }
                } else {
                    ForEach(Array(page.enumerated()), id: \.element.id) { index, entry in
                        sector(index: index, count: page.count, id: entry.id, geometry: geometry, enabled: !entry.payload.isEmpty, action: { copy(entry.id) }) {
                            VStack(spacing: 6) {
                                Text(entry.title).font(.system(size: page.count > 4 ? 10 : 12,weight: .semibold)).lineLimit(3)
                                Text(entry.payload.isEmpty ? "Not filled in" : "Click to copy").font(.system(size: 8)).opacity(0.65)
                            }.frame(width: page.count > 4 ? 96 : 120)
                        }.help(entry.payload.isEmpty ? "Enter this value in the main library first" : entry.title+"\n"+String(entry.payload.prefix(240)))
                    }
                    hub(geometry: geometry)
                }
            }.frame(width: geometry.size.width,height: geometry.size.height)
        }.frame(width: 440,height: 440).tint(PocketTheme.accent)
    }
    func sector<Content: View>(index: Int, count: Int, id: String, geometry: GeometryProxy, enabled: Bool, action: @escaping () -> Void, @ViewBuilder label: () -> Content) -> some View {
        let metrics = WheelGeometry(size: geometry.size)
        let angles = metrics.angles(index: index,count: count)
        let start = angles.start, end = angles.end
        let shape = WheelSector(start: start,end: end)
        return Button(action: action) {
            ZStack {
                shape.fill(state.hoveredID == id && enabled ? green : Color(nsColor: .controlBackgroundColor))
                shape.stroke(green.opacity(state.hoveredID == id ? 0.6 : 0.10), lineWidth: 1)
                label().multilineTextAlignment(.center).foregroundStyle(state.hoveredID == id && enabled ? PocketTheme.onVivid : Color.primary.opacity(enabled ? 0.85 : 0.3))
                    .position(metrics.labelPoint(index: index,count: count))
            }.contentShape(shape)
        }.buttonStyle(.plain).disabled(!enabled)
    }
    func hub(geometry: GeometryProxy) -> some View {
        let metrics = WheelGeometry(size: geometry.size)
        return VStack(spacing: 6) {
            if state.section == nil {
                Image(systemName: "square.on.square").font(.system(size: 21)).foregroundStyle(PocketTheme.accent)
                Text("Apply Pocket").font(.system(size: 11,weight: .semibold))
                Text("Keep holding\n\(store.wheelShortcut.displayName)").font(.system(size: 8)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            } else {
                Button("← Sections") { state.section = nil; state.page = 0 }.buttonStyle(.plain).font(.system(size: 8)).foregroundStyle(.secondary)
                Text(state.section?.title ?? "").font(.system(size: 12,weight: .semibold))
                if WheelCatalog.pageCount(for: entries) > 1 {
                    HStack(spacing: 7) {
                        Button { state.page = max(0,state.page-1) } label: { Image(systemName: "chevron.left").frame(width: 20,height: 20) }.disabled(state.page <= 0).accessibilityLabel("Previous wheel page")
                        Text("\(state.page+1)/\(WheelCatalog.pageCount(for: entries))").font(.system(size: 9)).monospacedDigit()
                        Button { state.page = min(WheelCatalog.pageCount(for: entries)-1,state.page+1) } label: { Image(systemName: "chevron.right").frame(width: 20,height: 20) }.disabled(state.page >= WheelCatalog.pageCount(for: entries)-1).accessibilityLabel("Next wheel page")
                    }.buttonStyle(.plain).font(.system(size: 9))
                }
                Text("Release to close").font(.system(size: 7)).foregroundStyle(.secondary)
            }
        }.frame(width: metrics.hubDiameter,height: metrics.hubDiameter).background(Color(nsColor: .windowBackgroundColor), in: Circle()).overlay(Circle().stroke(green.opacity(0.12),lineWidth: 1))
            .position(x: geometry.size.width/2,y: geometry.size.height/2)
    }
}
