import AppKit
import SwiftUI

/// The encrypted vault's screens, one step at a time.
struct VaultPanel: View {
    @ObservedObject var deck: Deck
    @ObservedObject var flow: VaultFlow
    @Environment(\.skin) private var skin

    var body: some View {
        // In a small window, large text gives way a little before anything needs scrolling, so the buttons stay in sight.
        ViewThatFits(in: .vertical) { page; page.environment(\.skin, smaller(0.9)); page.environment(\.skin, smaller(0.8)); ScrollView { page }.scrollIndicators(.automatic) }
            .frame(width: skin.scale > 1.05 ? 668 : 600).fixedSize(horizontal: true, vertical: false)      // larger text gets the room a small window has
            .skinSurface(glow: glow)
            .background { Button("Close") { flow.close(deck) }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
            .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
            // Codes don't stay on screen once KeyDeck isn't in front.
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in flow.visible = false }
            .animation(skin.still ? nil : .easeOut(duration: 0.18), value: flow.step)
    }

    private func smaller(_ by: CGFloat) -> PanelSkin { var s = skin; s.scale = min(skin.scale, max(1, skin.scale * by)); return s }
    private var glow: [Color] { flow.step == .done ? [skin.bright, skin.haze[0]] : flow.goal == .turnOff || flow.goal == .plainFile ? [skin.warn, skin.haze[1]] : skin.haze }

    private var page: some View {
        VStack(alignment: .leading, spacing: 0) {
            if flow.goal == .moveIn, let n = number { StepDots(at: n, of: 6).padding(.bottom, 14) }
            content
        }.padding(skin.scale > 1.05 ? 20 : 26).frame(maxWidth: .infinity, alignment: .leading)
    }
    private var number: Int? {
        switch flow.step { case .about: 1; case .before: 2; case .code: 3; case .type: 4; case .copy: 5; case .done: 6; case .working: flow.code.isEmpty ? 2 : 4; case .interrupted: nil }
    }

    @ViewBuilder private var content: some View {
        switch (flow.goal, flow.step) {
        case (_, .interrupted): interrupted
        case (_, .working): working
        case (_, .code): RecoveryCodeStep(deck: deck, flow: flow)
        case (_, .type): TypeBackStep(deck: deck, flow: flow)
        case (_, .copy): CopyStep(deck: deck, flow: flow)
        case (.moveIn, .done): MovedIn(deck: deck, flow: flow)
        case (.moveIn, .before): before
        case (.moveIn, _): about
        case (.newCode, .done):
            VaultHeading("Your new code works", symbol: "checkmark.seal.fill", good: true)
            VaultText("Use it from now on. Keep the old code for as long as you keep copies of the vault from before today, because only the old code opens those.")
            CopyTile(deck: deck, flow: flow, line: "Copies you saved before don't open with the new code. Save a fresh one to go with it.")
            keptVaults
            VaultProblem(flow.problem, safe: "Your vault is fine.")
            buttons { SkinButton("Done", .main) { flow.close(deck) }.keyboardShortcut(.defaultAction) }
        case (.newCode, _):
            VaultHeading("Make a new recovery code", symbol: "arrow.triangle.2.circlepath")
            VaultText("Do this if you've lost your code, or if someone else may have seen it.")
            VaultText("The old code keeps working until you've typed the new one back. Keep the old code for as long as you keep copies of the vault from before today.")
            VaultProblem(flow.problem, safe: "Your keys are safe, and your old code still works.")
            if flow.leaving { LeaveQuestion(deck: deck, flow: flow) }
            else { VaultButtons { SkinButton(flow.code.isEmpty ? "Not now" : "Stop") { flow.close(deck) }; SkinButton(flow.code.isEmpty ? "Make a new code" : "On to my code", .main) { flow.next() }.keyboardShortcut(.defaultAction) } }
        case (.turnOff, .done):
            VaultHeading("Your keys are in a plain file again", symbol: "doc.text")
            VaultText("They're in \(VaultWords.plain(deck)). Any program you run can read that file.")
            VaultText("Keep your recovery code for as long as you keep copies of the vault. It still opens those.")
            keptVaults
            VaultProblem(flow.problem, safe: "Your keys are fine.")
            buttons { SkinButton("Done", .main) { flow.close(deck) }.keyboardShortcut(.defaultAction) }
        case (.turnOff, _):
            VaultHeading("Turn encryption off?", symbol: "lock.open", warn: true)
            VaultText("KeyDeck will write your keys back into a plain text file and remove the vault. After that, any program you run can read them without asking.")
            VaultText("Touch ID will still guard KeyDeck itself, and scripts can still use keydeck run.")
            VaultProblem(flow.problem, safe: "Your keys are still encrypted. Nothing was removed.")
            buttons { SkinButton("Turn off", .danger) { flow.turnOff() }; SkinButton("Keep it on", .main) { flow.close(deck) }.keyboardShortcut(.defaultAction) }
        case (.plainFile, .done):
            VaultHeading(flow.outcome == "deleted" ? "The plain file is deleted" : "Its keys are in your vault", symbol: "checkmark.seal.fill", good: true)
            VaultText(flow.outcome == "deleted" ? "Your vault wasn't changed." : "The plain file is gone. Until it was, any program could read it. If you didn't make that file yourself, replace those keys at each service.")
            buttons { SkinButton("Done", .main) { flow.close(deck) }.keyboardShortcut(.defaultAction) }
        case (.plainFile, _): StrayFile(deck: deck, flow: flow)
        case (.plainInWay, _):
            VaultHeading("There are keys here already", symbol: "doc.text")
            VaultText("\(VaultWords.plain(deck)) holds keys, and the saved vault may hold different ones. KeyDeck didn't open the vault, because these keys would drop out of sight. Nothing was changed.")
            VStack(alignment: .leading, spacing: 13) {
                VaultPoint("lock.shield", "To keep the keys you have here", "Encrypt them. That makes a new vault with its own recovery code.")
                VaultPoint("externaldrive", "To use the saved vault instead", "Look at the plain file first. Once you've moved it somewhere else, open the saved vault again.")
            }.padding(.top, 16)
            VaultButtons {
                SkinButton("Show the plain file", symbol: "folder") { NSWorkspace.shared.activateFileViewerSelecting([deck.vaultPlace?.plain.url ?? deck.file.url]) }
                SkinButton("Not now") { flow.close(deck) }
                SkinButton("Encrypt these keys", .main) { flow.start(.moveIn, deck) }.keyboardShortcut(.defaultAction)
            }
        case (.copies, _):
            VaultHeading("Other copies of your keys", symbol: "doc.on.doc")
            if deck.plainCopies.isEmpty, !deck.keptVaults.isEmpty {} else if deck.plainCopies.isEmpty { VaultText("There are none next to the old keys file any more.") }
            else {
                VaultText("KeyDeck looked in the folder where the plain keys file was. It can't see copies elsewhere, but Leak Radar can look through a folder you choose.")
                plainCopies
            }
            keptVaults
            VaultProblem(flow.problem, safe: "Nothing else was changed.")
            buttons { SkinButton("Done", .main) { flow.close(deck) }.keyboardShortcut(.defaultAction) }
        }
    }

