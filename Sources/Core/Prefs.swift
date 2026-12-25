import AppKit
import SwiftUI

enum AppTheme: String, CaseIterable, Identifiable {
    case holographic, orbit, console, rack
    var id: String { rawValue }
    var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
    var blurb: String {
        switch self {
        case .holographic: "Foil trading cards that catch the light"
        case .orbit: "A quiet planetarium with a world for every key"
        case .console: "A bright desktop device with cartridges"
        case .rack: "The key wall of an old hotel"
        }
    }
    var isLight: Bool { self == .console }
}

/// Where a chosen typeface is used.
enum FontRole: String, CaseIterable, Identifiable {
    case title      // the KeyDeck name
    case heading    // window, sheet and section titles
    case label      // service names, buttons, status
    case code       // env names and key values
    var id: String { rawValue }
}

/// "theme" means the theme's own lettering. Otherwise a system design or an installed family.
enum Typeface: Hashable {
    case theme, rounded, serif, sans, mono, family(String)
    init(_ raw: String) {
        switch raw { case "rounded": self = .rounded; case "serif": self = .serif; case "sans": self = .sans; case "mono": self = .mono
        case let s where s.hasPrefix("family:"): self = .family(String(s.dropFirst(7)))
        default: self = .theme }
    }
    var raw: String {
        switch self { case .theme: "theme"; case .rounded: "rounded"; case .serif: "serif"; case .sans: "sans"; case .mono: "mono"; case .family(let f): "family:" + f }
    }
    /// nil for the theme's own lettering, or when the family isn't installed any more.
    func nsFont(size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont? {
        func system(_ d: NSFontDescriptor.SystemDesign) -> NSFont? {
            let base = NSFont.systemFont(ofSize: size, weight: weight)
            return base.fontDescriptor.withDesign(d).flatMap { NSFont(descriptor: $0, size: size) } ?? base
        }
        switch self {
        case .theme: return nil
        case .rounded: return system(.rounded)
        case .serif: return system(.serif)
        case .sans: return .systemFont(ofSize: size, weight: weight)
        case .mono: return .monospacedSystemFont(ofSize: size, weight: weight)
        case .family(let name):
            let bold = weight.rawValue >= NSFont.Weight.semibold.rawValue
            return NSFontManager.shared.font(withFamily: name, traits: bold ? .boldFontMask : [], weight: bold ? 9 : 5, size: size)
                ?? NSFontManager.shared.font(withFamily: name, traits: [], weight: 5, size: size)
        }
    }
}

enum Motion: String, CaseIterable, Identifiable { case full, gentle, still; var id: String { rawValue } }
enum KeyOrder: String, CaseIterable, Identifiable { case file, name, newest, attention; var id: String { rawValue } }

/// One theme-specific choice. A theme lists these; Settings draws them; the theme reads the value.
struct ThemeOption: Identifiable {
    enum Kind {
        case slider(ClosedRange<Double>, low: String, high: String)
        case toggle
        case choice([Choice])
    }
    struct Choice: Identifiable { let id: String; let title: String; var swatch: [Color] = [] }
    let id: String          // "theme.name", for example "orbit.speed"
    let title: String
    var help: String? = nil
    let kind: Kind
    let fallback: Value
    enum Value: Equatable { case number(Double), flag(Bool), text(String) }
}

@MainActor final class Prefs: ObservableObject {
    static let shared = Prefs()
    private let store: UserDefaults
    let isDemo: Bool

    @Published var theme: AppTheme { didSet { store.set(theme.rawValue, forKey: "theme") } }
    @Published private var faces: [String: String] { didSet { store.set(faces, forKey: "faces") } }
    /// 0.9 to 1.25, applied to text the theme can afford to resize.
    @Published var textScale: Double { didSet { store.set(textScale, forKey: "textScale") } }
    @Published var motion: Motion { didSet { store.set(motion.rawValue, forKey: "motion") } }
    @Published var order: KeyOrder { didSet { store.set(order.rawValue, forKey: "order") } }
    @Published var menuBar: Bool { didSet { store.set(menuBar, forKey: "menuBar") } }
    @Published var hideAfter: Int { didSet { store.set(hideAfter, forKey: "hideAfter") } }       // seconds
    @Published var clearAfter: Int { didSet { store.set(clearAfter, forKey: "clearAfter") } }
    @Published var lockAfter: Int { didSet { store.set(lockAfter, forKey: "lockAfter") } }       // 0 asks every time
    @Published var awayAfter: Int { didSet { store.set(awayAfter, forKey: "awayAfter") } }       // locks KeyDeck after this long in another app
    @Published var vaultOfferSeen: Bool { didSet { store.set(vaultOfferSeen, forKey: "vaultOfferSeen") } }
    @Published private var options: [String: Any] { didSet { store.set(options, forKey: "options") } }

