import AppKit

func installEditingMenu() {
    let main = NSMenu(title: "Main")
    let applicationItem = NSMenuItem(title: "Apply Pocket", action: nil, keyEquivalent: "")
    let application = NSMenu(title: "Apply Pocket")
    application.addItem(NSMenuItem(title: "Quit Apply Pocket", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    applicationItem.submenu = application; main.addItem(applicationItem)
    let editItem = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
    let edit = NSMenu(title: "Edit")
    for (title, selector, key) in [("Undo", "undo:", "z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] {
        let item = NSMenuItem(title: title, action: NSSelectorFromString(selector), keyEquivalent: key)
        item.target = nil; item.keyEquivalentModifierMask = .command; edit.addItem(item)
    }
    let redo = NSMenuItem(title: "Redo", action: NSSelectorFromString("redo:"), keyEquivalent: "z")
    redo.keyEquivalentModifierMask = [.command, .shift]; edit.insertItem(redo, at: 1)
    editItem.submenu = edit; main.addItem(editItem)
    NSApp.mainMenu = main
}