    private var plainCopies: some View { OldFiles(files: deck.plainCopies, title: OldFiles.plain(deck.plainCopies.count), flow: flow) }
    /// Files KeyDeck put aside when a vault was replaced.
    @ViewBuilder private var keptVaults: some View {
        let n = deck.keptVaults.count
        if n > 0 { OldFiles(files: deck.keptVaults, title: n == 1 ? "An old vault file is still here" : "\(n) old vault files are still here", line: "Someone who has an old code may be able to open \(n == 1 ? "it. Delete it unless you still need something in it." : "them. Delete them unless you still need something in them.")", flow: flow) }
    }

    // MARK: moving in

    @ViewBuilder private var about: some View {
        VaultHeading("Encrypt your keys", symbol: "lock.shield")
        VStack(alignment: .leading, spacing: 13) {
            VaultPoint("touchid", "You open them", "Opening your keys takes Touch ID or your Mac's password.")
            VaultPoint("doc.badge.ellipsis", "The plain text file goes away", "Today any program you run can read it. After this, there's no such file to read.")
            VaultPoint("hand.raised", "Scripts ask you first", "They start with a small command, keydeck run. \(VaultWords.approve)")
        }.padding(.top, 16)
        VStack(alignment: .leading, spacing: 5) {
            SkinText("What it can't do", .label, 13, .semibold)
            Text("It can't take back a key you've already given to a program. It can't stop harmful software that already controls your Mac. And old backups may still hold the plain file.")
                .font(skin.body(13)).foregroundStyle(skin.soft).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
        }.padding(13).frame(maxWidth: .infinity, alignment: .leading).background(SkinTile()).padding(.top, 18)
        if flow.leaving { LeaveQuestion(deck: deck, flow: flow) }
        else { VaultButtons { SkinButton(flow.code.isEmpty ? "Not now" : "Stop") { flow.close(deck) }; SkinButton("Continue", .main) { flow.next() }.keyboardShortcut(.defaultAction) } }
    }

    @ViewBuilder private var before: some View {
        VaultHeading("Before you move", symbol: "signpost.right")
        VaultText("Anything that reads \(VaultWords.plain(deck)) by itself will stop finding your keys. Do you use any of these?")
        VStack(alignment: .leading, spacing: 13) {
            VaultPoint("terminal", "Scripts and AI agents", "Start them with keydeck run. The last step has the words to give your agents.")
            VaultPoint("macwindow", "Apps, such as ones you built yourself", "They may read that file too. Give each one its own copy of the key it needs, or start it with keydeck run.")
            VaultPoint("clock.arrow.circlepath", "Programs that start on their own", "Nobody is there to approve them, so they need their own copy of a key.")
            VaultPoint("questionmark.circle", "Not sure?", "Stop here and look first. Nothing has changed, and you can come back to this in Settings.")
        }.padding(.top, 16)
        VaultProblem(flow.problem, safe: "Your keys are safe where they were. Nothing was changed.")
        if flow.leaving { LeaveQuestion(deck: deck, flow: flow) }
        else {
            VaultButtons(back: flow.back) {
                SkinButton("Stop here") { flow.close(deck) }
                SkinButton(!flow.code.isEmpty ? "On to my code" : flow.problem == nil ? "Make my recovery code" : "Try again", .main) { flow.next() }.keyboardShortcut(.defaultAction)
            }
        }
    }

