// Colors the app icons, so the installed web game and the native app can be
// told apart on one device: the web icon keeps the orange knot on a lighter
// blue, and the native (Flutter) icon has a blue knot on the dark background.
//
//   swift tools/icon-colors.swift   (from the repository root, on a Mac)
//
// Both come from tools/icon-plain-1024.png, the orange knot on the dark
// background. Its knot is the orange and brown pixels; the rest is background.
import AppKit

let source = NSImage(contentsOfFile: "tools/icon-plain-1024.png")!.cgImage(forProposedRect: nil, context: nil, hints: nil)!
let n = 1024, sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

enum Variant { case web, native }

func recolor(_ variant: Variant) -> CGImage {
  var px = [UInt8](repeating: 0, count: n * n * 4)
  let ctx = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: sRGB,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  ctx.draw(source, in: CGRect(x: 0, y: 0, width: n, height: n))
  for i in stride(from: 0, to: px.count, by: 4) {
    let c = NSColor(srgbRed: CGFloat(px[i]) / 255, green: CGFloat(px[i + 1]) / 255, blue: CGFloat(px[i + 2]) / 255, alpha: 1)
    var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
    c.getHue(&h, saturation: &s, brightness: &v, alpha: &a)
    let knot = s > 0.35 && (h < 60 / 360 || h > 345 / 360)
    let out: NSColor
    switch variant {
    case .web where !knot:
      // A lighter blue behind the orange knot.
      out = NSColor(hue: 192 / 360, saturation: min(1, s * 1.1), brightness: min(1, v * 1.35), alpha: 1)
    case .native where knot:
      // A blue knot, its outline kept nearly black so it stands off the background.
      out = v < 0.5 ? NSColor(hue: 200 / 360, saturation: 0.55, brightness: v * 0.45, alpha: 1)
        : NSColor(hue: 200 / 360, saturation: s * 0.8, brightness: min(1, v * 0.97), alpha: 1)
    default: continue
    }
    let o = out.usingColorSpace(.sRGB)!
    px[i] = UInt8(o.redComponent * 255); px[i + 1] = UInt8(o.greenComponent * 255); px[i + 2] = UInt8(o.blueComponent * 255)
  }
  return ctx.makeImage()!
}

// Writes the icon at `size` px, its art filling `art` px in the middle (the rest transparent).
func write(_ image: CGImage, _ path: String, size: Int, art: Int? = nil) {
  let alpha = art != nil
  let out = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB,
                      bitmapInfo: (alpha ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue)!
  out.interpolationQuality = .high
  let a = CGFloat(art ?? size), o = (CGFloat(size) - a) / 2
  out.draw(image, in: CGRect(x: o, y: o, width: a, height: a))
  try! NSBitmapImageRep(cgImage: out.makeImage()!).representation(using: .png, properties: [:])!
    .write(to: URL(fileURLWithPath: path))
}

let web = recolor(.web)
write(web, "web/icons/icon-192.png", size: 192)
write(web, "web/icons/icon-512.png", size: 512)
write(web, "web/icons/apple-touch-icon.png", size: 180)

let native = recolor(.native)
let ios = "flutter/ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-"
for (name, size) in [("20x20@1x", 20), ("20x20@2x", 40), ("20x20@3x", 60), ("29x29@1x", 29), ("29x29@2x", 58),
                     ("29x29@3x", 87), ("40x40@1x", 40), ("40x40@2x", 80), ("40x40@3x", 120), ("60x60@2x", 120),
                     ("60x60@3x", 180), ("76x76@1x", 76), ("76x76@2x", 152), ("83.5x83.5@2x", 167), ("1024x1024@1x", 1024)] {
  write(native, "\(ios)\(name).png", size: size)
}
let res = "flutter/android/app/src/main/res/mipmap-"
for (density, size) in [("mdpi", 48), ("hdpi", 72), ("xhdpi", 96), ("xxhdpi", 144), ("xxxhdpi", 192)] {
  write(native, "\(res)\(density)/ic_launcher.png", size: size)
  // Adaptive foreground: 108 dp, with the art in the middle 72 dp.
  write(native, "\(res)\(density)/ic_launcher_foreground.png", size: size * 9 / 4, art: size * 3 / 2)
}
