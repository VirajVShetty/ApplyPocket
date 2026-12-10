import AppKit

func runDockIntegrationChecks() throws -> Int {
    // Fixtures must never write standard preferences or change process activation policy.
    guard CommandLine.arguments.contains("--self-test") else {
        throw NSError(domain: "DockIntegration", code: 1, userInfo: [NSLocalizedDescriptionKey: "Dock checks require --self-test"])
    }
    let app = AppDelegate()
    var count = 0
    func check(_ condition: @autoclosure () -> Bool, _ name: String) throws {
        guard condition() else { throw NSError(domain: "DockIntegration", code: 2, userInfo: [NSLocalizedDescriptionKey: name]) }
        count += 1; print("PASS: \(name)")
    }
    try check(app.responds(to: NSSelectorFromString("applicationDockMenu:")), "App delegate implements the native Dock menu callback")
    let menu: NSMenu? = (app as NSApplicationDelegate).applicationDockMenu?(NSApp) ?? nil
    let quit = menu?.items.first { $0.title == "Quit Apply Pocket" }
    try check(quit != nil, "Dock menu includes explicit Quit Apply Pocket")
    try check(quit?.action == #selector(AppDelegate.quitApp) && quit?.target === app, "Dock Quit targets existing quitApp without invoking it")
    try check(menu?.items.contains(where: { $0.isSeparatorItem }) == true, "Dock commands separate Quit from library actions")
    try check(menu?.items.contains(where: { $0.title == "Show library" && $0.action == #selector(AppDelegate.showDockLibrary) && $0.target === app }) == true, "Dock menu offers Show library")
    let suite = "local.applypocket.dock-tests.\(UUID())"
    let preferences = UserDefaults(suiteName: suite)!
    let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["APPLYPOCKET_TEST_ROOT"] ?? NSHomeDirectory()+"/.hermes/cache/scratch").appendingPathComponent("dock-tests-\(UUID())")
    defer { preferences.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
    let store = PocketStore(fileURL: root.appendingPathComponent("entries.json"), preferences: preferences)
    app.store = store
    try check(!store.showDockIcon && preferences.object(forKey: "showDockIcon") == nil, "Dock visibility defaults off without writing a preference")
    var policies: [NSApplication.ActivationPolicy] = []
    let originalPolicy = NSApp.activationPolicy()
    let originalKeyWindow = NSApp.keyWindow
    let originalActive = NSApp.isActive
    try check(app.setDockVisibility(true, applyPolicy: { policies.append($0); return true }), "Dock visibility reports successful policy application")
    try check(policies == [.regular] && store.showDockIcon && preferences.bool(forKey: "showDockIcon"), "Show in Dock requests regular policy and persists enabled only after success")
    try check(app.setDockVisibility(false, applyPolicy: { policies.append($0); return true }), "Hide in Dock reports successful policy application")
    try check(policies == [.regular, .accessory] && !store.showDockIcon && !preferences.bool(forKey: "showDockIcon"), "Hide in Dock requests accessory policy and persists disabled")
    try check(NSApp.activationPolicy() == originalPolicy && NSApp.keyWindow === originalKeyWindow && NSApp.isActive == originalActive, "Injected Dock policy tests leave process activation and keyboard focus unchanged")
    let reopened = PocketStore(fileURL: root.appendingPathComponent("reopened.json"), preferences: preferences)
    try check(!reopened.showDockIcon, "disabled Dock preference reloads")
    preferences.set(true, forKey: "showDockIcon")
    let enabled = PocketStore(fileURL: root.appendingPathComponent("enabled.json"), preferences: preferences)
    try check(enabled.showDockIcon, "enabled Dock preference reloads")
    app.store = enabled
    try check(!app.setDockVisibility(false, applyPolicy: { policies.append($0); return false }), "failed Dock policy application reports failure")
    try check(enabled.showDockIcon && preferences.bool(forKey: "showDockIcon"), "failed hide preserves enabled state and persisted preference")
    try check(!enabled.error.isEmpty, "failed Dock policy application surfaces an error")
    enabled.error = ""
    enabled.showDockIcon = false; preferences.set(false, forKey: "showDockIcon")
    try check(!app.setDockVisibility(true, applyPolicy: { policies.append($0); return false }) && !enabled.showDockIcon && !preferences.bool(forKey: "showDockIcon"), "failed show preserves disabled state and persisted preference")
    try check(!enabled.error.isEmpty, "failed show surfaces an error")
    policies.removeAll()
    enabled.showDockIcon = true; preferences.set(true, forKey: "showDockIcon")
    app.configureDockSupport(applyPolicy: { policies.append($0); return true })
    try check(policies == [.regular] && enabled.requestDockVisibility != nil, "Dock configuration applies the stored preference and wires the settings callback")
    let settings = DockSettingsView(store: enabled)
    try check(settings.dockVisibility.wrappedValue, "Show in Dock toggle reads the stored state")
    settings.dockVisibility.wrappedValue = false
    try check(policies == [.regular, .accessory] && !enabled.showDockIcon && !preferences.bool(forKey: "showDockIcon"), "Show in Dock toggle routes changes through the policy callback")
    app.configureDockSupport(applyPolicy: { policies.append($0); return true })
    try check(policies.last == .accessory, "Dock configuration keeps the default accessory policy when disabled")
    weak var releasedDelegate: AppDelegate?
    do {
        let transient = AppDelegate(); transient.store = enabled
        releasedDelegate = transient
        transient.configureDockSupport(applyPolicy: { _ in true })
    }
    try check(releasedDelegate == nil, "Dock callback does not retain the app delegate")
    enabled.requestDockVisibility?(true)
    try check(!enabled.showDockIcon, "stale Dock callback safely does nothing after delegate release")
    return count
}
