import AppKit

enum RingIcon {
    static let diameter: CGFloat = 24

    static func make(service: Service, weekly: Double?, inner: Double?,
                     idealWeekly: Double?, idealInner: Double?) -> NSImage {
        let size = NSSize(width: diameter, height: diameter)
        return NSImage(size: size, flipped: false) { _ in
            let center = NSPoint(x: size.width / 2, y: size.height / 2)
            let outerRadius: CGFloat = 9.7
            let innerRadius: CGFloat = 6.8
            ring(center, radius: outerRadius, width: 1.55, remaining: weekly)
            ring(center, radius: innerRadius, width: 1.45, remaining: inner)
            if let idealWeekly {
                drawMarker(at: center, fraction: idealWeekly, radius: outerRadius)
            }
            if let idealInner {
                drawMarker(at: center, fraction: idealInner, radius: innerRadius)
            }
            ServiceLogo.draw(service, in: NSRect(x: center.x - 5, y: center.y - 5, width: 10, height: 10))
            return true
        }
    }

    private static func drawMarker(at center: NSPoint, fraction: Double, radius: CGFloat) {
        let angle = CGFloat.pi / 2 - fraction * 2 * .pi
        let direction = NSPoint(x: cos(angle), y: sin(angle))
        let start = radius - 1.45
        let end = radius + 1.45
        let tick = NSBezierPath()
        tick.move(to: NSPoint(x: center.x + direction.x * start, y: center.y + direction.y * start))
        tick.line(to: NSPoint(x: center.x + direction.x * end, y: center.y + direction.y * end))
        tick.lineWidth = 2.65
        NSColor.black.withAlphaComponent(0.65).setStroke()
        tick.stroke()
        tick.lineWidth = 1.65
        NSColor.white.setStroke()
        tick.stroke()
    }

    private static func ring(_ center: NSPoint, radius: CGFloat, width: CGFloat, remaining: Double?) {
        let box = NSRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius)
        let track = NSBezierPath(ovalIn: box)
        track.lineWidth = width
        NSColor.secondaryLabelColor.withAlphaComponent(0.54).setStroke()
        track.stroke()
        guard let remaining else { return }

        let color: NSColor = remaining <= 0 ? .systemRed
            : remaining <= 0.20 ? adaptive(light: 0x986400, dark: 0xFFD25F)
            : adaptive(light: 0x008850, dark: 0x39E68E)
        color.setStroke()
        if remaining <= 0 || remaining >= 1 {
            track.stroke()
        } else {
            let arc = NSBezierPath()
            arc.lineWidth = width
            arc.lineCapStyle = .round
            arc.appendArc(withCenter: center, radius: radius, startAngle: 90,
                          endAngle: 90 - CGFloat(min(1, remaining)) * 360, clockwise: true)
            arc.stroke()
        }
    }

    private static func adaptive(light: UInt32, dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat((rgb >> 16) & 255) / 255,
                           green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        }
    }
}

enum ServiceLogo {
    private static let bundle = Bundle.main.url(forResource: "IAUsageBar_UsageBar", withExtension: "bundle")
        .flatMap(Bundle.init(url:)) ?? Bundle.module
    private static let chatGPT = load("ChatGPT", extension: "png")
    private static let claude = load("Claude", extension: "svg")

    static func image(for service: Service, size: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            draw(service, in: rect)
            return true
        }
    }

    static func draw(_ service: Service, in rect: NSRect) {
        guard let logo = service == .codex ? chatGPT : claude else { return }
        if service == .codex, let context = NSGraphicsContext.current?.cgContext {
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            logo.draw(in: rect)
            context.setBlendMode(.sourceIn)
            context.setFillColor(NSColor.labelColor.cgColor)
            context.fill(rect)
            context.endTransparencyLayer()
        } else {
            logo.draw(in: rect)
        }
    }

    private static func load(_ name: String, extension fileExtension: String) -> NSImage? {
        bundle.url(forResource: name, withExtension: fileExtension, subdirectory: "Logos")
            .flatMap(NSImage.init(contentsOf:))
    }
}
