import AppKit

/// Provider-specific 16x16 monochrome template marks for the menu bar.
enum CodexBrandMark {
    static let openAIMenuImage: NSImage = makeTemplateImage(accessibilityDescription: "OpenAI") { context, rect in
        drawOpenAI(in: context, rect: rect)
    }

    static let antigravityMenuImage: NSImage = makeTemplateImage(accessibilityDescription: "Antigravity") { context, rect in
        drawAntigravity(in: context, rect: rect)
    }

    /// Kept for backward compatibility with existing callers/tests.
    static var menuImage: NSImage { openAIMenuImage }

    private static func makeTemplateImage(
        accessibilityDescription: String,
        draw: @escaping (CGContext, CGRect) -> Void
    ) -> NSImage {
        let image = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            draw(context, rect)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = accessibilityDescription
        return image
    }

    static func drawOpenAI(in context: CGContext, rect: CGRect, color: NSColor = .black) {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: rect.midX, y: rect.midY)
        context.scaleBy(x: rect.width / 16, y: rect.height / 16)
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(1.25)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        let apothem: CGFloat = 1.85
        let halfSide: CGFloat = 1.07
        let shoulderY: CGFloat = 3.85

        for index in 0..<6 {
            context.saveGState()
            context.rotate(by: CGFloat(index) * (.pi / 3))
            let path = CGMutablePath()
            path.move(to: CGPoint(x: -apothem, y: -halfSide))
            path.addLine(to: CGPoint(x: -apothem, y: shoulderY))
            path.addArc(
                center: CGPoint(x: 0, y: shoulderY),
                radius: apothem,
                startAngle: .pi,
                endAngle: 0,
                clockwise: true
            )
            path.addLine(to: CGPoint(x: apothem, y: halfSide))
            context.addPath(path)
            context.strokePath()
            context.restoreGState()
        }
    }

    static func drawAntigravity(in context: CGContext, rect: CGRect, color: NSColor = .black) {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: rect.minX, y: rect.minY)
        context.scaleBy(x: rect.width / 16, y: rect.height / 16)
        context.setStrokeColor(color.cgColor)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        let outer = CGMutablePath()
        outer.move(to: CGPoint(x: 2.6, y: 2.3))
        outer.addQuadCurve(to: CGPoint(x: 8.0, y: 13.7), control: CGPoint(x: 5.1, y: 9.8))
        outer.addQuadCurve(to: CGPoint(x: 13.4, y: 2.3), control: CGPoint(x: 10.9, y: 9.8))
        context.setLineWidth(1.7)
        context.addPath(outer)
        context.strokePath()

        let innerArch = CGMutablePath()
        innerArch.move(to: CGPoint(x: 4.9, y: 5.3))
        innerArch.addQuadCurve(to: CGPoint(x: 11.1, y: 5.3), control: CGPoint(x: 8.0, y: 9.2))
        context.setLineWidth(1.45)
        context.addPath(innerArch)
        context.strokePath()
    }
}
