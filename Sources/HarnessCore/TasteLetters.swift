import Foundation

/// The kind of letters, told by their strokes: 明朝 and serif letters have thin level strokes and thick upright ones.
public struct TasteLetters: Equatable, Sendable {
    public var isSerif: Bool
    public var isHeadingBold: Bool, isBodyBold: Bool

    /// The thickness of the upright strokes (`stem`) and of the thin ones among the level (`bar`), as shares of the letters' size.
    struct Strokes: Equatable { var stem: Double, bar: Double }

    /// Measured on Hiragino, Yu, Helvetica, Avenir, Times, Georgia and others at 16 and 28 points (2026-12-24).
    static let serifRatio = 0.7, boldStem = 0.111

    static func of(_ words: [TasteWords], in picture: TastePixels) -> TasteLetters? {
        let measured = words.filter { $0.height >= 14 }.compactMap { word in strokes(of: word, in: picture).map { (word, $0) } }
        guard !measured.isEmpty else { return nil }
        let usual = words.map(\.height).sorted()[words.count / 2]
        let heads = measured.filter { Double($0.0.height) >= 1.25 * Double(usual) }, body = measured.filter { Double($0.0.height) < 1.25 * Double(usual) }
        // The larger letters show it best.
        let clear = measured.sorted { $0.0.height > $1.0.height }.prefix(max(3, measured.count / 2))
        let isSerif = middle(clear.map { $0.1.bar / $0.1.stem }) < serifRatio
        func stem(_ part: [(TasteWords, Strokes)]) -> Double? { part.isEmpty ? nil : middle(part.map(\.1.stem)) }
        let bold = boldStem
        let isBodyBold = (stem(body) ?? stem(heads) ?? 0) > bold
        let isHeadingBold = stem(heads).map { head in head > bold || stem(body).map { head > 1.25 * $0 } ?? false } ?? isBodyBold
        return TasteLetters(isSerif: isSerif, isHeadingBold: isHeadingBold, isBodyBold: isBodyBold)
    }

    /// The size of the letters from the height of their ink: a kanji fills it, 「Go」 only three quarters, 「so」 half.
    static func size(of word: TasteWords) -> Double {
        let text = word.text
        guard text.allSatisfy({ $0.isASCII || $0.isPunctuation }) else { return Double(word.height) / 0.92 }
        let up = text.contains { $0.isUppercase || $0.isNumber || "bdfhklt".contains($0) } ? 0.72 : 0.52
        return Double(word.height) / (up + (text.contains { "gjpqy,;()$".contains($0) } ? 0.2 : 0))
    }

    static func strokes(of word: TasteWords, in picture: TastePixels) -> Strokes? {
        let box = word.box, full = Double(word.ink.gap(word.paper)), size = size(of: word), longest = 0.28 * size
        func ink(_ x: Int, _ y: Int) -> Double { min(1, Double(picture[x, y].gap(word.paper)) / full) }
        // The widths of the runs of ink along lines; a run longer than a stroke is thick is a stroke seen lengthwise.
        func runs(_ lines: Range<Int>, _ along: Range<Int>, _ at: (Int, Int) -> Double) -> [Double] {
            var found: [Double] = []
            for line in lines {
                var width = 0.0, most = 0.0
                for step in along {
                    let value = at(line, step)
                    if value > 0.12 { width += value; most = max(most, value); continue }
                    if width > 0, width <= longest, most > 0.35 { found.append(width) }
                    (width, most) = (0, 0)
                }
            }
            return found
        }
        let upright = runs(box.top..<box.bottom, box.left..<box.right) { ink($1, $0) }
        let level = runs(box.left..<box.right, box.top..<box.bottom) { ink($0, $1) }
        guard upright.count >= 20, level.count >= 20 else { return nil }
        return Strokes(stem: middle(upright) / size, bar: level.sorted()[level.count * 3 / 10] / size)
    }

    static func middle(_ values: [Double]) -> Double { values.sorted()[values.count / 2] }
}
