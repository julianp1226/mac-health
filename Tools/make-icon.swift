import AppKit
import SwiftUI

let size = 1024
let outputPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.png"

let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
let context = NSGraphicsContext(bitmapImageRep: bitmap)!.cgContext
let space = CGColorSpaceCreateDeviceRGB()

func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> CGColor {
    CGColor(colorSpace: space, components: [red / 255, green / 255, blue / 255, 1])!
}

let tileColor = color(28, 28, 30)
let pulseColor = color(48, 209, 88)

let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
context.addPath(RoundedRectangle(cornerRadius: 186, style: .continuous).path(in: tile).cgPath)
context.setFillColor(tileColor)
context.fillPath()

let pulse = [
    CGPoint(x: 205, y: 512), CGPoint(x: 362, y: 512), CGPoint(x: 408, y: 440), CGPoint(x: 474, y: 722),
    CGPoint(x: 548, y: 302), CGPoint(x: 612, y: 566), CGPoint(x: 654, y: 512), CGPoint(x: 819, y: 512),
]
context.setStrokeColor(pulseColor)
context.setLineWidth(46)
context.setLineCap(.round)
context.setLineJoin(.round)
context.addLines(between: pulse)
context.strokePath()

try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outputPath))
print("Wrote \(outputPath)")
