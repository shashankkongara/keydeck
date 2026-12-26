import AppKit
import SwiftUI

/// macOS draws the Touch ID prompt, at a height KeyDeck can't change. Some games and players put their window higher, and
/// then the prompt waits where nobody can see it. So while keydeck asks, a second tiny keydeck watches the prompt, and shows
/// a card above everything on each screen where the prompt can't be seen.
/// The card only tells. It gets no keys, takes no clicks and approves nothing: that stays between the person and macOS.
enum Notice {
    private static let word = "--show-notice"

    struct Window { var owner: String, frame: CGRect, level = 0, alpha = 1.0, mine = false }

    static func isPrompt(_ w: Window) -> Bool { w.owner == "coreautha" && w.alpha > 0 && w.frame.width > 100 && w.frame.height > 100 }

    /// The screens that need the card. `windows` is front to back, and everything is measured from the main screen's top left.
    static func screens(_ screens: [CGRect], windows: [Window]) -> [Int] {
        let i = windows.firstIndex(where: isPrompt)
        guard let i else { return Array(screens.indices) }
        let prompt = windows[i].frame, middle = CGPoint(x: prompt.midX, y: prompt.midY)
        let covered = windows[..<i].contains { w in
            let part = w.frame.intersection(prompt)
            return !w.mine && w.level >= windows[i].level && w.alpha > 0.05 && !part.isNull && part.width * part.height > prompt.width * prompt.height * 0.25
        }
        return screens.indices.filter { covered || !screens[$0].contains(middle) }
    }

    /// Starts the card's program. Call the answer to take the card away. Without it the prompt works as before.
    static func start(_ reason: String) -> () -> Void {
        guard let (tell, pid) = Watcher.copy(word) else { return {} }
        _ = fcntl(tell, F_SETNOSIGPIPE, 1)
        let line = Array((reason + "\n").utf8)
        _ = line.withUnsafeBytes { write(tell, $0.baseAddress!, $0.count) }
        return {
            close(tell); kill(pid, SIGKILL)
            var s: Int32 = 0
            while waitpid(pid, &s, 0) < 0, errno == EINTR {}
        }
    }

    /// Never returns in the copy that shows the card. It ends as soon as the keydeck that started it lets go or is gone.
    static func runIfAsked() {
        guard CommandLine.arguments.dropFirst().elementsEqual([word]) else { return }
        guard let reason = readLine(), !reason.isEmpty else { exit(0) }
        Thread.detachNewThread { while readLine() != nil {}; exit(0) }
        MainActor.assumeIsolated {
            let app = NSApplication.shared
            app.setActivationPolicy(.accessory)
            let cards = Cards(reason), began = Date.now
            Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { _ in
                MainActor.assumeIsolated {
                    let age = Date.now.timeIntervalSince(began)
                    if age > 120 { exit(0) }
                    cards.look(early: age < 1.5)
                }
            }
            app.run()
        }
        exit(0)
    }

    @MainActor private final class Cards {
        private let reason: String
        private var shown: [CGRect: NSPanel] = [:]
        init(_ reason: String) { self.reason = reason }

        /// The prompt needs a moment to appear, so early on, not finding it means nothing.
        func look(early: Bool) {
            let me = Int(getpid()), list = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
            let windows = list.compactMap { w -> Window? in
                guard let b = w[kCGWindowBounds as String] as? NSDictionary, let f = CGRect(dictionaryRepresentation: b) else { return nil }
                return Window(owner: w[kCGWindowOwnerName as String] as? String ?? "", frame: f, level: w[kCGWindowLayer as String] as? Int ?? 0, alpha: w[kCGWindowAlpha as String] as? Double ?? 1, mine: w[kCGWindowOwnerPID as String] as? Int == me)
            }
            if early, !windows.contains(where: Notice.isPrompt) { return }
            let all = NSScreen.screens, top = all.first?.frame.maxY ?? 0
            let need = Notice.screens(all.map { CGRect(x: $0.frame.minX, y: top - $0.frame.maxY, width: $0.frame.width, height: $0.frame.height) }, windows: windows).map { all[$0].frame }
            for (f, p) in shown where !need.contains(f) { p.orderOut(nil); shown[f] = nil }
            for f in need {
                let p = shown[f] ?? panel(on: f)
                shown[f] = p
                p.orderFrontRegardless()
            }
        }

        private func panel(on screen: CGRect) -> NSPanel {
            let view = NSHostingView(rootView: NoticeCard(reason: reason)), size = view.fittingSize
            let p = NSPanel(contentRect: CGRect(x: screen.midX - size.width / 2, y: screen.maxY - size.height - 70, width: size.width, height: size.height),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.contentView = view
            p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false
            p.hidesOnDeactivate = false; p.isReleasedWhenClosed = false
            p.ignoresMouseEvents = true        // a game keeps its clicks
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            p.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()) + 1)      // above windows that shield a whole screen
            return p
        }
    }
}

private struct NoticeCard: View {
    let reason: String
    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: "touchid").font(.system(size: 40)).foregroundStyle(.pink)
            VStack(alignment: .leading, spacing: 6) {
                Text("KeyDeck is waiting for you").font(.headline)
                Text(verbatim: "keydeck is trying to \(reason).").font(.callout).fixedSize(horizontal: false, vertical: true)
                Text("Use Touch ID to allow it. To refuse, or to use your password, leave this screen: the prompt is behind it.")
                    .font(.caption).foregroundStyle(.white.opacity(0.75)).fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(.white)
        .frame(width: 420, alignment: .leading)
        .padding(20)
        .background(Color(white: 0.11), in: RoundedRectangle(cornerRadius: 22))
        .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(.white.opacity(0.25)) }
        .shadow(color: .black.opacity(0.5), radius: 14, y: 6)
        .padding(28)
    }
}
