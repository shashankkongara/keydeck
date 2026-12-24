import Foundation

struct KeyInfo: Codable, Equatable {
    var changed: Date?
    var lastTest: TestResult?
    var testedAt: Date?
    var label: String?      // the user's own name for the key
}

/// Dates and test results by key name. Never stores a value or anything derived from one.
struct KeyMeta {
    let url: URL
    static let maxLabel = 40, oldest = Date(timeIntervalSince1970: 946_684_800)     // the year 2000

    /// A missing or damaged file, or a damaged record in it, just means no history.
    func load() -> [String: KeyInfo] {
        guard let d = try? Data(contentsOf: url), let all = try? JSONDecoder().decode([String: Lenient].self, from: d) else { return [:] }
        return all.compactMapValues(\.info)
    }

    func save(_ all: [String: KeyInfo]) {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let d = try? e.encode(all) else { return }
        try? PrivateFile.write(d, to: url)
    }

    private struct Lenient: Decodable {
        let info: KeyInfo?
        init(from decoder: Decoder) throws {
            guard var i = try? KeyInfo(from: decoder) else { info = nil; return }
            // A damaged file must not break the screens that show these.
            func sane(_ d: Date?) -> Date? { d.flatMap { $0 > KeyMeta.oldest && $0.timeIntervalSinceNow < 86_400 ? $0 : nil } }
            i.changed = sane(i.changed); i.testedAt = sane(i.testedAt)
            let l = i.label.map { String($0.prefix(400).filter { !$0.isNewline }.prefix(KeyMeta.maxLabel)).trimmingCharacters(in: .whitespacesAndNewlines) }
            i.label = l?.isEmpty == true ? nil : l
            info = i
        }
    }
}
