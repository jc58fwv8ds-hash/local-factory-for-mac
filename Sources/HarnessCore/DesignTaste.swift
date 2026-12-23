import Foundation

/// The rules of a design, measured in a picture of it (2026-12-23: 「この…のデザインの雰囲気を取り入れて」 went to a model that sees,
/// which told what stood on the page and called the ground 「薄いグレー（またはオフホワイト）」; the plan made up every value, and the
/// page's own words went with it). Colours, lines, corners, shadow, letters and margins; none of the page's words or pictures.
public struct DesignTaste: Equatable, Sendable {
    /// A box with things in it. Lengths are in points of the picture's own layout.
    public struct Frame: Equatable, Sendable {
        public var face: TasteColor, line: TasteColor?, lineWidth: Double, radius: Double, inset: Double?, hasShadow: Bool
    }
    /// A filled block with words on it. `radiusShare` is of its height: 0.5 is a capsule.
    public struct Block: Equatable, Sendable {
        public var face: TasteColor, text: TasteColor, radiusShare: Double
    }

    public var ground: TasteColor
    public var text: TasteColor?
    public var frame: Frame?
    public var block: Block?
    public var accent: TasteColor?, accentShare = 0.0
    public var letters: TasteLetters?
    /// The largest words against the usual ones.
    public var headingRatio: Double?
    /// The margin at the side of a page or a phone, as a share of its width.
    public var margin: Double?
    public var isCentered: Bool?

    /// nil when the picture has no even ground (a photograph) or no words to go by.
    public static func measure(data: Data, lines: [VisualRecognizedLine]) -> DesignTaste? {
        TastePixels(data: data).flatMap { measure($0, lines: lines) }
    }

    static func measure(_ picture: TastePixels, lines: [VisualRecognizedLine]) -> DesignTaste? {
        let whole = TasteBox(left: 0, top: 0, right: picture.width, bottom: picture.height)
        let colors = picture.colors(in: whole, step: 2)
        let seen = Double(colors.reduce(0) { $0 + $1.count })
        guard let ground = colors.first?.color else { return nil }
        let even = colors.prefix(40).filter { $0.color.gap(ground) <= 3 }.reduce(0) { $0 + $1.count }
        let words = lines.compactMap { TasteWords($0, in: picture) }
        guard Double(even) >= 0.15 * seen, !words.isEmpty else { return nil }
        var taste = DesignTaste(ground: ground)
        let usual = words.map(\.height).sorted()[words.count / 2]
        let scale = pointScale(width: picture.width, height: picture.height)
        let areas = picture.areas(atLeast: max(400, picture.width * picture.height / 5_000)).filter {
            $0.isBlock && ($0.box.width < picture.width * 98 / 100 || $0.box.height < picture.height * 98 / 100)
        }
        // A filled block: much unlike the ground, with words on it. The one that stands out most.
        let blocks = areas.compactMap { area -> (area: TasteArea, words: TasteWords)? in
            guard area.color.difference(ground) >= 25, area.cutSides(in: picture.width, picture.height) == 0,
                  let on = words.first(where: { area.box.holds($0.box) }) else { return nil }
            return (area, on)
        }
        if let best = blocks.max(by: { weight($0.area, ground) < weight($1.area, ground) }) {
            let radius = best.area.radius(in: picture.width, picture.height) ?? 0
            taste.block = Block(face: best.area.color, text: best.words.ink,
                                radiusShare: min(0.5, radius < 2 ? 0 : radius / Double(min(best.area.box.height, best.area.box.width))))
        }
        // A frame: a box lighter or of the ground's own colour, high enough for more than one line.
        let frames = areas.filter { area in
            area.color.difference(ground) < 25 && Double(area.box.height) >= 2.5 * Double(usual) && area.box.width >= picture.width / 10
                && area.cutSides(in: picture.width, picture.height) < 2 && words.contains { area.box.holds($0.box) }
        }
        if let best = frames.max(by: { $0.count < $1.count }) {
            taste.frame = frame(best, words: words, picture: picture, scale: scale)
        }
        let plain = words.filter { word in !blocks.contains { $0.area.box.holds(word.box) } }
        taste.text = commonest(plain.isEmpty ? words : plain)
        if let accent = colors.first(where: { item in
            item.color.chroma >= 25 && item.color.difference(ground) >= 15 && Double(item.count) >= 0.002 * seen
                && (taste.frame?.line.map { $0.difference(item.color) >= 15 } ?? true) && (taste.block.map { $0.face.difference(item.color) >= 15 } ?? true) && (taste.text.map { $0.difference(item.color) >= 15 } ?? true)
        }) {
            taste.accent = accent.color
            taste.accentShare = Double(colors.filter { $0.color.difference(accent.color) <= 10 }.reduce(0) { $0 + $1.count }) / seen
        }
        taste.letters = TasteLetters.of(words, in: picture)
        if let largest = words.map(\.height).max(), usual > 0 { taste.headingRatio = Double(largest) / Double(usual) }
        if picture.height > picture.width { taste.margin = Double(words.map(\.box.left).sorted()[words.count / 5]) / Double(picture.width) }
        taste.isCentered = isCentered(plain)
        return taste
    }

