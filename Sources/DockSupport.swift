import AppKit
import SwiftUI

extension AppDelegate {
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        let library = NSMenuItem(title: "Show library", action: #selector(showDockLibrary), keyEquivalent: "")
        library.target = self; menu.addItem(library)
        let recover = NSMenuItem(title: "Recover floating button", action: #selector(recoverBubble), keyEquivalent: "")
        recover.target = self; menu.addItem(recover)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Apply Pocket", action: #selector(quitApp), keyEquivalent: "")
        quit.target = self; menu.addItem(quit)
        return menu
    }

    func configureDockSupport(applyPolicy: @escaping (NSApplication.ActivationPolicy) -> Bool = { NSApp.setActivationPolicy($0) }) {
        store.requestDockVisibility = { [weak self] visible in
            self?.setDockVisibility(visible, applyPolicy: applyPolicy)
        }
        setDockVisibility(store.showDockIcon, applyPolicy: applyPolicy)
    }

    @discardableResult
    func setDockVisibility(_ visible: Bool, applyPolicy: (NSApplication.ActivationPolicy) -> Bool = { NSApp.setActivationPolicy($0) }) -> Bool {
        guard applyPolicy(visible ? .regular : .accessory) else {
            store.error = "Show in Dock could not be changed. Your previous Dock preference has been kept. Please try again."
            return false
        }
        store.showDockIcon = visible
        store.preferenceDefaults.set(visible, forKey: "showDockIcon")
        return true
    }

    @objc func showDockLibrary() {
        store.settings = false
        if !panel.isVisible { togglePanel() }
    }
}

struct DockSettingsView: View {
    @ObservedObject var store: PocketStore

    var dockVisibility: Binding<Bool> {
        Binding(get: { store.showDockIcon }, set: { store.requestDockVisibility?($0) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PocketSectionHeader("Dock")
            Toggle("Show in Dock", isOn: dockVisibility)
            Text("Right-click Dock icon → Quit Apply Pocket.").font(.caption).foregroundStyle(.secondary)
        }
    }
}
