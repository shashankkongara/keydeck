import AppKit
import SwiftUI

/// Colors, text styles and buttons shared by the main window.
enum Theme {
    static let ink = Color(hex: 0x0C0E16)
    static let panel = Color(hex: 0x151823)
    static let good = Color(hex: 0x74E3B5)
    static let warn = Color(hex: 0xFFC871)
    static let bad = Color(hex: 0xFF9A90)
    static let dim = Color.white.opacity(0.68)
    static let accent = LinearGradient(colors: [.white, Color(hex: 0xD9DEEA)], startPoint: .top, endPoint: .bottom)

    static func title(_ size: CGFloat) -> Font { .system(size: size, weight: .bold, design: .rounded) }
    static func mono(_ size: CGFloat) -> Font { .system(size: size, design: .monospaced) }

    /// Dark or white, whichever reads better on `c`.
    static func text(on c: Color) -> Color {
        guard let n = NSColor(c).usingColorSpace(.sRGB) else { return .white }
        func lin(_ v: CGFloat) -> CGFloat { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        let l = 0.2126 * lin(n.redComponent) + 0.7152 * lin(n.greenComponent) + 0.0722 * lin(n.blueComponent)
        return l > 0.2 ? ink : .white
    }

    static func ago(_ date: Date, _ now: Date) -> String {
        let d = date.sane
        if now.timeIntervalSince(d) < 60 { return "just now" }
        return relative.localizedString(for: d, relativeTo: now)
    }
    private static let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter(); f.unitsStyle = .full; f.dateTimeStyle = .numeric; return f
    }()

    static func age(_ date: Date, _ now: Date) -> String {
        let d = date.sane
        let days = max(0, Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: d), to: Calendar.current.startOfDay(for: now)).day ?? 0)
        return days == 0 ? "New today" : days == 1 ? "1 day old" : "\(days) days old"
    }
}

enum KeyName {
    /// The exact name that typed text is saved under, the same in every theme. Show it before saving.
    /// One plain lowercase word becomes WEATHER_API_KEY. Any other valid name stays as typed, and the rest is tidied.
    /// After an "=" comes a value, so that part is never used.
    static func forSaving(_ typed: String) -> String {
        let t = String(typed.prefix { $0 != "=" }).trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty, t.utf8.allSatisfy({ (97...122).contains($0) }) { return t.uppercased() + "_API_KEY" }
        return normalize(t)
    }

    /// A name that already works, like DB__PASSWORD or myOpenaiKey, stays exactly as it is.
    /// Others are tidied: "Stripe api-key" becomes "STRIPE_API_KEY". Empty when nothing usable is left.
    static func normalize(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if KeyFile.validName(trimmed), trimmed.contains(where: { $0 != "_" }) { return trimmed }
        var out = ""
        for u in raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased().unicodeScalars {
            if u.isASCII, CharacterSet.alphanumerics.contains(u) { out.unicodeScalars.append(u) }
            else if !out.hasSuffix("_") { out += "_" }
        }
        while out.hasSuffix("_") { out.removeLast() }
        if out.allSatisfy({ $0 == "_" }) { return "" }
        return out.first!.isNumber ? "_" + out : out
    }
}

/// The main action. `tint` colors it for one service.
struct Pill: ButtonStyle {
    var tint: Color? = nil
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, tint: tint) }

    private struct Face: View {
        let configuration: Configuration
        let tint: Color?
        @ObservedObject private var prefs = Prefs.shared
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            configuration.label.font(prefs.font(.label, prefs.scaled(13), .semibold) ?? .system(size: prefs.scaled(13), weight: .semibold)).lineLimit(1)
                .foregroundStyle(tint.map(Theme.text(on:)) ?? Theme.ink)
                .padding(.horizontal, 15).frame(height: 34)
                .background(Capsule().fill(tint.map { AnyShapeStyle($0.gradient) } ?? AnyShapeStyle(Theme.accent)))
                .contentShape(Capsule())
                .opacity(!enabled ? 0.4 : configuration.isPressed ? 0.75 : 1)
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(.snappy(duration: 0.15), value: configuration.isPressed)
        }
    }
}

/// A quiet secondary button on glass.
struct Glass: ButtonStyle {
    var height: CGFloat = 34
    var padding: CGFloat = 13
    var tint: Color = .white
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, height: height, padding: padding, tint: tint) }

    private struct Face: View {
        let configuration: Configuration
        let height, padding: CGFloat
        let tint: Color
        @State private var hover = false
        @ObservedObject private var prefs = Prefs.shared
        var body: some View {
            configuration.label.font(prefs.font(.label, prefs.scaled(13), .medium) ?? .system(size: prefs.scaled(13), weight: .medium)).lineLimit(1).foregroundStyle(tint)
                .padding(.horizontal, padding).frame(minWidth: height).frame(height: height)
                .background(Capsule().fill(Theme.ink.opacity(0.55)))
                .background(Capsule().fill(tint.opacity(configuration.isPressed ? 0.3 : hover ? 0.2 : 0)))
                .overlay(Capsule().strokeBorder(tint.opacity(hover ? 0.42 : 0.18)))
                .contentShape(Capsule())
                .onHover { hover = $0 }
                .animation(.easeOut(duration: 0.12), value: hover)
        }
    }
}

/// A keyboard key, drawn small.
struct KeyCap: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundStyle(.white.opacity(0.85)).lineLimit(1).fixedSize()
            .padding(.horizontal, 6).frame(minWidth: 20, minHeight: 19)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(.white.opacity(0.13)))
    }
}