    /// Lines below each other share their left edge or their middle; two of the same length tell nothing.
    private static func isCentered(_ words: [TasteWords]) -> Bool? {
        var (left, middle) = (0, 0)
        for (at, upper) in words.enumerated() {
            guard let lower = words[(at + 1)...].filter({ $0.box.top >= upper.box.bottom && $0.box.left < upper.box.right && $0.box.right > upper.box.left })
                .min(by: { $0.box.top < $1.box.top }), lower.box.top - upper.box.bottom < 3 * max(upper.height, lower.height) else { continue }
            let slack = max(upper.height, lower.height) / 2
            let edge = abs(upper.box.left - lower.box.left) <= slack
            let center = abs(upper.box.left + upper.box.right - lower.box.left - lower.box.right) <= 2 * slack
            if edge != center { if edge { left += 1 } else { middle += 1 } }
        }
        return left == middle ? nil : middle > left
    }

    private static func weight(_ area: TasteArea, _ ground: TasteColor) -> Double { area.color.difference(ground) * Double(area.count).squareRoot() }

    private static func commonest(_ words: [TasteWords]) -> TasteColor? {
        let groups = words.map { word in (word, words.filter { $0.ink.gap(word.ink) <= 24 }.reduce(0) { $0 + $1.box.width }) }
        guard let best = groups.max(by: { $0.1 < $1.1 })?.0 else { return nil }
        // Of the like ones the largest letters: small ones never reach their full colour.
        return words.filter { $0.ink.gap(best.ink) <= 24 }.max { $0.height < $1.height }?.ink
    }

    /// Pixels to a point: an iPhone's screenshot, a Mac's (twice as fine), or a printed page (A4, 595 points across).
    static func pointScale(width: Int, height: Int) -> Double {
        if height > width {
            if [750, 828].contains(width) { return 2 }
            if (1_080...1_340).contains(width), Double(height) / Double(width) > 1.9 { return 3 }
            return max(1, Double(width) / 595)
        }
        return width >= 2_200 ? 2 : 1
    }

