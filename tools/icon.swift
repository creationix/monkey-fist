// Draws the app icons: the monkey fist knot in one color per platform, so they
// can be told apart when more than one is installed: orange for the web game,
// blue for iPhone and iPad, green for Android, purple for Mac and Windows. The
// landing page's platform cards use the same four. Change the art here and rerun:
//
//   swift tools/icon.swift   (from the repository root, on a Mac)
//
// The knot is an isometric cube with three rope bands on each face. Each band
// bulges, rounded, past one edge, and its flat end meets the next face. A short
// tail leaves the bottom corner. Points are computed on the 1024 px canvas, so
// outlines keep one width. Everything stays within 40% of the icon's width from
// the center: the safe zone of maskable web icons and Android's round masks.
import AppKit

struct Palette { let top, left, right, stripe, outline, backgroundTop, backgroundBottom: String }

let web = Palette(top: "#ffad48", left: "#ff9a2c", right: "#ef861c", stripe: "#d26f0c", outline: "#5c2600",
                  backgroundTop: "#1a5469", backgroundBottom: "#071821")
let native = Palette(top: "#a6e0ff", left: "#74c9fa", right: "#55b3ef", stripe: "#2f8fcf", outline: "#06121a",
                     backgroundTop: "#10303f", backgroundBottom: "#03090d")
let green = Palette(top: "#8ff5d8", left: "#4ee6bd", right: "#2fd0a5", stripe: "#17a881", outline: "#04140f",
                    backgroundTop: "#0e3530", backgroundBottom: "#020a08")
let purple = Palette(top: "#dccbff", left: "#bb9fff", right: "#a283f5", stripe: "#7d5ad8", outline: "#0f0820",
                     backgroundTop: "#271d4a", backgroundBottom: "#06040d")

typealias Point = (x: Double, y: Double)
func f(_ v: Double) -> String { String(format: "%.1f", v) }

/// `favicon`: the knot alone for a browser tab: no tail, no background, a heavier
/// outline and no stripes, cropped close, so it holds its shape at 16 px.
func svg(_ c: Palette, favicon: Bool = false) -> String {
  let L = 290.0, front: Point = (512, 430) // the cube's edge length and its front corner
  let e1: Point = (cos(.pi / 6), -0.5), e2: Point = (-cos(.pi / 6), -0.5), e3: Point = (0, 1)
  let stroke = L * 0.052 * (favicon ? 1.9 : 1)
  // A point on a face: `a` along a band (0 at the shared edge, 1 at the bulging
  // edge) and `b` across the bands (0 to 1).
  func at(_ along: Point, _ across: Point, _ a: Double, _ b: Double) -> Point {
    (front.x + L * (a * along.x + b * across.x), front.y + L * (a * along.y + b * across.y))
  }
  var art = ""
  // The tail, behind the cube and as thick as a band.
  if !favicon {
  let w = L * 0.27, s: Point = (front.x, front.y + L * 0.8), e: Point = (front.x + L * 0.3, front.y + L * 1.42)
  let tail = "M\(f(s.x)) \(f(s.y)) C\(f(s.x - L * 0.02)) \(f(s.y + L * 0.35)) \(f(e.x - L * 0.2)) \(f(e.y - L * 0.05)) \(f(e.x)) \(f(e.y))"
  art += "<path d=\"\(tail)\" fill=\"none\" stroke=\"\(c.outline)\" stroke-width=\"\(f(w + stroke))\" stroke-linecap=\"round\"/>"
  art += "<path d=\"\(tail)\" fill=\"none\" stroke=\"\(c.left)\" stroke-width=\"\(f(w - stroke))\" stroke-linecap=\"round\"/>"
  art += "<path d=\"\(tail)\" fill=\"none\" stroke=\"\(c.stripe)\" stroke-width=\"\(f(w * 0.6))\" stroke-dasharray=\"\(f(stroke * 0.75)) \(f(L * 0.09))\" stroke-dashoffset=\"\(f(-L * 0.25))\" opacity=\"0.75\"/>"
  }
  // The faces: (band direction, stacking direction, fill) for the top, left and right.
  for (along, across, fill) in [(e1, e2, c.top), (e2, e3, c.left), (e3, e1, c.right)] {
    for k in 0..<3 {
      let b0 = Double(k) / 3, b1 = Double(k + 1) / 3, mid = (b0 + b1) / 2
      var band: [Point] = [at(along, across, 0, b0), at(along, across, 1, b0)]
      for i in 1..<24 { // the rounded end: half an ellipse past the edge
        let t = Double(i) / 24 * .pi
        band.append(at(along, across, 1 + 0.1 * sin(t), mid - (1.0 / 6) * cos(t)))
      }
      band += [at(along, across, 1, b1), at(along, across, 0, b1)]
      let d = "M" + band.map { "\(f($0.x)) \(f($0.y))" }.joined(separator: " L") + "Z"
      art += "<path d=\"\(d)\" fill=\"\(fill)\" stroke=\"\(c.outline)\" stroke-width=\"\(f(stroke))\" stroke-linejoin=\"round\"/>"
      for j in 0..<(favicon ? 0 : 5) { // stripes: the rope's twist
        let a = 0.14 + Double(j) * 0.18
        let p = at(along, across, a - 0.035, b0 + 0.075), q = at(along, across, a + 0.035, b1 - 0.075)
        art += "<line x1=\"\(f(p.x))\" y1=\"\(f(p.y))\" x2=\"\(f(q.x))\" y2=\"\(f(q.y))\" stroke=\"\(c.stripe)\" stroke-width=\"\(f(stroke * 0.75))\" stroke-linecap=\"round\" opacity=\"0.75\"/>"
      }
    }
  }
  if favicon {
    return "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"178 96 668 668\">\(art)</svg>"
  }
  return """
  <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">\
  <defs><linearGradient id="bg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="\(c.backgroundTop)"/>\
  <stop offset="1" stop-color="\(c.backgroundBottom)"/></linearGradient></defs>\
  <rect width="1024" height="1024" fill="url(#bg)"/>\(art)</svg>
  """
}

