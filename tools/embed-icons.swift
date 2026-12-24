// Checks every logo in Icons/ and writes Sources/Core/BrandIconData.swift. Run it from the project folder after changing Icons/:
//   swiftc -swift-version 5 -parse-as-library tools/embed-icons.swift Sources/Core/{BrandIcons,BrandIconData,Provider}.swift -o build/embed-icons && ./build/embed-icons
// "x.svg" is the logo in its own colors. "x.mono.svg" is its single-color version, needed only when it's drawn differently.
import AppKit

@main enum EmbedIcons {
    static func main() throws {
        let folder = URL(fileURLWithPath: "Icons"), n = 256
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "svg" }
        var lines: [String] = []
        for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where !file.lastPathComponent.hasSuffix(".mono.svg") {
            let id = file.deletingPathExtension().lastPathComponent
            let color = try read(file), alone = folder.appendingPathComponent("\(id).mono.svg")
            let fit = try measure(color, .color, n, id)
            let mono = FileManager.default.fileExists(atPath: alone.path) ? try read(alone) : nil
            let monoFit = try mono.map { try measure($0, .mono, n, id) }
            let (dark, pale) = contrast(BrandMark(id: id, color: (fit, color)), n)
            var line = "\(id)|\(dark ? "D" : "")\(pale ? "P" : "")|\(text(fit))|\(color)"
            if let mono, let monoFit { line += "|\(text(monoFit))|\(mono)" }
            lines.append(line)
        }
        let out = "// Made by tools/embed-icons.swift from Icons/. Don't edit it by hand.\n// The logos belong to their owners; sources and licenses are in Icons/SOURCES.md.\nenum BrandIconData {\n    static let text = #\"\"\"\n"
            + lines.joined(separator: "\n") + "\n\"\"\"#\n}\n"
        try out.write(toFile: "Sources/Core/BrandIconData.swift", atomically: true, encoding: .utf8)
        print("\(lines.count) logos, \(out.utf8.count) bytes")
    }

    static func read(_ file: URL) throws -> String {
        let s = try String(contentsOf: file, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        do { _ = try BrandSVG(s) } catch { throw Failure(what: "\(file.lastPathComponent): \(error)") }
        guard !s.contains("|"), !s.contains("\n"), !s.contains("\"\"\"") else { throw Failure(what: "\(file.lastPathComponent): unexpected characters") }
        return s
    }

    struct Failure: Error { let what: String }

    /// Finds the ink, then picks a size: solid shapes look big, so they get less of the square than thin or wide ones.
    static func measure(_ svg: String, _ style: BrandStyle, _ n: Int, _ id: String) throws -> BrandMark.Fit {
        let box = try BrandSVG(svg).box, whole = BrandMark(id: id, color: (.init(ink: box, scale: 1), svg))
        guard let a = pixels(whole, style, n) else { throw Failure(what: "\(id): can't draw") }
        var x0 = n, x1 = -1, y0 = n, y1 = -1, ink = 0.0
        for y in 0..<n { for x in 0..<n { let v = a[(y * n + x) * 4 + 3]; if v > 8 { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y); ink += Double(v) / 255 } } }
        guard x1 >= x0 else { throw Failure(what: "\(id): empty") }
        let unit = max(box.width, box.height) / CGFloat(n), w = x1 - x0 + 1, h = y1 - y0 + 1
        let left = box.midX - unit * CGFloat(n) / 2, top = box.midY - unit * CGFloat(n) / 2
        let filled = ink / Double(max(w, h) * max(w, h))
        return .init(ink: CGRect(x: left + unit * CGFloat(x0), y: top + unit * CGFloat(y0), width: unit * CGFloat(w), height: unit * CGFloat(h)),
                     scale: min(1, max(0.76, 0.78 * pow(filled, -0.18))) * 0.98)
    }

    static func pixels(_ m: BrandMark, _ style: BrandStyle, _ n: Int) -> [UInt8]? {
        guard let image = m.bitmap(n, style), let data = image.dataProvider?.data as Data?, image.bytesPerRow == n * 4 else { return nil }
        return [UInt8](data)
    }

    /// Whether a noticeable part of the logo would be hard to see on a dark card, or on a light one.
    static func contrast(_ m: BrandMark, _ n: Int) -> (dark: Bool, pale: Bool) {
        guard let a = pixels(m, .color, n) else { return (false, false) }
        var all = 0.0, dark = 0.0, pale = 0.0
        func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        for i in stride(from: 0, to: a.count, by: 4) where a[i + 3] > 200 {
            let k = Double(a[i + 3]), l = 0.2126 * linear(Double(a[i]) / k) + 0.7152 * linear(Double(a[i + 1]) / k) + 0.0722 * linear(Double(a[i + 2]) / k)
            all += 1; if (l + 0.05) / 0.058 < 2.2 { dark += 1 }; if 1.05 / (l + 0.05) < 1.4 { pale += 1 }
        }
        return (dark > all * 0.1, pale > all * 0.5)
    }

    static func text(_ f: BrandMark.Fit) -> String {
        [f.ink.minX, f.ink.minY, f.ink.width, f.ink.height, f.scale].map { String(format: "%.4g", $0) }.joined(separator: " ")
    }
}
