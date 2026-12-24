import AppKit
import SwiftUI

extension View {
    /// For every box a key might be typed or pasted into, by plan or by mistake. The system must not offer passwords for it,
    /// check or complete it, or pass its text to Writing Tools.
    func keyField() -> some View {
        textContentType(.oneTimeCode).autocorrectionDisabled().writingToolsBehavior(.disabled).background { QuietTyping().accessibilityHidden(true) }
    }
}

/// SwiftUI can't turn everything off, so this does it on the text view that AppKit lends to whichever box is being edited.
private struct QuietTyping: NSViewRepresentable {
    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ v: Probe, context: Context) {}

    final class Probe: NSView {
        private var watch: NSKeyValueObservation?
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            watch = window?.observe(\.firstResponder, options: [.initial, .new]) { w, _ in
                MainActor.assumeIsolated {
                    Self.quiet(w.firstResponder)
                    DispatchQueue.main.async { [weak w] in Self.quiet(w?.firstResponder) }      // the box finishes setting it up just after
                }
            }
        }
        static func quiet(_ r: NSResponder?) {
            guard let t = r as? NSTextView, t.isFieldEditor else { return }
            t.isContinuousSpellCheckingEnabled = false; t.isGrammarCheckingEnabled = false; t.isAutomaticSpellingCorrectionEnabled = false
            t.isAutomaticQuoteSubstitutionEnabled = false; t.isAutomaticDashSubstitutionEnabled = false; t.isAutomaticTextReplacementEnabled = false
            t.isAutomaticDataDetectionEnabled = false; t.isAutomaticLinkDetectionEnabled = false; t.isAutomaticTextCompletionEnabled = false
            t.smartInsertDeleteEnabled = false; t.inlinePredictionType = .no; t.writingToolsBehavior = .none
        }
    }
}

extension Date {
    /// A damaged file can hold any number. This keeps dates where arithmetic and calendars are safe.
    var sane: Date {
        let t = timeIntervalSinceReferenceDate, now = Date.now.timeIntervalSinceReferenceDate
        return Date(timeIntervalSinceReferenceDate: t.isFinite ? min(max(t, 0), now) : 0)
    }
}

/// Keeps a window's contents out of the state macOS saves to reopen windows later.
struct ForgetsWindow: NSViewRepresentable {
    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ v: Probe, context: Context) { v.apply() }
    final class Probe: NSView {
        private var watch: NSKeyValueObservation?
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            apply()
            watch = window?.observe(\.isRestorable, options: [.new]) { w, _ in if w.isRestorable { w.isRestorable = false } }     // SwiftUI may turn it back on
        }
        func apply() { if let w = window, w.isRestorable { w.isRestorable = false } }
    }
}

/// A key that ended up in a box for names or searches. Those boxes are readable and get saved, so it has to leave at once.
struct PastedKey {
    /// Empty when the key can't be kept, because it runs over several lines.
    let value: String
    let name: String        // from NAME=value, or the usual name for the key's service, or empty
    let named: Bool

    /// nil when the text is an ordinary name.
    static func find(_ text: String) -> PastedKey? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines), pair = t.contains("=")
        guard KeyImport.looksLikeKey(t) || pair else { return nil }
        let found = KeyImport.candidates(from: t)
        if let k = found.first, found.count == 1 || pair { return .init(value: k.value, name: k.name, named: pair && k.name + "=" == t.prefix(k.name.count + 1)) }
        guard KeyImport.looksLikeKey(t) else { return nil }
        let whole = !t.contains(where: \.isWhitespace) && !t.contains("-----")
        return .init(value: whole ? t : "", name: whole ? KeyImport.guessName(t) : "", named: false)
    }

    var note: String { value.isEmpty ? "That key runs over several lines. KeyDeck can't store it, so it was removed." : "That was a key, so it's now in the key box, hidden." }
    static let removed = "That was a key, so it was removed. Type a name instead."
}

extension View {
    /// Watches a readable box for a key. One that's pasted is taken at once. One typed by hand is left alone
    /// until the box loses focus; check `PastedKey.find` on Return and before saving too.
    func catchesKeys(_ text: String, focused: Bool, take: @escaping (PastedKey) -> Void) -> some View {
        onChange(of: text) { old, new in if PastedKey.pasted(old, new), let k = PastedKey.find(new) { take(k) } }
            .onChange(of: focused) { if !focused, let k = PastedKey.find(text) { take(k) } }
    }
}

extension PastedKey {
    /// True when several characters arrived together, which typing never does.
    static func pasted(_ old: String, _ new: String) -> Bool {
        let start = zip(old, new).prefix { $0 == $1 }.count
        let end = zip(old.dropFirst(start).reversed(), new.dropFirst(start).reversed()).prefix { $0 == $1 }.count
        return new.count - start - end > 3
    }
}
