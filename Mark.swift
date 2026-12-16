// The YabaiBar mark: three tiled windows (one tall on the left, two stacked on the right). The app icon and the
// menu bar glyph are drawn from the same shapes so they match.
import AppKit

enum Mark {
    /// windows in a unit square, y up, with a gap between them
    static func windows(gap g: CGFloat) -> [CGRect] {
        [CGRect(x: 0, y: 0, width: 0.56 - g / 2, height: 1),
         CGRect(x: 0.56 + g / 2, y: 0.5 + g / 2, width: 0.44 - g / 2, height: 0.5 - g / 2),
         CGRect(x: 0.56 + g / 2, y: 0, width: 0.44 - g / 2, height: 0.5 - g / 2)]
    }

    /// menu bar glyph (template): filled when on, outlines when off, left window only filled when paused
    static func menuBar(on: Bool, paused: Bool) -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            let box = CGRect(x: 2, y: 3, width: 14, height: 12)
            for (i, w) in windows(gap: 0.14).enumerated() {
                let r = CGRect(x: box.minX + w.minX * box.width, y: box.minY + w.minY * box.height,
                               width: w.width * box.width, height: w.height * box.height)
                let path = NSBezierPath(roundedRect: r.insetBy(dx: 0.6, dy: 0.6), xRadius: 1.6, yRadius: 1.6)
                NSColor.black.set()
                if on || (paused && i == 0) { path.fill() } else { path.lineWidth = 1.2; path.stroke() }
            }
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = on ? "yabai on" : "yabai off"
        return img
    }

    /// the app icon at any size (macOS icon grid: 824 pt tile on a 1024 canvas)
    static func drawIcon(_ size: CGFloat) {
        let s = size / 1024
        let tile = CGRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
        let shape = NSBezierPath(roundedRect: tile, xRadius: 185 * s, yRadius: 185 * s)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow(); shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
        shadow.shadowBlurRadius = 20 * s; shadow.shadowOffset = NSSize(width: 0, height: -8 * s); shadow.set()
        NSColor.black.setFill(); shape.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGradient(starting: NSColor(red: 0.36, green: 0.42, blue: 1.0, alpha: 1), ending: NSColor(red: 0.20, green: 0.13, blue: 0.62, alpha: 1))!
            .draw(in: shape, angle: -90)
        let box = tile.insetBy(dx: 150 * s, dy: 170 * s)
        for (i, w) in windows(gap: 0.07).enumerated() {
            let r = CGRect(x: box.minX + w.minX * box.width, y: box.minY + w.minY * box.height,
                           width: w.width * box.width, height: w.height * box.height)
            let p = NSBezierPath(roundedRect: r, xRadius: 34 * s, yRadius: 34 * s)
            NSColor.white.withAlphaComponent(i == 0 ? 1 : 0.82).setFill(); p.fill()
            // title bar dots on each window
            for d in 0..<3 {
                let c = NSRect(x: r.minX + (26 + CGFloat(d) * 30) * s, y: r.maxY - 46 * s, width: 18 * s, height: 18 * s)
                NSColor(red: 0.28, green: 0.25, blue: 0.75, alpha: i == 0 ? 0.55 : 0.4).setFill()
                NSBezierPath(ovalIn: c).fill()
            }
        }
    }
}
