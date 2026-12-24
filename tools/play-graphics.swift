// Graphics for the Google Play listing, in flutter/store/google-play/:
//
//   swift tools/play-graphics.swift [phone screenshots...]   (from the repository root, on a Mac)
//
// - icon-512.png: the Android icon, full square (Play rounds the corners itself).
// - feature-graphic.png: 1024x500, the banner at the top of the listing.
// - tv-banner.png: 1280x720, for Android TV. Its screenshots, tv-N.png, come from
//   flutter/tool/tv_screenshots.dart.
// - phone-N.png: each screenshot given, padded with the game's background to
//   Play's limit of 2:1 (a Pixel 8 Pro's 1344x2992 is taller than that).
// Uses the green Android icon drawn by tools/icon.swift.
import AppKit

let out = "flutter/store/google-play"
try! FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
let icon = NSImage(contentsOfFile: "flutter/android/app/src/main/ic_launcher-playstore.png")!
let page = NSColor(srgbRed: 0x09 / 255, green: 0x1d / 255, blue: 0x27 / 255, alpha: 1)  // kBackground

func png(_ size: NSSize, alpha: Bool = false, _ draw: () -> Void) -> Data {
  let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
  NSGraphicsContext.current!.imageInterpolation = .high
  draw()
  NSGraphicsContext.restoreGraphicsState()
  var image = rep.cgImage!
  if !alpha { // Play wants opaque graphics
    let flat = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                         space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    flat.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    image = flat.makeImage()!
  }
  return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
}

func write(_ data: Data, _ name: String) {
  try! data.write(to: URL(fileURLWithPath: "\(out)/\(name)"))
  print("\(out)/\(name)")
}

write(png(NSSize(width: 512, height: 512)) { icon.draw(in: NSRect(x: 0, y: 0, width: 512, height: 512)) }, "icon-512.png")

/// The icon, the name and a line about it, in the middle of a graphic this wide and high.
func banner(_ width: CGFloat, _ height: CGFloat, scale: CGFloat = 1) -> Data {
  png(NSSize(width: width, height: height)) {
  NSGradient(colors: [NSColor(srgbRed: 0x1a / 255, green: 0x4a / 255, blue: 0x60 / 255, alpha: 1), page])!
    .draw(in: NSRect(x: 0, y: 0, width: width, height: height), angle: -90)
  let place = NSAffineTransform()
  place.translateX(by: (width - 1024 * scale) / 2, yBy: (height - 500 * scale) / 2)
  place.scale(by: scale)
  place.concat()
  let tile = NSRect(x: 96, y: 90, width: 320, height: 320)
  NSGraphicsContext.saveGraphicsState()
  let shadow = NSShadow()
  shadow.shadowColor = NSColor(white: 0, alpha: 0.45)
  shadow.shadowOffset = NSSize(width: 0, height: -8)
  shadow.shadowBlurRadius = 24
  shadow.set()
  NSBezierPath(roundedRect: tile, xRadius: 72, yRadius: 72).fill()
  NSGraphicsContext.restoreGraphicsState()
  NSGraphicsContext.saveGraphicsState()
  NSBezierPath(roundedRect: tile, xRadius: 72, yRadius: 72).addClip()
  icon.draw(in: tile)
  NSGraphicsContext.restoreGraphicsState()
  ("Monkey Fist" as NSString).draw(at: NSPoint(x: 476, y: 236), withAttributes: [
    .font: NSFont.systemFont(ofSize: 92, weight: .bold),
    .foregroundColor: NSColor(srgbRed: 0xef / 255, green: 0xf8 / 255, blue: 0xf6 / 255, alpha: 1),
  ])
  ("Tap the ropes. Untangle the knot." as NSString).draw(at: NSPoint(x: 480, y: 178), withAttributes: [
    .font: NSFont.systemFont(ofSize: 34, weight: .medium),
    .foregroundColor: NSColor(srgbRed: 0xf5 / 255, green: 0xbd / 255, blue: 0x69 / 255, alpha: 1),
  ])
  }
}
write(banner(1024, 500), "feature-graphic.png")
write(banner(1280, 720, scale: 1.2), "tv-banner.png")

for (n, path) in CommandLine.arguments.dropFirst().enumerated() {
  let shot = NSImage(contentsOfFile: path)!
  let rep = shot.representations.first!
  let w = Double(rep.pixelsWide), h = Double(rep.pixelsHigh)
  let size = NSSize(width: max(w, ceil(h / 2)), height: max(h, ceil(w / 2)))
  write(png(size) {
    page.setFill()
    NSRect(origin: .zero, size: size).fill()
    shot.draw(in: NSRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h))
  }, "phone-\(n + 1).png")
}
