// Red pen marks as iOS Markup draws them (PencilKit, the same ink), on a full-size screenshot. No text, no coordinates.
// usage: ink <in.png> <out.png> <seed> <mark>…   mark: loop:cx,cy,rx,ry | arrow:x0,y0,x1,y1,x2,y2 (quadratic curve, head at the end)   points, @3x
import AppKit
import PencilKit
let a = CommandLine.arguments
let shot = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: a[1])))!
let size = CGSize(width: Double(shot.pixelsWide) / 3, height: Double(shot.pixelsHigh) / 3)
struct Seeded: RandomNumberGenerator { var s: UInt64; mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) } }
var random = Seeded(s: UInt64(a[3])!)
let red = NSColor(srgbRed: 1, green: 0.231, blue: 0.188, alpha: 1)
func stroke(_ points: [CGPoint]) -> PKStroke {
    let path = PKStrokePath(controlPoints: points.enumerated().map { i, p in
        PKStrokePoint(location: p, timeOffset: Double(i) * 0.02, size: CGSize(width: 4.5, height: 4.5), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
    }, creationDate: Date(timeIntervalSince1970: 0))
    return PKStroke(ink: PKInk(.pen, color: red), path: path)
}
/// A finger's unsteadiness: slow drift, not jitter.
func drift(_ n: Int, _ amount: Double) -> [Double] {
    let p = (0..<3).map { _ in Double.random(in: 0..<(2 * .pi), using: &random) }
    return (0..<n).map { i in let t = Double(i) / Double(n) * 2 * .pi; return amount * (0.6 * sin(t + p[0]) + 0.3 * sin(2 * t + p[1]) + 0.2 * sin(3 * t + p[2])) }
}
var strokes: [PKStroke] = []
for mark in a.dropFirst(4) {
    let kind = mark.prefix { $0 != ":" }, v = mark.drop { $0 != ":" }.dropFirst().split(separator: ",").map { Double($0)! }
    if kind == "loop" {
        let n = 64, start = -2.0 + Double.random(in: -0.3...0.3, using: &random), over = 2 * Double.pi + 0.35
        let dx = drift(n, 0.05 * v[2]), dy = drift(n, 0.10 * v[3])
        strokes.append(stroke((0..<n).map { i in
            let t = Double(i) / Double(n - 1), angle = start + over * t, grow = 1 + 0.05 * t   // the end runs a little outside the start
            return CGPoint(x: v[0] + v[2] * grow * cos(angle) + dx[i], y: v[1] + v[3] * grow * sin(angle) + dy[i])
        }))
    } else {
        let n = 24, d = drift(n, 1.2)
        let line = (0..<n).map { i -> CGPoint in
            let t = Double(i) / Double(n - 1), u = 1 - t
            return CGPoint(x: u * u * v[0] + 2 * u * t * v[2] + t * t * v[4] + d[i], y: u * u * v[1] + 2 * u * t * v[3] + t * t * v[5])
        }
        strokes.append(stroke(line))
        let end = line[n - 1], back = atan2(line[n - 5].y - end.y, line[n - 5].x - end.x)
        strokes.append(stroke([0.55, -0.5].flatMap { side -> [CGPoint] in
            let tip = CGPoint(x: end.x + 13 * cos(back + side), y: end.y + 13 * sin(back + side))
            let way = (0...6).map { k in CGPoint(x: tip.x + (end.x - tip.x) * Double(k) / 6, y: tip.y + (end.y - tip.y) * Double(k) / 6) }
            return side > 0 ? way : way.reversed()
        }))
    }
}
let ink = PKDrawing(strokes: strokes).image(from: CGRect(origin: .zero, size: size), scale: 3)
let out = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: shot.pixelsWide, pixelsHigh: shot.pixelsHigh, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: out)
let whole = NSRect(x: 0, y: 0, width: shot.pixelsWide, height: shot.pixelsHigh)
shot.draw(in: whole); ink.draw(in: whole); NSGraphicsContext.restoreGraphicsState()
try! out.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
