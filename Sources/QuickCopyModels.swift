import Foundation
import CoreGraphics

enum QuickCopyKind: String, CaseIterable {
    case values, answers, quickReplies

    var title: String {
        switch self {
        case .values: return "Values"
        case .answers: return "Answers"
        case .quickReplies: return "Quick replies"
        }
    }
}

struct QuickCopyEntry: Identifiable, Equatable {
    let id: String
    let title: String
    let payload: String
    let kind: QuickCopyKind
}

struct QuickCopyPreferences: Codable, Equatable {
    var enabled = false
    var pinnedIDs: [String] = []
    var collapsed = false
    static let storageKey = "quickCopyPreferences.v1"
    private enum CodingKeys: String, CodingKey { case enabled, pinnedIDs, collapsed }

    static func load(from defaults: UserDefaults) -> Self {
        guard let data = defaults.data(forKey: storageKey),
              var preferences = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        preferences.pinnedIDs = unique(preferences.pinnedIDs)
        return preferences
    }

    func save(to defaults: UserDefaults) {
        var preferences = self
        preferences.pinnedIDs = Self.unique(pinnedIDs)
        guard let data = try? JSONEncoder().encode(preferences) else { return }
        defaults.set(data, forKey: Self.storageKey)
    }

    mutating func setPinned(_ id: String, _ pinned: Bool) {
        pinnedIDs = Self.unique(pinnedIDs)
        if pinned {
            if !pinnedIDs.contains(id) { pinnedIDs.append(id) }
        } else {
            pinnedIDs.removeAll { $0 == id }
        }
    }

    /// Relative moves clamp to the ends, including extreme Int offsets.
    mutating func move(id: String, offset: Int) {
        pinnedIDs = Self.unique(pinnedIDs)
        guard let index = pinnedIDs.firstIndex(of: id) else { return }
        let target = offset > 0
            ? index + min(offset, pinnedIDs.count - 1 - index)
            : index + max(offset, -index)
        guard index != target else { return }
        pinnedIDs.insert(pinnedIDs.remove(at: index), at: target)
    }

    private static func unique(_ ids: [String]) -> [String] {
        var seen = Set<String>()
        return ids.filter { seen.insert($0).inserted }
    }
}

extension QuickCopyPreferences {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try values.decode(Bool.self, forKey: .enabled)
        pinnedIDs = try values.decode([String].self, forKey: .pinnedIDs)
        // Existing installations do not have this key; never discard their pins on update.
        collapsed = try values.decodeIfPresent(Bool.self, forKey: .collapsed) ?? false
    }
}

enum QuickCopyLayout {
    static let width: CGFloat = 172
    static let rowHeight: CGFloat = 28
    static let headerHeight: CGFloat = 18
    static let compactWidth: CGFloat = 28
    static let compactPadding: CGFloat = 4
    static let spacing: CGFloat = 2
    static let padding: CGFloat = 8
    static let gap: CGFloat = 8
    static let maxHeight: CGFloat = 300

    /// AppKit-style screen coordinates: below has a smaller y coordinate.
    static func frame(anchor: CGRect, visibleFrame: CGRect, itemCount: Int, collapsed: Bool = false) -> CGRect {
        let screen = usable(visibleFrame) ? visibleFrame.standardized
            : CGRect(x: 0, y: 0, width: width + 16, height: maxHeight + 16)
        // Reduce margins only for displays too small to contain even one point.
        let marginX = min(padding, max(0, (screen.width - 1) / 2))
        let marginY = min(padding, max(0, (screen.height - 1) / 2))
        let bounds = screen.insetBy(dx: marginX, dy: marginY)
        let bubble = usable(anchor) ? anchor.standardized
            : CGRect(x: bounds.midX - 28, y: bounds.midY - 28, width: 56, height: 56)
        let rows = CGFloat(max(1, itemCount))
        let header = (collapsed ? compactPadding : padding) * 2 + headerHeight
        let desiredHeight = collapsed ? header : min(maxHeight, header + rows * (rowHeight + spacing))
        let panelWidth = min(collapsed ? compactWidth : width, bounds.width)
        let belowTop = min(bounds.maxY, bubble.minY - gap)
        let aboveBottom = max(bounds.minY, bubble.maxY + gap)
        let belowSpace = max(0, belowTop - bounds.minY)
        let aboveSpace = max(0, bounds.maxY - aboveBottom)
        let minimumUsableHeight = collapsed ? header : header + spacing + rowHeight
        let useAbove = belowSpace < minimumUsableHeight && aboveSpace > belowSpace
        let available = useAbove ? aboveSpace : belowSpace
        // If an offscreen/oversized bubble leaves neither side, stay on screen.
        let panelHeight = min(desiredHeight, available > 0 ? available : bounds.height)
        let x = min(max(bubble.midX - panelWidth / 2, bounds.minX), bounds.maxX - panelWidth)
        let proposedY = useAbove ? aboveBottom : belowTop - panelHeight
        let y = min(max(proposedY, bounds.minY), bounds.maxY - panelHeight)
        return CGRect(x: x, y: y, width: panelWidth, height: panelHeight)
    }

    private static func usable(_ rect: CGRect) -> Bool {
        !rect.isNull && !rect.isInfinite && !rect.isEmpty
            && rect.minX.isFinite && rect.maxX.isFinite
            && rect.minY.isFinite && rect.maxY.isFinite
    }
}

enum QuickCopyCatalog {
    static func entries(in document: PocketDocument) -> [QuickCopyEntry] {
        document.commonValues.map {
            QuickCopyEntry(id: "value:\($0.id.uuidString)", title: $0.label.isEmpty ? "Untitled value" : $0.label, payload: $0.value, kind: .values)
        } + document.cards.map {
            QuickCopyEntry(id: "answer:\($0.id.uuidString)", title: $0.question.isEmpty ? "Untitled answer" : $0.question, payload: $0.answer, kind: .answers)
        } + QuickReplies.values.map {
            QuickCopyEntry(id: "reply:\($0)", title: $0, payload: $0, kind: .quickReplies)
        }
    }

    static func orderedEntries(in document: PocketDocument, pinnedIDs: [String]) -> [QuickCopyEntry] {
        var byID: [String: QuickCopyEntry] = [:]
        for entry in entries(in: document) { byID[entry.id] = entry }
        var seen = Set<String>()
        return pinnedIDs.compactMap { seen.insert($0).inserted ? byID[$0] : nil }
    }
}