    /// When the keys file was last changed, as KeyDeck last saw it.
    var seenFile: Date? {
        get { (store.object(forKey: "seenFile") as? Double).map { Date(timeIntervalSinceReferenceDate: $0) } }
        set { store.set(newValue?.timeIntervalSinceReferenceDate, forKey: "seenFile") }
    }

    static let hideChoices = [10, 20, 60], clearChoices = [15, 45, 90], lockChoices = [0, 120, 600], awayChoices = [60, 300, 900]
    static let scaleRange = 0.9...1.25

    init() {
        #if DEV
        let env = ProcessInfo.processInfo.environment
        isDemo = true
        if isDemo {     // test builds never change the real settings
            store = UserDefaults(suiteName: "local.keydeck.demo")!
            if env["KEYDECK_KEEP"] != "1" { store.removePersistentDomain(forName: "local.keydeck.demo") }
        } else { store = .standard }
        let picked = env["KEYDECK_THEME"]
        #else
        isDemo = false; store = .standard
        let picked: String? = nil
        #endif
        let saved = store
        func pick(_ key: String, _ ok: [Int], _ d: Int) -> Int { let v = saved.object(forKey: key) as? Int ?? d; return ok.contains(v) ? v : d }
        theme = AppTheme(rawValue: picked ?? store.string(forKey: "theme") ?? "") ?? .holographic
        faces = store.dictionary(forKey: "faces") as? [String: String] ?? [:]
        let s = store.object(forKey: "textScale") as? Double ?? 1
        textScale = s.isFinite ? min(max(s, Self.scaleRange.lowerBound), Self.scaleRange.upperBound) : 1
        motion = Motion(rawValue: store.string(forKey: "motion") ?? "") ?? .full
        order = KeyOrder(rawValue: store.string(forKey: "order") ?? "") ?? .file
        menuBar = store.object(forKey: "menuBar") as? Bool ?? true
        hideAfter = pick("hideAfter", Self.hideChoices, 20)
        clearAfter = pick("clearAfter", Self.clearChoices, 45)
        lockAfter = pick("lockAfter", Self.lockChoices, 120)
        awayAfter = pick("awayAfter", Self.awayChoices, 300)
        vaultOfferSeen = store.bool(forKey: "vaultOfferSeen")
        options = store.dictionary(forKey: "options") ?? [:]
    }

    // MARK: fonts

    func face(_ role: FontRole) -> Typeface { Typeface(faces[role.rawValue] ?? "theme") }
    func setFace(_ role: FontRole, _ t: Typeface) { faces[role.rawValue] = t == .theme ? nil : t.raw }

    /// The user's font for this role, or nil to draw the theme's own lettering.
    func nsFont(_ role: FontRole, _ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont? {
        face(role).nsFont(size: size, weight: weight)
    }
    func font(_ role: FontRole, _ size: CGFloat, _ weight: NSFont.Weight = .regular) -> Font? {
        nsFont(role, size, weight).map { Font($0 as CTFont) }
    }
    func scaled(_ size: CGFloat) -> CGFloat { size * textScale }

    // MARK: theme options

    func number(_ o: ThemeOption) -> Double {
        guard case .number(let d) = o.fallback else { return 0 }
        guard let v = options[o.id] as? Double, v.isFinite else { return d }
        if case .slider(let r, _, _) = o.kind { return min(max(v, r.lowerBound), r.upperBound) }
        return v
    }
    func flag(_ o: ThemeOption) -> Bool {
        if case .flag(let d) = o.fallback { return options[o.id] as? Bool ?? d }
        return false
    }
    func text(_ o: ThemeOption) -> String {
        guard case .text(let d) = o.fallback else { return "" }
        guard let v = options[o.id] as? String, case .choice(let c) = o.kind, c.contains(where: { $0.id == v }) else { return d }
        return v
    }
    func set(_ o: ThemeOption, _ v: ThemeOption.Value) {
        switch v { case .number(let n): options[o.id] = n; case .flag(let f): options[o.id] = f; case .text(let t): options[o.id] = t }
    }

    func resetAppearance() { faces = [:]; textScale = 1; motion = .full; options = [:] }
}
