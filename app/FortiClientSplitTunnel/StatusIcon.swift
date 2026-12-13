import AppKit

/// 選單列圖示：底下是這台 Mac，上面分成兩路（家裡的網路、公司 VPN）。
/// 形狀固定，顏色跟著狀態走。
enum StatusIcon {
    static func color(for phase: StatusPhase) -> NSColor {
        switch phase {
        case .vpnDown:
            return .systemGray
        case .fullTunnel:
            return .systemOrange
        case .healthy:
            return .systemGreen
        case .needsReapply, .checkFailed:
            return .systemRed
        }
    }

    static func image(for phase: StatusPhase, side: CGFloat = 18) -> NSImage {
        image(color: color(for: phase), side: side)
    }

    static func image(color: NSColor, side: CGFloat) -> NSImage {
        let size = NSSize(width: side, height: side)
        let image = NSImage(size: size, flipped: false) { rect in
            draw(in: rect, color: color)
            return true
        }
        image.isTemplate = false
        return image
    }

    private static func draw(in rect: NSRect, color: NSColor) {
        let scale = min(rect.width, rect.height) / 18
        func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
            NSPoint(x: rect.midX + (x - 9) * scale, y: rect.midY + (y - 9) * scale)
        }

        let root = point(9, 3.5)
        let joint = point(9, 8.4)
        let home = point(3.5, 14.5)
        let vpn = point(14.5, 14.5)

        let path = NSBezierPath()
        path.lineWidth = 1.7 * scale
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.move(to: root)
        path.line(to: joint)
        path.line(to: home)
        path.move(to: joint)
        path.line(to: vpn)
        color.setStroke()
        path.stroke()

        color.setFill()
        let node = 1.7 * scale
        for center in [root, home, vpn] {
            NSBezierPath(ovalIn: NSRect(
                x: center.x - node,
                y: center.y - node,
                width: node * 2,
                height: node * 2
            )).fill()
        }
    }
}