    @ViewBuilder private var working: some View {
        let (title, line): (String, String) = switch flow.goal {
        case .moveIn: flow.code.isEmpty ? ("Making your vault", "Your plain file stays where it is for now.")
            : ("Checking both ways in", "KeyDeck opens the vault with Touch ID and with your code, then compares every key. Nothing is deleted until all of that works.")
        case .newCode: flow.code.isEmpty ? ("Making a new code", "Your old code still works.") : ("Checking your new code", "Your old code works until this is done.")
        case .turnOff: ("Turning encryption off", "The vault is removed only after the plain file has been written and checked.")
        case .copies, .plainInWay: ("One moment", "")
        case .plainFile: ("Moving the keys in", "The plain file is removed only after its keys are safely in the vault.")
        }
        VaultHeading(title, symbol: "lock.rotation")
        VaultText(line)
        HStack(spacing: 10) { ProgressView().controlSize(.small); Text("Approve with Touch ID if your Mac asks").font(skin.body(13)).foregroundStyle(skin.soft) }.padding(.top, 20).padding(.bottom, 6)
    }

    @ViewBuilder private var interrupted: some View {
        VaultHeading("KeyDeck locked before you finished", symbol: "lock")
        if flow.goal == .moveIn {
            VaultText("Your keys are safe in the plain file, just as before. If you saved a recovery code, throw it away. It doesn't open anything.")
            buttons { SkinButton("Not now") { flow.close(deck) }; SkinButton("Start again", .main) { flow.start(.moveIn, deck) }.keyboardShortcut(.defaultAction) }
        } else {
            VaultText("Your old recovery code still works. If you saved a new one, throw it away. It doesn't open anything.")
            if let l = flow.loss { VaultText(l) }
            buttons { SkinButton("Not now") { flow.close(deck) }; SkinButton("Start again", .main) { flow.start(.newCode, deck) }.keyboardShortcut(.defaultAction) }
        }
    }

    private func buttons<B: View>(@ViewBuilder _ b: () -> B) -> some View { VaultButtons(content: b) }
}

// MARK: - Pieces

enum VaultWords {
    static func path(_ u: URL) -> String { (u.path as NSString).abbreviatingWithTildeInPath }
    /// "line 4", "lines 4 and 9", "lines 4, 9, 12 and 3 more"
    static func lines(_ n: [Int]) -> String {
        guard n.count > 1 else { return "line \(n.first ?? 0)" }
        if n.count > 6 { return "lines \(n.prefix(5).map(String.init).joined(separator: ", ")) and \(n.count - 5) more" }
        return "lines \(n.dropLast().map(String.init).joined(separator: ", ")) and \(n.last!)"
    }
    static let approve = "Approve only when you've just done something in KeyDeck or started a command yourself. Any other request may not be from KeyDeck."
    /// Where the plain keys file is, was or would be.
    @MainActor static func plain(_ d: Deck) -> String { d.vaultPlace.map { path($0.plain.url) } ?? (d.isDemo ? "~/.secrets/keys.env" : path(d.file.url)) }
}

struct VaultButtons<B: View>: View {
    var back: (() -> Void)? = nil
    @ViewBuilder let content: B
    var body: some View {
        HStack(spacing: 10) {
            if let back { SkinButton("Back", symbol: "chevron.left", action: back) }
            Spacer(minLength: 0); content
        }.padding(.top, 22)
    }
}

struct VaultHeading: View {
    let text: String, symbol: String
    var warn = false, good = false
    @Environment(\.skin) private var skin
    init(_ text: String, symbol: String, warn: Bool = false, good: Bool = false) { self.text = text; self.symbol = symbol; self.warn = warn; self.good = good }
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 22, weight: .semibold)).foregroundStyle(warn ? skin.warn : good ? skin.good : skin.mark).frame(width: 30).accessibilityHidden(true)
            SkinHeading(text, 24)
        }
    }
}

struct VaultText: View {
    let text: String
    @Environment(\.skin) private var skin
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(skin.body(14)).lineSpacing(3).fixedSize(horizontal: false, vertical: true).padding(.top, 12) }
}

