import AppKit

/// 選單列圖示：底下圓點是這台 Mac 的狀態，上面兩路分別是家裡的網路與公司 VPN。
/// 兩路用固定的藍、青，圓點用狀態色，並加一圈對比色，避免在選單列裡淡掉。
enum StatusIcon {
    static let homeColor = NSColor(srgbRed: 0.16, green: 0.45, blue: 1, alpha: 1)
    static let vpnColor = NSColor(srgbRed: 0.0, green: 0.74, blue: 0.66, alpha: 1)

    static func color(for phase: StatusPhase) -> NSColor {
        switch phase {
        case .vpnDown:
            return NSColor(srgbRed: 0.55, green: 0.58, blue: 0.66, alpha: 1)
        case .fullTunnel:
            return NSColor(srgbRed: 1, green: 0.55, blue: 0.05, alpha: 1)
        case .healthy:
            return NSColor(srgbRed: 0.16, green: 0.78, blue: 0.28, alpha: 1)
        case .needsReapply, .checkFailed:
            return NSColor(srgbRed: 0.95, green: 0.22, blue: 0.18, alpha: 1)
        }
    }

    static func image(for phase: StatusPhase, side: CGFloat = 20) -> NSImage {
        let size = NSSize(width: side, height: side)
        let image = NSImage(size: size, flipped: false) { rect in
            let dark = NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            draw(in: rect, status: color(for: phase), onDark: dark)
            return true
        }
        image.isTemplate = false
        return image
    }

    private static func draw(in rect: NSRect, status: NSColor, onDark: Bool) {
        let side = min(rect.width, rect.height)
        func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
            NSPoint(x: rect.minX + x / 20 * side, y: rect.minY + y / 20 * side)
        }

        let root = point(10, 3.6)
        let joint = point(10, 9.4)
        let home = point(2.6, 17.2)
        let vpn = point(17.4, 17.2)
        let stroke = 2.7 / 20 * side
        let halo = onDark
            ? NSColor.white.withAlphaComponent(0.92)
            : NSColor.black.withAlphaComponent(0.55)

        strokeLine(from: root, to: joint, width: stroke, color: status, halo: halo)
        strokeLine(from: joint, to: home, width: stroke, color: homeColor, halo: halo)
        strokeLine(from: joint, to: vpn, width: stroke, color: vpnColor, halo: halo)

        fillDot(at: home, radius: 1.7 / 20 * side, color: homeColor, halo: halo)
        fillDot(at: vpn, radius: 1.7 / 20 * side, color: vpnColor, halo: halo)
        fillDot(at: root, radius: 3.3 / 20 * side, color: status, halo: halo)
    }

    private static func strokeLine(from start: NSPoint, to end: NSPoint, width: CGFloat, color: NSColor, halo: NSColor) {
        let path = NSBezierPath()
        path.lineWidth = width
        path.lineCapStyle = .round
        path.move(to: start)
        path.line(to: end)
        let outline = path.copy() as! NSBezierPath
        outline.lineWidth = width + max(1.1, width * 0.45)
        halo.setStroke()
        outline.stroke()
        color.setStroke()
        path.stroke()
    }

    private static func fillDot(at center: NSPoint, radius: CGFloat, color: NSColor, halo: NSColor) {
        let outline = NSBezierPath(ovalIn: NSRect(
            x: center.x - radius - 0.7,
            y: center.y - radius - 0.7,
            width: (radius + 0.7) * 2,
            height: (radius + 0.7) * 2
        ))
        halo.setFill()
        outline.fill()
        let dot = NSBezierPath(ovalIn: NSRect(
            x: center.x - radius,
            y: center.y - radius,
            width: radius * 2,
            height: radius * 2
        ))
        color.setFill()
        dot.fill()
    }
}
