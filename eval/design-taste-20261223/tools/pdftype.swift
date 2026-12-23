import PDFKit
// pdftype <file> <page>... : every line of words with its font, size, colour, mean advance as a share of the size, and place
let a = CommandLine.arguments, d = PDFDocument(url: URL(fileURLWithPath: a[1]))!
for n in a[2...].compactMap({ Int($0) }) {
    let p = d.page(at: n - 1)!, h = p.bounds(for: .mediaBox).height
    print("== page \(n) \(p.bounds(for: .mediaBox).size)")
    for line in p.selection(for: p.bounds(for: .mediaBox))!.selectionsByLine() {
        guard let s = line.attributedString, s.length > 1, let f = s.attribute(.font, at: 0, effectiveRange: nil) as? NSFont else { continue }
        let c = (s.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor)?.usingColorSpace(.sRGB)
        let b = line.bounds(for: p), t = s.string.trimmingCharacters(in: .whitespacesAndNewlines)
        print(String(format: "x%.0f y%.0f w%.0f h%.0f  %@ %.1fpt  step %.2f  %@  %@", b.minX, h - b.maxY, b.width, b.height, f.fontName, f.pointSize,
                     b.width / Double(max(1, t.count)) / f.pointSize, c.map { String(format: "#%02X%02X%02X", Int(round($0.redComponent * 255)), Int(round($0.greenComponent * 255)), Int(round($0.blueComponent * 255))) } ?? "-", String(t.prefix(24))))
    }
}
