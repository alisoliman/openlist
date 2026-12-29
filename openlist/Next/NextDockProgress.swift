import AppKit

/// The running app's Dock tile. Draw just the changing interior of the
/// Today ring, keeping the system-rendered squircle, rim and Dev label.
final class NXDockProgress: NSView {
    var fraction = 0.0

    override func draw(_ dirtyRect: NSRect) {
        guard let icon = NSApp.applicationIconImage else { return }
        Self.draw(icon: icon, fraction: fraction, in: bounds)
    }

    static func draw(icon: NSImage, fraction: Double, in rect: NSRect) {
        var proposed = rect
        guard let image = icon.cgImage(forProposedRect: &proposed, context: nil, hints: nil) else {
            icon.draw(in: rect)
            return
        }
        NSImage(cgImage: image, size: rect.size).draw(in: rect)

        // Use the rendered icon's gradient and ink. The Dev wedge is blue,
        // and a dark or tinted tile can differ from the window appearance.
        let pixels = NSBitmapImageRep(cgImage: image)
        func color(_ x: Double, _ y: Double) -> NSColor? {
            pixels.colorAt(x: Int(x * Double(pixels.pixelsWide)), y: Int(y * Double(pixels.pixelsHigh)))
        }
        // Sample outside the ring and clear of the Dev icon's label.
        guard let top = color(0.28, 0.32), let bottom = color(0.72, 0.68),
              let ink = color(0.58, 0.5), let gradient = NSGradient(starting: top, ending: bottom) else { return }

        // The Mac mask insets the icon artwork by 10% on each edge.
        // Openlist.icon has a 208pt wedge and 232pt inner rim at 1024pt.
        let unit = rect.width * 0.8 / 1024
        let centre = NSPoint(x: rect.midX, y: rect.midY)
        func disc(_ radius: CGFloat) -> NSBezierPath {
            NSBezierPath(ovalIn: NSRect(x: centre.x - radius, y: centre.y - radius, width: 2 * radius, height: 2 * radius))
        }
        gradient.draw(in: disc(222 * unit), angle: -70)
        guard fraction > 0 else { return }
        ink.setFill()
        let radius = 208 * unit
        if fraction >= 1 {
            disc(radius).fill()
        } else {
            let pie = NSBezierPath()
            pie.move(to: centre)
            pie.appendArc(withCenter: centre, radius: radius, startAngle: 90, endAngle: 90 - 360 * fraction, clockwise: true)
            pie.close()
            pie.fill()
        }
    }
}
