// Renders the real views with fake keys. Not part of the app.
import AppKit
import SwiftUI
@main struct Snap {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let dir = URL(fileURLWithPath: CommandLine.arguments[1])
        let f = dir.appendingPathComponent("fake/keys.env")
        try? FileManager.default.removeItem(at: f)
        let k = KeyFile(url: f, notesURL: nil)
        try k.set(name: "INSTAGRAM_ACCESS_TOKEN", value: "EAB" + String(repeating: "x", count: 200))
        try k.set(name: "ANTHROPIC_API_KEY", value: "fake-not-a-key")
        try k.set(name: "GEMINI_API_KEY", value: "AQ." + String(repeating: "y", count: 50))
        try k.set(name: "STRIPE_API_KEY", value: "fake_stripe_value")
        let d = Deck(file: k); d.revealed = "STRIPE_API_KEY"
        shot(DeckView(deck: d), 720, 500, dir.appendingPathComponent("main.png"))
        shot(EditSheet(deck: d, original: nil), 420, 250, dir.appendingPathComponent("add.png"))
    }
    @MainActor static func shot<V: View>(_ v: V, _ w: CGFloat, _ h: CGFloat, _ out: URL) {
        let host = NSHostingView(rootView: v); host.frame = .init(x: 0, y: 0, width: w, height: h)
        let win = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        win.contentView = host; win.appearance = NSAppearance(named: .darkAqua)
        RunLoop.main.run(until: Date().addingTimeInterval(1)); host.layoutSubtreeIfNeeded()
        let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: rep)
        try! rep.representation(using: .png, properties: [:])!.write(to: out)
    }
}
