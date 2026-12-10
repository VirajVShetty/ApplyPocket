import AppKit
import SwiftUI

@main
struct ThemeTestRunner {
    static func main() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let palette = try JSONDecoder().decode([String:String].self, from: Data(contentsOf: root.appendingPathComponent("Assets/BrandPalette.json")))
        var checks = 0
        func check(_ condition: @autoclosure () -> Bool, _ label: String) { guard condition() else { print("FAIL: \(label)"); exit(1) }; checks += 1; print("PASS: \(label)") }
        func hex(_ color: NSColor) -> String {
            let c = color.usingColorSpace(.sRGB)!
            return String(format: "#%02X%02X%02X", Int((c.redComponent*255).rounded()),Int((c.greenComponent*255).rounded()),Int((c.blueComponent*255).rounded()))
        }
        func luminance(_ color: NSColor) -> Double {
            let c = color.usingColorSpace(.sRGB)!
            let channels = [c.redComponent,c.greenComponent,c.blueComponent].map { v -> Double in let d=Double(v); return d <= 0.04045 ? d/12.92 : pow((d+0.055)/1.055,2.4) }
            return zip(channels,[0.2126,0.7152,0.0722]).map(*).reduce(0,+)
        }
        func contrast(_ a:NSColor,_ b:NSColor) -> Double { let x=luminance(a), y=luminance(b); return (max(x,y)+0.05)/(min(x,y)+0.05) }
        check(hex(PocketTheme.vividNS) == palette["vivid"],"native vivid green matches shared brand palette")
        check(hex(PocketTheme.onVividNS) == palette["onVivid"],"selected text and floating glyph match on-green ink")
        check(hex(PocketTheme.accessibleNS) == palette["accessible"],"native text accent matches shared accessible green")
        check(contrast(PocketTheme.onVividNS,PocketTheme.vividNS) >= 4.5,"wheel text on bright green has readable contrast")
        check(contrast(PocketTheme.accessibleNS,.white) >= 4.5,"normal green text on white meets 4.5 contrast")
        check(hex(PocketTheme.accent(for: NSAppearance(named:.aqua)!)) == palette["accessible"],"light native appearance uses readable green text")
        check(hex(PocketTheme.accent(for: NSAppearance(named:.darkAqua)!)) == palette["vivid"],"dark native appearance uses bright green accent")
        check(hex(PocketTheme.headerColor(for: NSAppearance(named:.aqua)!)) == palette["mint"],"native header uses the shared light mint surface")
        check(contrast(.white,PocketTheme.headerColor(for: NSAppearance(named:.darkAqua)!)) >= 4.5,"dark native header preserves readable contrast")
        let icon = NSBitmapImageRep(data: try Data(contentsOf: root.appendingPathComponent("Assets/AppIcon.png")))!
        for (x,y) in [(512,150),(512,600)] {
            let c = icon.colorAt(x:x,y:y)!.usingColorSpace(.sRGB)!
            check(c.greenComponent > c.blueComponent*1.6 && c.greenComponent > c.redComponent*1.7,"icon sample \(x),\(y) is vivid green rather than muted teal")
        }
        let social = NSBitmapImageRep(data: try Data(contentsOf: root.appendingPathComponent("Assets/SocialPreview.png")))!
        // colorAt returns calibrated NSColor wrappers around raw PNG samples; do not color-convert those samples again.
        let p = social.colorAt(x:0,y:0)!
        let sourceHex = String(format:"#%02X%02X%02X",Int((p.redComponent*255).rounded()),Int((p.greenComponent*255).rounded()),Int((p.blueComponent*255).rounded()))
        check(sourceHex == palette["paper"],"website social preview uses the same fresh brand background")
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        func vividPixels(disabled:Bool) -> Int {
            let view = NSHostingView(rootView: Button("Copy") {}.buttonStyle(PocketCopyButtonStyle()).disabled(disabled).frame(width:100,height:40))
            let panel = NSPanel(contentRect:NSRect(x:0,y:0,width:100,height:40),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
            panel.isReleasedWhenClosed=false; panel.contentView=view; panel.orderFrontRegardless()
            RunLoop.main.run(until:Date().addingTimeInterval(0.12))
            view.layoutSubtreeIfNeeded()
            let bitmap = view.bitmapImageRepForCachingDisplay(in:view.bounds)!
            view.cacheDisplay(in:view.bounds,to:bitmap)
            var count=0
            for y in 0..<bitmap.pixelsHigh { for x in 0..<bitmap.pixelsWide {
                if let c=bitmap.colorAt(x:x,y:y), c.greenComponent > 0.5 && c.greenComponent > c.redComponent*2 && c.greenComponent > c.blueComponent*1.4 { count += 1 }
            } }
            panel.close(); return count
        }
        check(vividPixels(disabled:false) > 100,"copy button keeps a vivid green fill in a non-key floating panel")
        check(vividPixels(disabled:true) == 0,"disabled copy buttons do not look like active green actions")
        print("PASS: \(checks) shared theme and icon checks")
    }
}