// Renders the icon at `size` px, its art filling `art` px in the middle (the rest
// transparent), and writes a PNG. Full-size icons are opaque, as iOS requires.
func write(_ svg: String, _ path: String, size: Int, art: Int? = nil) {
  let image = NSImage(data: Data(svg.utf8))!
  let alpha = art != nil
  let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                             samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
  NSGraphicsContext.current!.imageInterpolation = .high
  let a = Double(art ?? size), o = (Double(size) - a) / 2
  image.draw(in: NSRect(x: o, y: o, width: a, height: a))
  NSGraphicsContext.restoreGraphicsState()
  var out = rep.cgImage!
  if !alpha { // flatten: drop the alpha channel
    let flat = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                         space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    flat.draw(out, in: CGRect(x: 0, y: 0, width: size, height: size))
    out = flat.makeImage()!
  }
  try! NSBitmapImageRep(cgImage: out).representation(using: .png, properties: [:])!
    .write(to: URL(fileURLWithPath: path))
}

let webIcon = svg(web)
write(webIcon, "web/icons/icon-192.png", size: 192)
write(webIcon, "web/icons/icon-512.png", size: 512)
write(webIcon, "web/icons/apple-touch-icon.png", size: 180)

// Favicons: the orange knot alone. favicon.svg for browsers that take SVG, and
// favicon.ico (16, 32 and 48 px) at the root, which browsers ask for by themselves.
let faviconSVG = svg(web, favicon: true)
try! faviconSVG.write(toFile: "web/icons/favicon.svg", atomically: true, encoding: .utf8)

let nativeIcon = svg(native), androidIcon = svg(green), desktopIcon = svg(purple)
let ios = "flutter/ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-"
for (name, size) in [("20x20@1x", 20), ("20x20@2x", 40), ("20x20@3x", 60), ("29x29@1x", 29), ("29x29@2x", 58),
                     ("29x29@3x", 87), ("40x40@1x", 40), ("40x40@2x", 80), ("40x40@3x", 120), ("60x60@2x", 120),
                     ("60x60@3x", 180), ("76x76@1x", 76), ("76x76@2x", 152), ("83.5x83.5@2x", 167), ("1024x1024@1x", 1024)] {
  write(nativeIcon, "\(ios)\(name).png", size: size)
}
let res = "flutter/android/app/src/main/res/mipmap-"
for (density, size) in [("mdpi", 48), ("hdpi", 72), ("xhdpi", 96), ("xxhdpi", 144), ("xxxhdpi", 192)] {
  write(androidIcon, "\(res)\(density)/ic_launcher.png", size: size)
  // Adaptive foreground: 108 dp, with the art in the middle 72 dp.
  write(androidIcon, "\(res)\(density)/ic_launcher_foreground.png", size: size * 9 / 4, art: size * 3 / 2)
}
// Google Play's 512 px listing icon, which tools/play-graphics.swift also uses.
write(androidIcon, "flutter/android/app/src/main/ic_launcher-playstore.png", size: 512)

