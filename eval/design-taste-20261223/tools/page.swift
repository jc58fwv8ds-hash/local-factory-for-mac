import PDFKit
// page <file> <page number> <scale> <out.png> : the page as macOS shows it, in sRGB on white
let a = CommandLine.arguments, p = PDFDocument(url: URL(fileURLWithPath: a[1]))!.page(at: Int(a[2])! - 1)!, k = Double(a[3])!, b = p.bounds(for: .mediaBox)
let c = CGContext(data: nil, width: Int((b.width * k).rounded()), height: Int((b.height * k).rounded()), bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
c.setFillColor(.white); c.fill(CGRect(x: 0, y: 0, width: c.width, height: c.height)); c.scaleBy(x: k, y: k); p.draw(with: .mediaBox, to: c)
let o = CGImageDestinationCreateWithURL(URL(fileURLWithPath: a[4]) as CFURL, "public.png" as CFString, 1, nil)!
CGImageDestinationAddImage(o, c.makeImage()!, nil); print(CGImageDestinationFinalize(o), c.width, c.height)
