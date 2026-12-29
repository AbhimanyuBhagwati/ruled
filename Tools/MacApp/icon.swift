import AppKit
import CoreGraphics

// Puts the app's icon on a rounded tile the way Mac icons are: 824 points of 1024, with a soft shadow.
// Usage: swift Tools/MacApp/icon.swift IN.png OUT.png

let arguments = CommandLine.arguments
guard arguments.count == 3, let picture = NSImage(contentsOfFile: arguments[1]) else { fatalError("usage: icon.swift IN.png OUT.png") }
var whole = CGRect(origin: .zero, size: picture.size)
guard let art = picture.cgImage(forProposedRect: &whole, context: nil, hints: nil) else { fatalError("the icon could not be read") }

let side = 1024, tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let c = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
c.interpolationQuality = .high
let shape = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)
c.saveGState()
c.setShadow(offset: CGSize(width: 0, height: -12), blur: 26, color: CGColor(gray: 0, alpha: 0.3))
c.addPath(shape)
c.setFillColor(CGColor(gray: 1, alpha: 1))
c.fillPath()
c.restoreGState()
c.addPath(shape)
c.clip()
c.draw(art, in: tile)

let out = NSBitmapImageRep(cgImage: c.makeImage()!)
try! out.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: arguments[2]))
