import AppKit
import LocalAuthentication
import SwiftUI

@MainActor final class Deck: ObservableObject {
    @Published var entries: [KeyEntry] = []
    @Published var error: String?
    @Published var revealed: String?
    @Published var toast: String?

    let file: KeyFile
    private var unlockedUntil = Date.distantPast
    private var copiedChange: Int?
    private var hideTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?

    init(file: KeyFile) { self.file = file; reload() }

    static func standard() -> Deck {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return Deck(file: KeyFile(url: home.appendingPathComponent(".secrets/keys.env"),
                                  notesURL: home.appendingPathComponent(".claude/CLAUDE.md")))
    }

    func reload() {
        do { entries = try file.load() } catch { self.error = error.localizedDescription }
    }

    /// Returns an error message, or nil once saved.
    func save(_ name: String, _ value: String) -> String? {
        do { try file.set(name: name, value: value) } catch { return error.localizedDescription }
        hide(); reload(); show("\(Provider.of(name).title) key saved")
        return nil
    }

    func delete(_ name: String) {
        do { try file.delete(name: name); show("\(Provider.of(name).title) key deleted") } catch { self.error = error.localizedDescription }
        hide(); reload()
    }

    func toggleReveal(_ e: KeyEntry) async {
        if revealed == e.name { hide(); return }
        guard await unlock("show your \(Provider.of(e.name).title) key") else { return }
        revealed = e.name
        hideTask?.cancel()
        hideTask = Task { try? await Task.sleep(for: .seconds(20)); if !Task.isCancelled { revealed = nil } }
    }

    func hide() { hideTask?.cancel(); revealed = nil }

    func copy(_ e: KeyEntry) async {
        guard await unlock("copy your \(Provider.of(e.name).title) key") else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(e.value, forType: .string)
        pb.setString("", forType: .init("org.nspasteboard.ConcealedType"))   // asks clipboard managers not to keep it
        let change = pb.changeCount
        copiedChange = change
        show("Copied. Clipboard clears in 45 seconds")
        Task { try? await Task.sleep(for: .seconds(45)); if copiedChange == change { clearClipboard() } }
    }

    /// Clears the clipboard only if it still holds the key copied from here.
    func clearClipboard() {
        if let c = copiedChange, NSPasteboard.general.changeCount == c { NSPasteboard.general.clearContents() }
        copiedChange = nil
    }

    private func unlock(_ reason: String) async -> Bool {
        if Date() < unlockedUntil { return true }
        let ok = (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
        if ok { unlockedUntil = Date().addingTimeInterval(120) }
        return ok
    }

    private func show(_ text: String) {
        withAnimation(.snappy) { toast = text }
        toastTask?.cancel()
        toastTask = Task { try? await Task.sleep(for: .seconds(3)); if !Task.isCancelled { withAnimation(.snappy) { toast = nil } } }
    }
}
