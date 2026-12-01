import AppKit

let size = 1024
let rect = NSRect(x: 0, y: 0, width: size, height: size)
let image = NSImage(size: rect.size)

image.lockFocus()
guard let ctx = NSGraphicsContext.current?.cgContext else {
    exit(1)
}

// 1. Draw Background Drop Shadow for the squircle
let squircleRect = CGRect(x: 100, y: 100, width: 824, height: 824)
let cornerRadius: CGFloat = 185.0

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -20), blur: 35, color: NSColor(white: 0.0, alpha: 0.45).cgColor)
let shadowPath = CGPath(roundedRect: squircleRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
ctx.addPath(shadowPath)
ctx.setFillColor(NSColor(red: 0.08, green: 0.09, blue: 0.12, alpha: 1.0).cgColor)
ctx.fillPath()
ctx.restoreGState()

// 2. Base Squircle with Gradient
let squirclePath = CGPath(roundedRect: squircleRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
ctx.saveGState()
ctx.addPath(squirclePath)
ctx.clip()

// Deep Obsidian / Dark Slate Gradient
let colorSpace = CGColorSpaceCreateDeviceRGB()
let bgColors = [
    NSColor(red: 0.14, green: 0.16, blue: 0.22, alpha: 1.0).cgColor,
    NSColor(red: 0.07, green: 0.08, blue: 0.11, alpha: 1.0).cgColor
] as CFArray
if let bgGradient = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0]) {
    ctx.drawLinearGradient(bgGradient, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
}

// Subtle top highlight sheen
let sheenColors = [
    NSColor.white.withAlphaComponent(0.18).cgColor,
    NSColor.clear.cgColor
] as CFArray
if let sheenGradient = CGGradient(colorsSpace: colorSpace, colors: sheenColors, locations: [0.0, 0.4]) {
    ctx.drawLinearGradient(sheenGradient, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 600), options: [])
}

// 3. Inner Terminal Slate Card
let cardRect = CGRect(x: 180, y: 220, width: 664, height: 500)
let cardCornerRadius: CGFloat = 40.0
let cardPath = CGPath(roundedRect: cardRect, cornerWidth: cardCornerRadius, cornerHeight: cardCornerRadius, transform: nil)

// Card Drop Shadow
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 25, color: NSColor(white: 0.0, alpha: 0.6).cgColor)
ctx.addPath(cardPath)
ctx.setFillColor(NSColor(red: 0.04, green: 0.05, blue: 0.07, alpha: 0.95).cgColor)
ctx.fillPath()
ctx.restoreGState()

// Card Surface & Subtle Border
ctx.saveGState()
ctx.addPath(cardPath)
ctx.clip()

let cardColors = [
    NSColor(red: 0.09, green: 0.10, blue: 0.14, alpha: 0.98).cgColor,
    NSColor(red: 0.05, green: 0.06, blue: 0.08, alpha: 0.98).cgColor
] as CFArray
if let cardGradient = CGGradient(colorsSpace: colorSpace, colors: cardColors, locations: [0.0, 1.0]) {
    ctx.drawLinearGradient(cardGradient, start: CGPoint(x: 512, y: 720), end: CGPoint(x: 512, y: 220), options: [])
}

// Window Header Dots (Mac traffic lights)
let dotY: CGFloat = 665
let dotRadius: CGFloat = 11
let dotStartX: CGFloat = 225
let dotSpacing: CGFloat = 34

let dots: [(color: NSColor, x: CGFloat)] = [
    (NSColor(red: 1.0, green: 0.37, blue: 0.34, alpha: 0.9), dotStartX),
    (NSColor(red: 1.0, green: 0.74, blue: 0.18, alpha: 0.9), dotStartX + dotSpacing),
    (NSColor(red: 0.15, green: 0.79, blue: 0.37, alpha: 0.9), dotStartX + dotSpacing * 2)
]

for d in dots {
    ctx.setFillColor(d.color.cgColor)
    ctx.fillEllipse(in: CGRect(x: d.x - dotRadius, y: dotY - dotRadius, width: dotRadius * 2, height: dotRadius * 2))
}

// Header separator line
ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.08).cgColor)
ctx.setLineWidth(1.5)
ctx.move(to: CGPoint(x: 180, y: 635))
ctx.addLine(to: CGPoint(x: 844, y: 635))
ctx.strokePath()

// 4. Large Glowing Command Prompt ( >_ )
let promptPath = CGMutablePath()

// Chevron >
promptPath.move(to: CGPoint(x: 245, y: 535))
promptPath.addLine(to: CGPoint(x: 345, y: 440))
promptPath.addLine(to: CGPoint(x: 245, y: 345))

ctx.setShadow(offset: .zero, blur: 20, color: NSColor(red: 0.0, green: 0.85, blue: 0.95, alpha: 0.8).cgColor)
ctx.setStrokeColor(NSColor(red: 0.0, green: 0.85, blue: 0.95, alpha: 1.0).cgColor)
ctx.setLineWidth(28)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
ctx.addPath(promptPath)
ctx.strokePath()

// Cursor _
let cursorPath = CGMutablePath()
cursorPath.move(to: CGPoint(x: 395, y: 345))
cursorPath.addLine(to: CGPoint(x: 545, y: 345))

ctx.setShadow(offset: .zero, blur: 20, color: NSColor(red: 0.16, green: 0.88, blue: 0.55, alpha: 0.8).cgColor)
ctx.setStrokeColor(NSColor(red: 0.16, green: 0.88, blue: 0.55, alpha: 1.0).cgColor)
ctx.setLineWidth(28)
ctx.setLineCap(.round)
ctx.addPath(cursorPath)
ctx.strokePath()

ctx.restoreGState() // Exit card clip

// Card outer border stroke
ctx.addPath(cardPath)
ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.12).cgColor)
ctx.setLineWidth(2.0)
ctx.strokePath()

ctx.restoreGState() // Exit squircle clip

// Squircle outer border stroke
ctx.addPath(squirclePath)
ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.18).cgColor)
ctx.setLineWidth(2.5)
ctx.strokePath()

image.unlockFocus()

// Save iconset
let fm = FileManager.default
let iconsetDir = "\(fm.currentDirectoryPath)/AppIcon.iconset"
try? fm.removeItem(atPath: iconsetDir)
try? fm.createDirectory(atPath: iconsetDir, withIntermediateDirectories: true)

let sizes: [(name: String, px: Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff) else {
    exit(2)
}

for item in sizes {
    let resized = NSImage(size: NSSize(width: item.px, height: item.px))
    resized.lockFocus()
    bitmap.draw(in: NSRect(x: 0, y: 0, width: item.px, height: item.px), from: rect, operation: .copy, fraction: 1.0, respectFlipped: true, hints: nil)
    resized.unlockFocus()
    
    if let rTiff = resized.tiffRepresentation,
       let rRep = NSBitmapImageRep(data: rTiff),
       let pngData = rRep.representation(using: .png, properties: [:]) {
        try? pngData.write(to: URL(fileURLWithPath: "\(iconsetDir)/\(item.name)"))
    }
}

print("Iconset generated successfully!")
