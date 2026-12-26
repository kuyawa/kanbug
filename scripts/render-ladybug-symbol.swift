import AppKit

let arguments = CommandLine.arguments
guard arguments.count == 4,
      let canvas = Int(arguments[2]),
      let pointSize = Double(arguments[3])
else {
    fputs("usage: swift render-ladybug-symbol.swift OUTPUT.png CANVAS POINT_SIZE\n", stderr)
    exit(2)
}

guard let symbol = NSImage(systemSymbolName: "ladybug.fill", accessibilityDescription: nil),
      let image = symbol.withSymbolConfiguration(
          NSImage.SymbolConfiguration(pointSize: CGFloat(pointSize), weight: .semibold)
              .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
      )
else {
    fputs("Could not render the ladybug.fill SF Symbol.\n", stderr)
    exit(1)
}

guard let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: canvas,
    pixelsHigh: canvas,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
) else {
    fputs("Could not create the symbol bitmap.\n", stderr)
    exit(1)
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
NSGraphicsContext.current?.imageInterpolation = .high
let size = image.size
image.draw(in: NSRect(
    x: (CGFloat(canvas) - size.width) / 2,
    y: (CGFloat(canvas) - size.height) / 2,
    width: size.width,
    height: size.height
))
NSGraphicsContext.restoreGraphicsState()

guard let data = bitmap.representation(using: .png, properties: [:]) else {
    fputs("Could not encode the symbol bitmap.\n", stderr)
    exit(1)
}
try data.write(to: URL(fileURLWithPath: arguments[1]))