struct VaultPoint: View {
    let symbol, title, line: String
    @Environment(\.skin) private var skin
    init(_ symbol: String, _ title: String, _ line: String) { self.symbol = symbol; self.title = title; self.line = line }
    var body: some View {
        HStack(alignment: .top, spacing: 13) {
            Image(systemName: symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(skin.mark).frame(width: 26, height: 22).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(skin.body(14, .semibold)).fixedSize(horizontal: false, vertical: true)      // wraps, so every title keeps the same size
                Text(line).font(skin.body(13)).foregroundStyle(skin.soft).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            }
        }.accessibilityElement(children: .combine)
    }
}

/// What went wrong, and that nothing was lost.
struct VaultProblem: View {
    let problem: String?, safe: String
    @Environment(\.skin) private var skin
    init(_ problem: String?, safe: String) { self.problem = problem; self.safe = safe }
    var body: some View {
        if let problem {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(skin.warn)
                VStack(alignment: .leading, spacing: 3) {
                    Text(problem).font(skin.body(13, .semibold)).foregroundStyle(skin.warn).fixedSize(horizontal: false, vertical: true)
                    if !safe.isEmpty { Text(safe).font(skin.body(13)).fixedSize(horizontal: false, vertical: true) }
                }
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(SkinTile()).padding(.top, 16)
            .accessibilityElement(children: .combine)
            .onAppear { AccessibilityNotification.Announcement("\(problem) \(safe)").post() }
        }
    }
}

private struct StepDots: View {
    let at: Int, of: Int
    @Environment(\.skin) private var skin
    var body: some View {
        HStack(spacing: 6) {
            ForEach(1...of, id: \.self) { i in Capsule().fill(i <= at ? AnyShapeStyle(skin.mark) : AnyShapeStyle(skin.veil.opacity(0.22))).frame(width: i == at ? 26 : 12, height: 4) }
            Text("Step \(at) of \(of)").font(skin.body(11, .medium)).foregroundStyle(skin.soft).padding(.leading, 5)
        }.accessibilityElement(children: .ignore).accessibilityLabel("Step \(at) of \(of)")
    }
}

/// "Stop here?", shown in place of a step's buttons.
private struct LeaveQuestion: View {
    @ObservedObject var deck: Deck
    @ObservedObject var flow: VaultFlow
    @Environment(\.skin) private var skin
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(flow.goal == .moveIn ? "Stop here? Your keys stay in the plain file, and this code won't open anything." : "Stop here? Your old code keeps working, and this new one won't.")
                .font(skin.body(13, .semibold)).fixedSize(horizontal: false, vertical: true)
            VaultButtons { SkinButton("Stop") { flow.close(deck) }; SkinButton("Keep going", .main) { flow.leaving = false }.keyboardShortcut(.defaultAction) }
        }.padding(.top, 18)
    }
}

// MARK: - The code

private struct RecoveryCodeStep: View {
    @ObservedObject var deck: Deck
    @ObservedObject var flow: VaultFlow
    @State private var spoken = false          // VoiceOver reads the code only after being asked to
    @State private var copied = false
    @Environment(\.skin) private var skin

    var body: some View {
        VaultHeading(flow.goal == .newCode ? "Your new recovery code" : "Your recovery code", symbol: "key.viewfinder")
        VaultText(flow.goal == .newCode ? "If this Mac is lost, reset or repaired, you need this code and a copy of your vault file to get your keys back. KeyDeck can't show the code again."
                  : "If this Mac is lost, reset or repaired, you need two things to get your keys back: this code and a copy of your vault file. You'll save the copy in a moment. KeyDeck can't show the code again.")
        CodePlate(groups: flow.groups, visible: flow.visible, spoken: spoken) { flow.visible = true }.padding(.top, 16)
        HStack(spacing: 8) {
            SkinButton(flow.visible ? "Hide" : "Show", symbol: flow.visible ? "eye.slash" : "eye", small: true) { flow.visible.toggle() }
            SkinButton(copied ? "Copied" : "Copy", symbol: copied ? "checkmark" : "doc.on.doc", small: true) { deck.copyRecoveryCode(flow.code); copied = true }
            if NSWorkspace.shared.isVoiceOverEnabled { SkinButton(spoken ? "Stop reading the code" : "Let VoiceOver read the code", symbol: "speaker.wave.2", small: true) { spoken.toggle() } }
            if copied { Text("Clears in \(Prefs.shared.clearAfter) seconds").font(skin.body(12)).foregroundStyle(skin.soft) }
        }.padding(.top, 10)
        if flow.leaving { LeaveQuestion(deck: deck, flow: flow) }       // in place of the advice, so it's never below the edge
        else {
            VStack(alignment: .leading, spacing: 13) {
                VaultPoint("tray.and.arrow.down", "Keep it somewhere other than this Mac", "A password manager you can open on your phone, or paper in a safe place.")
                VaultPoint("person.2.slash", "Keep it to yourself", "Someone with this code and a copy of your vault can open your keys.")
            }.padding(.top, 16)
            VaultButtons(back: flow.back) { SkinButton("Stop") { flow.close(deck) }; SkinButton("I've saved it", .main) { flow.next() }.keyboardShortcut(.defaultAction) }
        }
    }
}