// Desktop icons: the art in a rounded square on a transparent canvas. macOS
// draws it at 824 of 1024 px with a soft shadow; Windows nearly fills the canvas.
func rounded(_ svg: String, size: Int, side fraction: Double, shadow: Bool) -> Data {
  let s = Double(size), side = s * fraction, inset = (s - side) / 2
  let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  let rect = CGRect(x: inset, y: inset + (shadow ? s * 10 / 1024 : 0), width: side, height: side)
  let shape = CGPath(roundedRect: rect, cornerWidth: side * 0.225, cornerHeight: side * 0.225, transform: nil)
  if shadow {
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 10 / 1024), blur: s * 20 / 1024, color: CGColor(gray: 0, alpha: 0.3))
    ctx.addPath(shape); ctx.setFillColor(CGColor(gray: 0, alpha: 1)); ctx.fillPath()
    ctx.restoreGState()
  }
  ctx.addPath(shape); ctx.clip()
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
  NSImage(data: Data(svg.utf8))!.draw(in: rect)
  NSGraphicsContext.restoreGraphicsState()
  return NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
}
for size in [16, 32, 64, 128, 256, 512, 1024] {
  try! rounded(desktopIcon, size: size, side: 824 / 1024, shadow: true)
    .write(to: URL(fileURLWithPath: "flutter/macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_\(size).png"))
}

// An .ico file: PNG images, one per size, as Windows and browsers read them.
func ico(_ images: [(size: Int, png: Data)]) -> Data {
  func le16(_ v: Int) -> [UInt8] { [UInt8(v & 255), UInt8(v >> 8 & 255)] }
  func le32(_ v: Int) -> [UInt8] { le16(v & 0xFFFF) + le16(v >> 16) }
  var data = Data([0, 0, 1, 0, UInt8(images.count), 0])
  var offset = 6 + 16 * images.count
  for (size, png) in images {
    data += [UInt8(size % 256), UInt8(size % 256), 0, 0] + le16(1) + le16(32) + le32(png.count) + le32(offset)
    offset += png.count
  }
  for (_, png) in images { data += png }
  return data
}

// Windows: the app's icon, at each size Windows asks for.
try! ico([16, 24, 32, 48, 64, 128, 256].map { ($0, rounded(desktopIcon, size: $0, side: 0.94, shadow: false)) })
  .write(to: URL(fileURLWithPath: "flutter/windows/runner/resources/app_icon.ico"))

// The favicon's .ico, beside favicon.svg: the knot alone on transparency.
func transparent(_ svg: String, size: Int) -> Data {
  let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                             samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
  NSGraphicsContext.current!.imageInterpolation = .high
  NSImage(data: Data(svg.utf8))!.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
  NSGraphicsContext.restoreGraphicsState()
  return rep.representation(using: .png, properties: [:])!
}
try! ico([16, 32, 48].map { ($0, transparent(faviconSVG, size: $0)) })
  .write(to: URL(fileURLWithPath: "favicon.ico"))

// iOS launch screen: the native icon, 120 points, centred on the game's
// background (ios/Runner/Base.lproj/LaunchScreen.storyboard).
for (suffix, scale) in [("", 1), ("@2x", 2), ("@3x", 3)] {
  try! rounded(nativeIcon, size: 120 * scale, side: 1, shadow: false)
    .write(to: URL(fileURLWithPath: "flutter/ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage\(suffix).png"))
}

// The landing page's platform cards: one knot color each.
write(svg(web), "site/icon-web.png", size: 256)
write(nativeIcon, "site/icon-app.png", size: 256)
write(androidIcon, "site/icon-android.png", size: 256)
write(desktopIcon, "site/icon-desktop.png", size: 256)
