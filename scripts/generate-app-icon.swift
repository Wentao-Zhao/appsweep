import AppKit
import Foundation

let outputPath = CommandLine.arguments.dropFirst().first ?? "Resources/AppIcon.icns"
let outputURL = URL(fileURLWithPath: outputPath)
let iconsetURL = outputURL
  .deletingPathExtension()
  .appendingPathExtension("iconset")

let fileManager = FileManager.default
try? fileManager.removeItem(at: iconsetURL)
try fileManager.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

let sizes: [(String, Int)] = [
  ("icon_16x16.png", 16),
  ("icon_16x16@2x.png", 32),
  ("icon_32x32.png", 32),
  ("icon_32x32@2x.png", 64),
  ("icon_128x128.png", 128),
  ("icon_128x128@2x.png", 256),
  ("icon_256x256.png", 256),
  ("icon_256x256@2x.png", 512),
  ("icon_512x512.png", 512),
  ("icon_512x512@2x.png", 1024),
]

for (filename, pixelSize) in sizes {
  let image = drawIcon(pixelSize: pixelSize)
  try writePNG(image, to: iconsetURL.appendingPathComponent(filename))
}

func drawIcon(pixelSize: Int) -> NSImage {
  let size = CGFloat(pixelSize)
  let image = NSImage(size: NSSize(width: size, height: size))

  image.lockFocus()
  defer { image.unlockFocus() }

  let scale = size / 1024
  func r(_ value: CGFloat) -> CGFloat { value * scale }

  NSColor.clear.setFill()
  NSRect(x: 0, y: 0, width: size, height: size).fill()

  let backgroundRect = NSRect(x: r(40), y: r(40), width: r(944), height: r(944))
  let backgroundPath = NSBezierPath(
    roundedRect: backgroundRect,
    xRadius: r(220),
    yRadius: r(220)
  )
  backgroundPath.addClip()

  let gradient = NSGradient(colors: [
    NSColor(calibratedRed: 0.50, green: 0.65, blue: 0.68, alpha: 1.0),
    NSColor(calibratedRed: 0.70, green: 0.60, blue: 0.72, alpha: 1.0),
    NSColor(calibratedRed: 0.78, green: 0.67, blue: 0.52, alpha: 1.0),
  ])
  gradient?.draw(in: backgroundPath, angle: 135)

  NSGraphicsContext.saveGraphicsState()
  let shadow = NSShadow()
  shadow.shadowColor = NSColor.black.withAlphaComponent(0.20)
  shadow.shadowBlurRadius = r(28)
  shadow.shadowOffset = NSSize(width: 0, height: -r(12))
  shadow.set()

  let cardRect = NSRect(x: r(235), y: r(250), width: r(470), height: r(540))
  let card = NSBezierPath(roundedRect: cardRect, xRadius: r(92), yRadius: r(92))
  NSColor(calibratedWhite: 0.98, alpha: 0.88).setFill()
  card.fill()
  NSGraphicsContext.restoreGraphicsState()

  NSColor(calibratedWhite: 1.0, alpha: 0.46).setStroke()
  card.lineWidth = r(8)
  card.stroke()

  let appTileRect = NSRect(x: r(310), y: r(570), width: r(130), height: r(130))
  let appTile = NSBezierPath(roundedRect: appTileRect, xRadius: r(32), yRadius: r(32))
  NSColor(calibratedRed: 0.42, green: 0.55, blue: 0.62, alpha: 0.95).setFill()
  appTile.fill()

  for (index, color) in [
    NSColor(calibratedRed: 0.78, green: 0.54, blue: 0.59, alpha: 1.0),
    NSColor(calibratedRed: 0.60, green: 0.70, blue: 0.60, alpha: 1.0),
    NSColor(calibratedRed: 0.55, green: 0.66, blue: 0.76, alpha: 1.0),
  ].enumerated() {
    color.setFill()
    let y = r(500 - CGFloat(index) * 82)
    let line = NSBezierPath(
      roundedRect: NSRect(x: r(310), y: y, width: r(310), height: r(26)),
      xRadius: r(13),
      yRadius: r(13)
    )
    line.fill()
  }

  drawBroom(scale: scale)

  return image
}

func drawBroom(scale: CGFloat) {
  func r(_ value: CGFloat) -> CGFloat { value * scale }

  NSGraphicsContext.saveGraphicsState()
  let transform = NSAffineTransform()
  transform.translateX(by: r(512), yBy: r(512))
  transform.rotate(byDegrees: -34)
  transform.translateX(by: -r(512), yBy: -r(512))
  transform.concat()

  let handle = NSBezierPath(
    roundedRect: NSRect(x: r(610), y: r(390), width: r(62), height: r(380)),
    xRadius: r(31),
    yRadius: r(31)
  )
  NSColor(calibratedRed: 0.48, green: 0.34, blue: 0.23, alpha: 1.0).setFill()
  handle.fill()

  let collar = NSBezierPath(
    roundedRect: NSRect(x: r(580), y: r(340), width: r(122), height: r(88)),
    xRadius: r(24),
    yRadius: r(24)
  )
  NSColor(calibratedRed: 0.34, green: 0.42, blue: 0.45, alpha: 1.0).setFill()
  collar.fill()

  let bristlePath = NSBezierPath()
  bristlePath.move(to: NSPoint(x: r(510), y: r(330)))
  bristlePath.line(to: NSPoint(x: r(770), y: r(330)))
  bristlePath.line(to: NSPoint(x: r(740), y: r(180)))
  bristlePath.line(to: NSPoint(x: r(680), y: r(245)))
  bristlePath.line(to: NSPoint(x: r(640), y: r(165)))
  bristlePath.line(to: NSPoint(x: r(600), y: r(245)))
  bristlePath.line(to: NSPoint(x: r(540), y: r(180)))
  bristlePath.close()
  NSColor(calibratedRed: 0.78, green: 0.64, blue: 0.38, alpha: 1.0).setFill()
  bristlePath.fill()

  NSColor(calibratedRed: 0.58, green: 0.44, blue: 0.25, alpha: 0.65).setStroke()
  bristlePath.lineWidth = r(10)
  bristlePath.stroke()

  NSGraphicsContext.restoreGraphicsState()
}

func writePNG(_ image: NSImage, to url: URL) throws {
  guard
    let tiff = image.tiffRepresentation,
    let bitmap = NSBitmapImageRep(data: tiff),
    let data = bitmap.representation(using: .png, properties: [:])
  else {
    throw NSError(domain: "AppSweepIcon", code: 1)
  }

  try data.write(to: url)
}