/// The code, big and in groups, on the theme's own plate. It can't be selected.
struct CodePlate: View {
    let groups: [String], visible: Bool, spoken: Bool
    let show: () -> Void
    @Environment(\.skin) private var skin

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: skin.corner(14), style: .continuous), columns = groups.count <= 4 ? max(1, groups.count) : (groups.count + 1) / 2 > 4 ? 4 : (groups.count + 1) / 2
        Grid(horizontalSpacing: 24, verticalSpacing: 12) {
            ForEach(Array(stride(from: 0, to: groups.count, by: columns)), id: \.self) { start in
                GridRow { ForEach(start..<min(start + columns, groups.count), id: \.self) { i in
                    Text(visible ? groups[i] : String(repeating: "•", count: groups[i].count)).font(.system(size: 25, weight: .semibold, design: .monospaced)).fixedSize()
                } }
            }
        }
        .foregroundStyle(ink).shadow(color: lit ? ink.opacity(0.55) : .clear, radius: 5)
        .textSelection(.disabled)
        .frame(maxWidth: .infinity).padding(.vertical, 20).padding(.horizontal, 14)
        .background { ground(shape) }
        .overlay { if !visible { Button(action: show) { Color.clear.contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityHidden(true) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken && visible ? groups.map { $0.map(String.init).joined(separator: " ") }.joined(separator: ", ") : "Recovery code. It isn't read out unless you ask.")
    }

    private var lit: Bool { skin.theme == .console && !skin.tone.display.paper }
    private var ink: Color {
        switch skin.theme { case .holographic: .white; case .orbit: skin.sun[0]; case .console: Color(hex: skin.tone.display.lit); case .rack: Color(hex: 0x24150A) }
    }
    @ViewBuilder private func ground(_ shape: RoundedRectangle) -> some View {
        switch skin.theme {
        case .holographic:
            shape.fill(Color(hex: 0x0A0C15)).overlay(shape.fill(LinearGradient(colors: skin.iris.map { $0.opacity(0.17) }, startPoint: .topLeading, endPoint: .bottomTrailing)))
                .overlay(shape.strokeBorder(LinearGradient(colors: skin.iris, startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.5))
        case .orbit:
            shape.fill(Color(hex: 0x050608)).overlay(shape.strokeBorder(.white.opacity(0.35), lineWidth: 0.75))
                .overlay(alignment: .top) { OrbitGraduation().padding(.horizontal, 12) }
        case .console:
            shape.fill(Color(hex: skin.tone.display.glass)).overlay(shape.strokeBorder(.black.opacity(0.5), lineWidth: 2)).overlay(shape.inset(by: -3).stroke(skin.tone.track.opacity(0.5), lineWidth: 3))
        case .rack:
            shape.fill(LinearGradient(colors: [Color(hex: 0xF9EED6), Color(hex: 0xE9D9B8)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(shape.strokeBorder(Color(hex: 0xB98440), lineWidth: 1.5)).shadow(color: .black.opacity(0.4), radius: 4, y: 2)
        }
    }
}

/// A box for typing a recovery code, with a row of marks that fill as it grows.
struct CodeField: View {
    @Binding var text: String
    let visible: Bool
    var total = 0
    let submit: () -> Void
    @FocusState private var typing: Bool
    @Environment(\.skin) private var skin

    var body: some View {
        let n = text.filter { $0.isLetter || $0.isNumber }.count
        VStack(alignment: .leading, spacing: 9) {
            Group {
                if visible { TextField("", text: $text, prompt: Text("Type or paste the code").foregroundStyle(skin.soft)) }
                else { SecureField("", text: $text, prompt: Text("Type or paste the code").foregroundStyle(skin.soft)) }
            }
            .font(.system(size: 18, weight: .medium, design: .monospaced)).keyField().focused($typing).onSubmit(submit)
            .modifier(SkinField(on: typing, height: 44)).accessibilityLabel("Recovery code")
            if total > 0 {
                HStack(spacing: 5) {
                    ForEach(0..<max(1, total / 4), id: \.self) { i in Capsule().fill(n >= (i + 1) * 4 ? AnyShapeStyle(skin.mark) : AnyShapeStyle(skin.veil.opacity(0.22))).frame(height: 4) }
                    Text("\(min(n, 999)) of \(total)").font(skin.body(12, .medium)).monospacedDigit().foregroundStyle(skin.soft).padding(.leading, 5).fixedSize()
                }.accessibilityElement(children: .ignore).accessibilityLabel("\(n) of \(total) characters")
            }
            Text("Type the code only in KeyDeck's own window.").font(skin.body(12)).foregroundStyle(skin.soft)
        }
        .task { try? await Task.sleep(for: .milliseconds(60)); typing = true }
    }
}

private struct TypeBackStep: View {
    @ObservedObject var deck: Deck
    @ObservedObject var flow: VaultFlow
    @Environment(\.skin) private var skin

    var body: some View {
        if flow.startOver {
            VaultHeading("This needs a fresh start", symbol: "arrow.counterclockwise", warn: true)
            VaultProblem(flow.problem, safe: "Your keys are safe in the plain file. Nothing was removed.")
            VaultText("The code you saved doesn't open anything, so throw it away. You'll get a new one.")
            VaultButtons { SkinButton("Not now") { flow.close(deck) }; SkinButton("Start again", .main) { flow.prepare() }.keyboardShortcut(.defaultAction) }
        } else {
            VaultHeading("Now type it back", symbol: "keyboard")
            VaultText("Type it from paper, or paste it from your password manager. That way you know the copy you saved is right. Capitals, spaces and dashes don't matter.")
            CodeField(text: $flow.typed, visible: flow.visible, total: flow.groups.reduce(0) { $0 + $1.count }) { flow.check(deck) }.padding(.top, 16)
                .onChange(of: flow.typed) { old, new in
                    guard PastedKey.pasted(old, new), deck.clipboardHoldsShownCode else { return }
                    flow.typed = ""; flow.problem = "That came straight from KeyDeck's own Copy button. This step checks the copy you saved, so use that one."
                }
            if !flow.visible { SkinButton("Show what I typed", symbol: "eye", small: true) { flow.visible = true }.padding(.top, 10) }
            VaultProblem(flow.problem, safe: flow.goal == .moveIn ? "Your keys are safe in the plain file. Nothing was removed." : "Your keys are safe, and your old code still works.")
            if flow.leaving { LeaveQuestion(deck: deck, flow: flow) }
            else {
                VaultButtons {
                    SkinButton("See the code again") { flow.showAgain() }
                    SkinButton("Check it", .main) { flow.check(deck) }.keyboardShortcut(.defaultAction).disabled(flow.typedLetters == 0)
                }
            }
        }
    }
}

// MARK: - Finished

/// The other half of getting keys back.
private struct CopyStep: View {
    @ObservedObject var deck: Deck
    @ObservedObject var flow: VaultFlow
    @State private var skipping = false
    @Environment(\.skin) private var skin

    var body: some View {
        if let u = flow.copied {
            VaultHeading("Your copy is saved", symbol: "checkmark.seal.fill", good: true)
            VaultText("It's in “\(u.deletingLastPathComponent().lastPathComponent)” as \(u.lastPathComponent). With your recovery code, it brings your keys back on any Mac with a security chip.")
            VaultText("It doesn't update by itself. Save a new one in Settings after you add or change keys.")
            VaultButtons { SkinButton("Show in Finder", symbol: "folder") { NSWorkspace.shared.activateFileViewerSelecting([u]) }; SkinButton("Continue", .main) { flow.next() }.keyboardShortcut(.defaultAction) }
        } else {
            VaultHeading("Save a copy of your vault", symbol: "externaldrive.badge.plus")
            VaultText("Your keys are encrypted now, and your recovery code works. But the code only opens a vault. If this Mac is lost or the file is damaged, you need a copy of the vault too.")
            VStack(alignment: .leading, spacing: 13) {
                VaultPoint("lock.icloud", "It's safe to keep elsewhere", "The keys in it are encrypted, so iCloud Drive or a USB stick is fine. Their names can be read. Don't keep your recovery code next to it.")
                VaultPoint("calendar.badge.clock", "It doesn't update by itself", "It holds the keys you have today. Save a new one after you add or change keys.")
            }.padding(.top, 16)
            VaultProblem(flow.problem, safe: "Your vault is fine.")
            if skipping {
                Text("Without a copy, your recovery code can't bring anything back if this Mac or the vault file is lost. You'd have to make every key again at its service.").font(skin.body(13, .semibold)).lineSpacing(2).fixedSize(horizontal: false, vertical: true).padding(.top, 18)
                VaultButtons { SkinButton("Go on without a copy") { flow.next() }; save }
            } else { VaultButtons { SkinButton("Not now") { skipping = true }; save } }
        }
    }
    private var save: some View { SkinButton("Save a copy…", symbol: "square.and.arrow.down", .main) { flow.saveCopy(deck) }.keyboardShortcut(.defaultAction) }
}

/// The same offer, small, inside another step.
private struct CopyTile: View {
    @ObservedObject var deck: Deck
    @ObservedObject var flow: VaultFlow
    let line: String
    @Environment(\.skin) private var skin
    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                SkinText(flow.copied == nil ? "Save a new copy of your vault" : "Your copy is saved", .label, 14, .semibold)
                Text(flow.copied.map { "It's called \($0.lastPathComponent)." } ?? line).font(skin.body(13)).foregroundStyle(skin.soft).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if flow.copied == nil { SkinButton("Save a copy…", small: true) { flow.saveCopy(deck) } } else { Image(systemName: "checkmark.circle.fill").font(.system(size: 18, weight: .semibold)).foregroundStyle(skin.good) }
        }.padding(13).background(SkinTile()).padding(.top, 16)
    }
}

private struct MovedIn: View {
    @ObservedObject var deck: Deck
    @ObservedObject var flow: VaultFlow
    @Environment(\.skin) private var skin

    var body: some View {
        VaultHeading("Your keys are encrypted", symbol: "checkmark.seal.fill", good: true)
        Grid(alignment: .leading, horizontalSpacing: 26, verticalSpacing: 7) {
            GridRow { tick("The vault opens with Touch ID"); tick("It opens with your recovery code") }
            GridRow { tick("Every key matches the old file"); tick("The plain text file is gone") }
        }.padding(.top, 14)
        if let n = deck.note { VaultPoint("info.circle", "Good to know", n).padding(.top, 14) }
        if !deck.plainCopies.isEmpty { OldFiles(files: deck.plainCopies, title: OldFiles.plain(deck.plainCopies.count), flow: flow) }
        VStack(alignment: .leading, spacing: 13) {
            VaultPoint("externaldrive.badge.timemachine", "Backups may still hold old copies", "KeyDeck can't reach those. The complete cure is to make new keys at each service and turn the old ones off.")
            VStack(alignment: .leading, spacing: 8) {
                VaultPoint("terminal", "Tell your scripts and agents", AgentNotes.exist
                    ? "If ~/.claude/CLAUDE.md mentions \(VaultWords.plain(deck)), replace those lines with KeyDeck's instructions. Otherwise your agents will look for a file that's gone."
                    : "They get keys with keydeck run now. Paste KeyDeck's instructions where your agents read theirs.")
                HStack(spacing: 8) { CopyText(text: CommandLink.instructions, title: "Copy the instructions", deck: deck); Text("Also in Settings > Privacy").font(skin.body(12)).foregroundStyle(skin.soft) }.padding(.leading, 39)
            }
        }.padding(.top, 16)
        VaultProblem(flow.problem, safe: "Your vault is fine.")
        VaultButtons { SkinButton("Done", .main) { flow.close(deck) }.keyboardShortcut(.defaultAction) }
            .onDisappear { deck.note = nil }
    }

    private func tick(_ s: String) -> some View {
        HStack(spacing: 9) { Image(systemName: "checkmark").font(.system(size: 12, weight: .heavy)).foregroundStyle(skin.good).frame(width: 18); Text(s).font(skin.body(13)).lineLimit(1).minimumScaleFactor(0.8) }.accessibilityElement(children: .combine)
    }
}

/// Files that still hold keys, to look at or delete.
private struct OldFiles: View {
    static func plain(_ n: Int) -> String { n == 1 ? "Another file may hold your keys" : "\(n) other files may hold your keys" }
    let files: [URL], title: String
    var line: String?
    @ObservedObject var flow: VaultFlow
    @State private var chosen: Set<URL> = []
    @State private var sure = false
    @Environment(\.skin) private var skin

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            SkinText(title, .label, 14, .semibold)
            if let line { Text(line).font(skin.body(13)).foregroundStyle(skin.soft).lineSpacing(2).fixedSize(horizontal: false, vertical: true) }
            ScrollView {
                VStack(spacing: 7) { ForEach(files, id: \.self) { u in
                    HStack(spacing: 10) {
                        Toggle(u.lastPathComponent, isOn: Binding(get: { chosen.contains(u) }, set: { if $0 { chosen.insert(u) } else { chosen.remove(u) }; sure = false })).toggleStyle(SkinCheck()).labelsHidden()
                        Text(line == nil ? VaultWords.path(u) : u.lastPathComponent).font(skin.quietCode(12)).lineLimit(1).truncationMode(.middle).help(u.path)
                        Spacer(minLength: 6)
                        SkinButton("Show", small: true) { NSWorkspace.shared.activateFileViewerSelecting([u]) }.accessibilityLabel("Show \(u.lastPathComponent) in Finder")
                    }.frame(height: skin.s(30))
                } }
            }.scrollBounceBehavior(.basedOnSize).frame(maxHeight: min(CGFloat(files.count) * (skin.s(30) + 7) - 7, skin.s(104)))
            let picked = files.filter(chosen.contains)
            if sure {
                HStack(spacing: 8) {
                    Text(picked.count == 1 ? "Delete this file for good?" : "Delete these \(picked.count) files for good?").font(skin.body(13, .semibold)); Spacer(minLength: 0)
                    SkinButton("Keep", small: true) { sure = false }
                    SkinButton("Delete", .danger, small: true) { if flow.delete(picked) { chosen = [] }; sure = false }
                }
            } else {
                HStack(spacing: 8) {
                    if files.count > 1 { SkinButton("Choose all", small: true) { chosen = Set(files) }.disabled(picked.count == files.count) }
                    SkinButton(picked.count <= 1 ? "Delete the chosen file" : "Delete \(picked.count) chosen files", small: true) { sure = true }.disabled(picked.isEmpty)
                }
            }
        }
        .padding(13).frame(maxWidth: .infinity, alignment: .leading).background(SkinTile()).padding(.top, 16)
    }
}

