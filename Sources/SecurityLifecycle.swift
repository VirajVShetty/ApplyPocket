import AppKit

extension AppDelegate {
    func configureSecurityLifecycle() {
        activityMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .scrollWheel]) { [weak self] event in
            // Local events only; this does not monitor typing in other applications.
            if let panel = self?.panel, event.window === panel { self?.store.lastActivity = Date() }
            return event
        }
        securityTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            guard let store = self?.store, store.vaultEnabled, !store.vaultLocked else { return }
            if Date().timeIntervalSince(store.lastActivity) >= 300 { store.lockVault() }
        }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.screensDidSleepNotification] {
            workspace.addObserver(self, selector: #selector(lockForSystemEvent(_:)), name: name, object: nil)
        }
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(lockForSystemEvent(_:)), name: Notification.Name("com.apple.screenIsLocked"), object: nil)
    }
    @objc func lockForSystemEvent(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in self?.questionSummaryController?.hide(); self?.companyResearchController?.hide(); self?.store.flushPendingSave(); self?.store.lockVault() }
    }
}
