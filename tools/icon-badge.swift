// Marks the Flutter app's icons with the Flutter logo, so the native build can
// be told apart from the installed web app on one device. The web icon stays
// plain. (The ios-swift and android-kotlin branches badge their ports too.)
//
//   swift tools/icon-badge.swift   (from the repository root, on a Mac)
//
// The source is tools/icon-plain-1024.png, the plain knot. The badge sits in the
// empty lower left, inside the circle Android's round masks keep.
import AppKit

let base = NSImage(contentsOfFile: "tools/icon-plain-1024.png")!
let plain = base.cgImage(forProposedRect: nil, context: nil, hints: nil)!

enum Badge { case flutter }

func rgb(_ hex: UInt32) -> CGColor {
  CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}

func polygon(_ g: CGContext, _ points: [(CGFloat, CGFloat)], _ color: CGColor) {
  g.beginPath(); g.move(to: CGPoint(x: points[0].0, y: points[0].1))
  for p in points.dropFirst() { g.addLine(to: CGPoint(x: p.0, y: p.1)) }
  g.closePath(); g.setFillColor(color); g.fillPath()
}

// Draws the badge on the 1024 px icon, in a context whose y axis points down.
func drawBadge(_ g: CGContext, _ badge: Badge) {
  let tile = CGRect(x: 135, y: 625, width: 270, height: 270)
  let shape = CGPath(roundedRect: tile, cornerWidth: 62, cornerHeight: 62, transform: nil)
  g.saveGState()
  g.setShadow(offset: CGSize(width: 0, height: 10), blur: 28, color: CGColor(gray: 0, alpha: 0.55))
  g.addPath(shape); g.setFillColor(rgb(0xFFFFFF)); g.fillPath()
  g.restoreGState()
  g.saveGState(); g.addPath(shape); g.clip()
  switch badge {
  case .flutter:
    // The Flutter mark, in a 166 by 208 box.
    let k: CGFloat = 1.0, ox = tile.midX - 83 * k, oy = tile.midY - 104 * k
    func p(_ x: CGFloat, _ y: CGFloat) -> (CGFloat, CGFloat) { (ox + x * k, oy + y * k) }
    polygon(g, [p(37.7, 128.9), p(9.8, 101), p(100.4, 10.4), p(155.9, 10.4)], rgb(0x54C5F8))
    polygon(g, [p(100.4, 101.6), p(155.9, 101.6), p(107.9, 149.6), p(80.15, 121.85)], rgb(0x54C5F8))
    polygon(g, [p(80.15, 121.85), p(155.9, 197.6), p(100.4, 197.6), p(52.4, 149.6)], rgb(0x01579B))
    polygon(g, [p(80.15, 121.85), p(107.9, 149.6), p(80.15, 177.35), p(52.4, 149.6)], rgb(0x29B6F6))
  }
  g.restoreGState()
}

// Renders the badged icon at `size`, with the art filling `art` px in the
// middle (the rest transparent), and writes a PNG.
func write(_ badge: Badge, _ path: String, size: Int, art: Int? = nil, alpha: Bool = false) {
  let full = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  full.draw(plain, in: CGRect(x: 0, y: 0, width: 1024, height: 1024))
  full.translateBy(x: 0, y: 1024); full.scaleBy(x: 1, y: -1)
  drawBadge(full, badge)
  let image = full.makeImage()!
  let info = alpha ? CGImageAlphaInfo.premultipliedLast.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue
  let out = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info)!
  out.interpolationQuality = .high
  let a = CGFloat(art ?? size), o = (CGFloat(size) - a) / 2
  out.draw(image, in: CGRect(x: o, y: o, width: a, height: a))
  let rep = NSBitmapImageRep(cgImage: out.makeImage()!)
  try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

let ios = "flutter/ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-"
for (name, size) in [("20x20@1x", 20), ("20x20@2x", 40), ("20x20@3x", 60), ("29x29@1x", 29), ("29x29@2x", 58),
                     ("29x29@3x", 87), ("40x40@1x", 40), ("40x40@2x", 80), ("40x40@3x", 120), ("60x60@2x", 120),
                     ("60x60@3x", 180), ("76x76@1x", 76), ("76x76@2x", 152), ("83.5x83.5@2x", 167), ("1024x1024@1x", 1024)] {
  write(.flutter, "\(ios)\(name).png", size: size)
}
let res = "flutter/android/app/src/main/res/mipmap-"
for (density, size) in [("mdpi", 48), ("hdpi", 72), ("xhdpi", 96), ("xxhdpi", 144), ("xxxhdpi", 192)] {
  write(.flutter, "\(res)\(density)/ic_launcher.png", size: size)
  // Adaptive foreground: 108 dp, with the art in the middle 72 dp.
  write(.flutter, "\(res)\(density)/ic_launcher_foreground.png", size: size * 9 / 4, art: size * 3 / 2, alpha: true)
}