/// Whether Claude has a file of instructions. It's never read or changed from here.
enum AgentNotes {
    nonisolated(unsafe) static var file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/CLAUDE.md")
    static var exist: Bool { FileManager.default.fileExists(atPath: file.path) }
}

/// Copies text that isn't secret.
struct CopyText: View {
    let text: String
    var title = "Copy"
    let deck: Deck
    @State private var copied = false
    var body: some View {
        SkinButton(copied ? "Copied" : title, symbol: copied ? "checkmark" : "doc.on.doc", small: true) {
            let pb = deck.isDemo ? NSPasteboard(name: .init("local.keydeck.demo")) : .general
            pb.clearContents(); pb.setString(text, forType: .string); copied = true
            Task { try? await Task.sleep(for: .seconds(2)); copied = false }
        }
    }
}

/// A plain keys file that turned up while the vault is on.
private struct StrayFile: View {
    @ObservedObject var deck: Deck
    @ObservedObject var flow: VaultFlow
    @State private var useFile: [String: Bool] = [:]       // for names in both: true takes the file's value
    @State private var deleting = false
    @Environment(\.skin) private var skin

    var body: some View {
        let clashes = deck.plainFileClashes, undecided = clashes.filter { useFile[$0] == nil }.count
        let kept = flow.problem != nil && !deck.plainFileUnread.isEmpty && clashes.isEmpty       // its keys are in, and the rest is for the person to look at
        VaultHeading(kept ? "The plain file is still there" : "A plain keys file has appeared", symbol: "doc.badge.gearshape", warn: true)
        if let f = deck.plainFile {
            VaultText("It's at \(VaultWords.path(f)). Any program can read it.\(kept ? "" : " An older script or app may have made it.")")
            if kept {} else if !clashes.isEmpty {
                VStack(alignment: .leading, spacing: 9) {
                    SkinText(clashes.count == 1 ? "1 key is different in the two places" : "\(clashes.count) keys are different in the two places", .label, 14, .semibold)
                    ScrollView {
                        VStack(spacing: 8) { ForEach(clashes, id: \.self) { n in
                            HStack(spacing: 10) {
                                SkinText(n, .code, 12, .medium); Spacer(minLength: 6)
                                SkinChoice(title: n, items: [.init(id: true, title: "Use the file's"), .init(id: false, title: "Keep the vault's")], chosen: useFile[n], pick: { useFile[n] = $0 }).fixedSize()
                            }
                        } }.padding(2)
                    }.scrollBounceBehavior(.basedOnSize).frame(maxHeight: min(CGFloat(clashes.count) * (skin.s(32) + 8), 160))
                }.padding(13).frame(maxWidth: .infinity, alignment: .leading).background(SkinTile()).padding(.top, 16)
            } else { VaultText("You can move its keys into the vault, or delete it. Your vault keeps everything it already has.") }
            if kept {} else if deck.plainFileUnread.isEmpty { VaultText("Only the keys move. If the file has comments, read them first, because they may hold passwords or notes.") }
            else { VaultText("KeyDeck can't account for \(VaultWords.lines(deck.plainFileUnread)). That can be a key switched off with a #, or something it can't read. It moves the keys it can and keeps the file, so you can look at the rest yourself.") }
            VaultProblem(flow.problem, safe: "The file was kept, and your vault is fine.")
            if deleting {
                Text("Delete this file for good? It may hold keys or notes that KeyDeck can't read, and they would be lost. Look at it first if you're not sure.").font(skin.body(13, .semibold)).fixedSize(horizontal: false, vertical: true).padding(.top, 18)
                VaultButtons { SkinButton("Delete it", .danger) { deleting = false; flow.delete([f]) }; SkinButton("Keep it", .main) { deleting = false }.keyboardShortcut(.defaultAction) }
            } else {
                VaultButtons {
                    if !kept { SkinButton("Show in Finder", symbol: "folder") { NSWorkspace.shared.activateFileViewerSelecting([f]) } }
                    SkinButton(kept ? "Leave it there" : "Not now") { flow.close(deck) }
                    SkinButton("Delete it…") { deleting = true }
                    if kept { SkinButton("Show in Finder", symbol: "folder", .main) { NSWorkspace.shared.activateFileViewerSelecting([f]) }.keyboardShortcut(.defaultAction) }
                    else { SkinButton("Move its keys in", .main) { flow.absorb(replacing: Set(clashes.filter { useFile[$0] == true }), keeping: Set(clashes.filter { useFile[$0] == false }), deck) }
                        .keyboardShortcut(.defaultAction).disabled(undecided > 0) }
                }
                if undecided > 0 { Text(undecided == 1 ? "Choose which value to use for 1 more key." : "Choose which value to use for \(undecided) more keys.").font(skin.body(12)).foregroundStyle(skin.soft).frame(maxWidth: .infinity, alignment: .trailing).padding(.top, 8) }
            }
        } else {
            VaultText("It's gone again, so there's nothing to do.")
            VaultButtons { SkinButton("Done", .main) { flow.close(deck) }.keyboardShortcut(.defaultAction) }
        }
    }
}
