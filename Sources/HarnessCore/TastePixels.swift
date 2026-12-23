import CoreGraphics
import Foundation
import ImageIO

/// A colour as the screen shows it.
public struct TasteColor: Hashable, Sendable {
    public var red: Int, green: Int, blue: Int

    public init(_ red: Int, _ green: Int, _ blue: Int) { (self.red, self.green, self.blue) = (red, green, blue) }

    public var hex: String { String(format: "#%02X%02X%02X", red, green, blue) }

    /// The biggest difference of a channel.
    func gap(_ other: TasteColor) -> Int { max(abs(red - other.red), abs(green - other.green), abs(blue - other.blue)) }

    /// CIE76: about 2 is the least an eye sees.
    func difference(_ other: TasteColor) -> Double {
        let (a, b) = (lab, other.lab)
        return ((a.0 - b.0) * (a.0 - b.0) + (a.1 - b.1) * (a.1 - b.1) + (a.2 - b.2) * (a.2 - b.2)).squareRoot()
    }

    var chroma: Double { let value = lab; return (value.1 * value.1 + value.2 * value.2).squareRoot() }

    var lab: (Double, Double, Double) {
        func linear(_ value: Int) -> Double {
            let c = Double(value) / 255
            return c > 0.04045 ? pow((c + 0.055) / 1.055, 2.4) : c / 12.92
        }
        func curve(_ t: Double) -> Double { t > 0.008856 ? cbrt(t) : 7.787 * t + 16 / 116 }
        let (r, g, b) = (linear(red), linear(green), linear(blue))
        let x = curve((0.4124 * r + 0.3576 * g + 0.1805 * b) / 0.95047), y = curve(0.2126 * r + 0.7152 * g + 0.0722 * b)
        let z = curve((0.0193 * r + 0.1192 * g + 0.9505 * b) / 1.08883)
        return (116 * y - 16, 500 * (x - y), 200 * (y - z))
    }
}

/// The pixels of a picture in sRGB, row by row from the top.
struct TastePixels {
    let width: Int, height: Int
    private let bytes: [UInt8]

    init?(data: Data) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        self.init(image: image)
    }

    init?(image: CGImage) {
        let (width, height) = (image.width, image.height)
        guard width >= 40, height >= 40, width * height <= 40_000_000, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        (self.width, self.height, self.bytes) = (width, height, bytes)
    }

    subscript(x: Int, y: Int) -> TasteColor {
        let at = (y * width + x) * 4
        return TasteColor(Int(bytes[at]), Int(bytes[at + 1]), Int(bytes[at + 2]))
    }

    /// The colours of a part, most frequent first.
    func colors(in box: TasteBox, step: Int = 1) -> [(color: TasteColor, count: Int)] {
        var counts: [Int: Int] = [:]
        for y in stride(from: max(0, box.top), to: min(height, box.bottom), by: step) {
            for x in stride(from: max(0, box.left), to: min(width, box.right), by: step) {
                let at = (y * width + x) * 4
                counts[Int(bytes[at]) << 16 | Int(bytes[at + 1]) << 8 | Int(bytes[at + 2]), default: 0] += 1
            }
        }
        return counts.sorted { ($0.value, $0.key) > ($1.value, $1.key) }
            .map { (TasteColor($0.key >> 16, $0.key >> 8 & 255, $0.key & 255), $0.value) }
    }

    /// The even areas of the picture: pixels next to each other whose colour is that of the first within a few steps.
    func areas(atLeast smallest: Int) -> [TasteArea] {
        var taken = [Bool](repeating: false, count: width * height)
        var found: [TasteArea] = []
        var queue: [Int] = []
        for start in 0..<(width * height) where !taken[start] {
            let seed = start * 4
            let (r, g, b) = (Int(bytes[seed]), Int(bytes[seed + 1]), Int(bytes[seed + 2]))
            queue.removeAll(keepingCapacity: true)
            queue.append(start); taken[start] = true
            var box = TasteBox(left: width, top: height, right: 0, bottom: 0)
            var next = 0
            while next < queue.count {
                let at = queue[next]; next += 1
                let (x, y) = (at % width, at / width)
                box = TasteBox(left: min(box.left, x), top: min(box.top, y), right: max(box.right, x + 1), bottom: max(box.bottom, y + 1))
                func visit(_ to: Int) {
                    guard !taken[to] else { return }
                    let p = to * 4
                    guard abs(Int(bytes[p]) - r) <= 5, abs(Int(bytes[p + 1]) - g) <= 5, abs(Int(bytes[p + 2]) - b) <= 5 else { return }
                    taken[to] = true; queue.append(to)
                }
                if x > 0 { visit(at - 1) }
                if x < width - 1 { visit(at + 1) }
                if y > 0 { visit(at - width) }
                if y < height - 1 { visit(at + width) }
            }
            guard queue.count >= smallest else { continue }
            var first = [Int](repeating: Int.max, count: box.height), last = [Int](repeating: -1, count: box.height)
            var counts: [Int: Int] = [:]
            for at in queue {
                let (x, y) = (at % width, at / width - box.top)
                first[y] = min(first[y], x); last[y] = max(last[y], x)
                counts[Int(bytes[at * 4]) << 16 | Int(bytes[at * 4 + 1]) << 8 | Int(bytes[at * 4 + 2]), default: 0] += 1
            }
            // The first pixel may be one of the edge's, half of the one colour and half of the other.
            let face = counts.max { ($0.value, $0.key) < ($1.value, $1.key) }?.key ?? 0
            found.append(TasteArea(color: TasteColor(face >> 16, face >> 8 & 255, face & 255), box: box, count: queue.count, first: first, last: last))
        }
        return found
    }
}