    /// The line around a box, its corners, what is kept free inside it and whether a shadow lies below.
    private static func frame(_ area: TasteArea, words: [TasteWords], picture: TastePixels, scale: Double) -> Frame {
        let box = area.box
        let reach = max(12, Int(16 * scale))
        // Across an edge that is not cut off, from the box outwards, at five places.
        func outwards(_ side: Int, _ share: Double) -> [TasteColor]? {
            let (x, y) = (box.left + Int(share * Double(box.width)), box.top + Int(share * Double(box.height)))
            let path: [(Int, Int)] = (0..<reach).map { step in
                switch side {
                case 0: (x, box.bottom + step)
                case 1: (box.left - 1 - step, y)
                case 2: (box.right + step, y)
                default: (x, box.top - 1 - step)
                }
            }
            guard path.allSatisfy({ $0.0 >= 0 && $0.0 < picture.width && $0.1 >= 0 && $0.1 < picture.height }) else { return nil }
            return path.map { picture[$0.0, $0.1] }
        }
        var widths: [Double] = [], colors: [TasteColor] = [], slopes = 0, sides = 0
        for side in 0..<4 {
            for share in [0.3, 0.4, 0.5, 0.6, 0.7] {
                guard let path = outwards(side, share), let far = path.last else { continue }
                let run = path.prefix { $0.gap(far) > 5 }
                // A line is over within a few points and has one colour; a shadow fades step by step.
                let steps = Set(run.map { $0.gap(far) / 3 }).count
                if side == 0 { sides += 1; if Double(run.count) > 4 * scale, steps >= 4 { slopes += 1 } }
                guard Double(run.count) <= 4 * scale, let dark = run.max(by: { $0.gap(far) < $1.gap(far) }), dark.gap(area.color) > 8 else { continue }
                widths.append(run.reduce(0) { $0 + min(1, Double($1.gap(far)) / Double(max(1, dark.gap(far)))) })
                colors.append(dark)
            }
        }
        let isLined = widths.count >= 3
        let inside = words.filter { box.holds($0.box) }.map { min($0.box.left - box.left, box.right - $0.box.right) }.min()
        let radius = area.radius(in: picture.width, picture.height) ?? 0
        let width = isLined ? widths.sorted()[widths.count / 2] / scale : 0
        return Frame(face: area.color, line: isLined ? colors.sorted { $0.lab.0 < $1.lab.0 }[colors.count / 2] : nil,
                     lineWidth: width, radius: radius < 2 ? 0 : radius / scale + width,
                     inset: inside.map { Double($0) / scale }, hasShadow: sides > 0 && slopes * 2 > sides)
    }
}

/// One line of words: where its ink is, and in which colour on which.
struct TasteWords {
    var text: String
    var box: TasteBox
    var paper: TasteColor, ink: TasteColor
    var height: Int { box.height }

    init?(_ line: VisualRecognizedLine, in picture: TastePixels) {
        let (w, h) = (Double(picture.width), Double(picture.height))
        let around = TasteBox(left: max(0, Int(line.bounds.x * w)), top: max(0, Int((1 - line.bounds.y - line.bounds.height) * h)),
                              right: min(picture.width, Int((line.bounds.x + line.bounds.width) * w) + 1),
                              bottom: min(picture.height, Int((1 - line.bounds.y) * h) + 1))
        guard line.confidence >= 0.3, line.text.count >= 2, around.width >= 8, around.height >= 8 else { return nil }
        let colors = picture.colors(in: around)
        guard let paper = colors.first?.color else { return nil }
        // The ink: the hundredth of the pixels that is farthest from the paper.
        let total = colors.reduce(0) { $0 + $1.count }
        var left = max(6, total / 100), sum = (0, 0, 0), count = 0
        for item in colors.sorted(by: { $0.color.gap(paper) > $1.color.gap(paper) }) where left > 0 {
            let used = min(left, item.count)
            sum = (sum.0 + item.color.red * used, sum.1 + item.color.green * used, sum.2 + item.color.blue * used)
            left -= used; count += used
        }
        let ink = TasteColor(sum.0 / count, sum.1 / count, sum.2 / count)
        guard ink.gap(paper) >= 50 else { return nil }
        // The rows that have ink: the box recognized is higher than the letters.
        let rows = (around.top..<around.bottom).filter { y in
            stride(from: around.left, to: around.right, by: 1).contains { picture[$0, y].gap(paper) * 2 > ink.gap(paper) }
        }
        let columns = (around.left..<around.right).filter { x in
            stride(from: around.top, to: around.bottom, by: 1).contains { picture[x, $0].gap(paper) * 2 > ink.gap(paper) }
        }
        guard let top = rows.first, let bottom = rows.last, bottom - top >= 5, let left = columns.first, let right = columns.last else { return nil }
        (text, self.paper, self.ink) = (line.text, paper, ink)
        box = TasteBox(left: left, top: top, right: right + 1, bottom: bottom + 1)
    }
}