struct TasteBox: Equatable, Sendable {
    var left: Int, top: Int, right: Int, bottom: Int
    var width: Int { right - left }
    var height: Int { bottom - top }
    func holds(_ other: TasteBox) -> Bool { left <= other.left && top <= other.top && right >= other.right && bottom >= other.bottom }
}

/// One even area: its colour, the box around it, and where each of its rows begins and ends.
struct TasteArea {
    var color: TasteColor
    var box: TasteBox
    var count: Int
    var first: [Int], last: [Int]

    /// A rectangle, with whatever corners: its sides are straight over the middle half, but for the ends of a capsule.
    var isBlock: Bool {
        let slack = max(2, min(box.width, box.height) * 14 / 100)
        let middle = (box.height / 4)..<max(box.height / 4 + 1, box.height * 3 / 4)
        guard middle.allSatisfy({ first[$0] - box.left <= slack && box.right - 1 - last[$0] <= slack }) else { return false }
        return zip(first, last).reduce(0) { $0 + $1.1 - $1.0 + 1 } * 4 >= box.width * box.height * 3
    }

    /// At how many sides the picture ends it. A card may run out below; a bar or a column goes along two sides.
    func cutSides(in width: Int, _ height: Int) -> Int {
        [box.left <= 0, box.top <= 0, box.right >= width, box.bottom >= height].filter { $0 }.count
    }

    /// The radius of the corners that are not cut off by the picture's edge, from what each lacks of a square one.
    func radius(in width: Int, _ height: Int) -> Double? {
        let reach = min(box.width, box.height) / 2
        var found: [Double] = []
        for bottom in [false, true] where bottom ? box.bottom < height : box.top > 0 {
            for right in [false, true] where right ? box.right < width : box.left > 0 {
                var lack = 0
                for step in 0..<reach {
                    let row = bottom ? box.height - 1 - step : step
                    let gap = right ? box.right - 1 - last[row] : first[row] - box.left
                    if gap <= 0 { break }
                    lack += min(gap, reach)
                }
                // A round corner of radius r lacks (1 - π/4)r² and, along its edge, the half covered pixels: about 0.75r.
                found.append(((0.5625 + 0.8584 * Double(lack)).squareRoot() - 0.75) / 0.4292)
            }
        }
        // The corners of a design are alike; one that lacks more has something standing in it.
        return found.min()
    }
}
