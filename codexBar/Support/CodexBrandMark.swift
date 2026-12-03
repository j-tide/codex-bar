import AppKit

/// Official provider 16x16 menu bar marks normalized to matching 14 pt (87.5%) visual height.
enum CodexBrandMark {
    private static let canvasSize = NSSize(width: 16, height: 16)
    private static let openAIViewBox = CGRect(x: 21.460, y: 21.396, width: 137.090, height: 137.090)

    /// Official OpenAI vector mark (`https://openai.com/favicon.svg`), rendered as a monochrome template image.
    static let openAIMenuImage: NSImage = makeOpenAITemplateImage()

    /// Official Antigravity four-color gradient mark (`https://antigravity.google/assets/image/antigravity-logo.png`),
    /// cropped and resampled at 64x64 (@4x) with matching 14 pt visual height.
    static let antigravityMenuImage: NSImage = makeAntigravityImage()

    /// Kept for backward compatibility with existing callers/tests.
    static var menuImage: NSImage { openAIMenuImage }

    private static func makeOpenAITemplateImage() -> NSImage {
        let path = openAIPath()
        let image = NSImage(size: canvasSize, flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            defer { context.restoreGState() }

            let scaleX = rect.width / openAIViewBox.width
            let scaleY = rect.height / openAIViewBox.height
            context.translateBy(x: rect.minX, y: rect.minY)
            context.scaleBy(x: scaleX, y: scaleY)
            context.translateBy(x: -openAIViewBox.minX, y: -openAIViewBox.minY)

            context.setFillColor(NSColor.black.cgColor)
            context.addPath(path)
            context.fillPath(using: .evenOdd)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "OpenAI"
        return image
    }

    private static func makeAntigravityImage() -> NSImage {
        guard let data = Data(base64Encoded: antigravityPNG64Base64, options: .ignoreUnknownCharacters),
              let image = NSImage(data: data) else {
            preconditionFailure("Embedded Antigravity @4x PNG data must decode cleanly")
        }
        image.size = canvasSize
        image.isTemplate = false
        image.accessibilityDescription = "Antigravity"
        return image
    }

    private static func openAIPath() -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 75.91, y: 73.628))
        path.addLine(to: CGPoint(x: 75.91, y: 62.232))
        path.addCurve(to: CGPoint(x: 77.109, y: 60.072), control1: CGPoint(x: 75.91, y: 61.272), control2: CGPoint(x: 76.27, y: 60.552))
        path.addLine(to: CGPoint(x: 100.021, y: 46.878))
        path.addCurve(to: CGPoint(x: 110.697, y: 44.239), control1: CGPoint(x: 103.14, y: 45.078), control2: CGPoint(x: 106.859, y: 44.239))
        path.addCurve(to: CGPoint(x: 134.208, y: 67.271), control1: CGPoint(x: 125.091, y: 44.239), control2: CGPoint(x: 134.208, y: 55.396))
        path.addCurve(to: CGPoint(x: 134.088, y: 70.029), control1: CGPoint(x: 134.208, y: 68.11), control2: CGPoint(x: 134.208, y: 69.07))
        path.addLine(to: CGPoint(x: 110.336, y: 56.115))
        path.addCurve(to: CGPoint(x: 106.018, y: 56.115), control1: CGPoint(x: 108.897, y: 55.275), control2: CGPoint(x: 107.457, y: 55.275))
        path.addLine(to: CGPoint(x: 75.91, y: 73.627))
        path.closeSubpath()
        path.move(to: CGPoint(x: 129.409, y: 118.011))
        path.addLine(to: CGPoint(x: 129.409, y: 90.781))
        path.addCurve(to: CGPoint(x: 127.25, y: 87.062), control1: CGPoint(x: 129.409, y: 89.101), control2: CGPoint(x: 128.689, y: 87.901))
        path.addLine(to: CGPoint(x: 97.142, y: 69.55))
        path.addLine(to: CGPoint(x: 106.978, y: 63.912))
        path.addCurve(to: CGPoint(x: 109.377, y: 63.912), control1: CGPoint(x: 107.817, y: 63.432), control2: CGPoint(x: 108.537, y: 63.432))
        path.addLine(to: CGPoint(x: 132.289, y: 77.107))
        path.addCurve(to: CGPoint(x: 143.324, y: 97.019), control1: CGPoint(x: 138.887, y: 80.946), control2: CGPoint(x: 143.324, y: 89.102))
        path.addCurve(to: CGPoint(x: 129.409, y: 118.011), control1: CGPoint(x: 143.324, y: 106.135), control2: CGPoint(x: 137.927, y: 114.532))
        path.addLine(to: CGPoint(x: 129.409, y: 118.012))
        path.closeSubpath()
        path.move(to: CGPoint(x: 68.832, y: 94.021))
        path.addLine(to: CGPoint(x: 58.996, y: 88.263))
        path.addCurve(to: CGPoint(x: 57.796, y: 86.103), control1: CGPoint(x: 58.156, y: 87.783), control2: CGPoint(x: 57.796, y: 87.063))
        path.addLine(to: CGPoint(x: 57.796, y: 59.713))
        path.addCurve(to: CGPoint(x: 80.948, y: 37.163), control1: CGPoint(x: 57.796, y: 46.879), control2: CGPoint(x: 67.633, y: 37.163))
        path.addCurve(to: CGPoint(x: 94.624, y: 41.841), control1: CGPoint(x: 85.987, y: 37.163), control2: CGPoint(x: 90.664, y: 38.842))
        path.addLine(to: CGPoint(x: 70.993, y: 55.516))
        path.addCurve(to: CGPoint(x: 68.833, y: 59.235), control1: CGPoint(x: 69.553, y: 56.356), control2: CGPoint(x: 68.833, y: 57.555))
        path.addLine(to: CGPoint(x: 68.833, y: 94.022))
        path.addLine(to: CGPoint(x: 68.833, y: 94.02))
        path.closeSubpath()
        path.move(to: CGPoint(x: 90.005, y: 106.255))
        path.addLine(to: CGPoint(x: 75.91, y: 98.339))
        path.addLine(to: CGPoint(x: 75.91, y: 81.546))
        path.addLine(to: CGPoint(x: 90.005, y: 73.629))
        path.addLine(to: CGPoint(x: 104.099, y: 81.546))
        path.addLine(to: CGPoint(x: 104.099, y: 98.339))
        path.addLine(to: CGPoint(x: 90.005, y: 106.255))
        path.closeSubpath()
        path.move(to: CGPoint(x: 99.061, y: 142.722))
        path.addCurve(to: CGPoint(x: 85.386, y: 138.044), control1: CGPoint(x: 94.023, y: 142.722), control2: CGPoint(x: 89.345, y: 141.042))
        path.addLine(to: CGPoint(x: 109.017, y: 124.368))
        path.addCurve(to: CGPoint(x: 111.176, y: 120.65), control1: CGPoint(x: 110.456, y: 123.529), control2: CGPoint(x: 111.176, y: 122.33))
        path.addLine(to: CGPoint(x: 111.176, y: 85.863))
        path.addLine(to: CGPoint(x: 121.132, y: 91.62))
        path.addCurve(to: CGPoint(x: 122.332, y: 93.78), control1: CGPoint(x: 121.972, y: 92.1), control2: CGPoint(x: 122.332, y: 92.82))
        path.addLine(to: CGPoint(x: 122.332, y: 120.169))
        path.addCurve(to: CGPoint(x: 99.062, y: 142.721), control1: CGPoint(x: 122.332, y: 133.004), control2: CGPoint(x: 112.375, y: 142.721))
        path.addLine(to: CGPoint(x: 99.062, y: 142.722))
        path.closeSubpath()
        path.move(to: CGPoint(x: 70.631, y: 115.972))
        path.addLine(to: CGPoint(x: 47.72, y: 102.778))
        path.addCurve(to: CGPoint(x: 36.684, y: 82.865), control1: CGPoint(x: 41.121, y: 98.938), control2: CGPoint(x: 36.684, y: 90.782))
        path.addCurve(to: CGPoint(x: 50.718, y: 61.873), control1: CGPoint(x: 36.684, y: 73.629), control2: CGPoint(x: 42.202, y: 65.352))
        path.addLine(to: CGPoint(x: 50.718, y: 89.223))
        path.addCurve(to: CGPoint(x: 52.878, y: 92.941), control1: CGPoint(x: 50.718, y: 90.903), control2: CGPoint(x: 51.438, y: 92.102))
        path.addLine(to: CGPoint(x: 82.867, y: 110.334))
        path.addLine(to: CGPoint(x: 73.03, y: 115.972))
        path.addCurve(to: CGPoint(x: 70.631, y: 115.972), control1: CGPoint(x: 72.19, y: 116.452), control2: CGPoint(x: 71.47, y: 116.452))
        path.closeSubpath()
        path.move(to: CGPoint(x: 69.313, y: 135.645))
        path.addCurve(to: CGPoint(x: 45.801, y: 112.853), control1: CGPoint(x: 55.758, y: 135.645), control2: CGPoint(x: 45.801, y: 125.449))
        path.addCurve(to: CGPoint(x: 46.041, y: 109.974), control1: CGPoint(x: 45.801, y: 111.894), control2: CGPoint(x: 45.921, y: 110.934))
        path.addLine(to: CGPoint(x: 69.671, y: 123.649))
        path.addCurve(to: CGPoint(x: 73.991, y: 123.649), control1: CGPoint(x: 71.111, y: 124.489), control2: CGPoint(x: 72.551, y: 124.489))
        path.addLine(to: CGPoint(x: 104.099, y: 106.257))
        path.addLine(to: CGPoint(x: 104.099, y: 117.652))
        path.addCurve(to: CGPoint(x: 102.899, y: 119.812), control1: CGPoint(x: 104.099, y: 118.612), control2: CGPoint(x: 103.738, y: 119.332))
        path.addLine(to: CGPoint(x: 79.987, y: 133.006))
        path.addCurve(to: CGPoint(x: 69.312, y: 135.645), control1: CGPoint(x: 76.868, y: 134.806), control2: CGPoint(x: 73.15, y: 135.645))
        path.closeSubpath()
        path.move(to: CGPoint(x: 99.061, y: 149.919))
        path.addCurve(to: CGPoint(x: 128.451, y: 125.928), control1: CGPoint(x: 113.576, y: 149.919), control2: CGPoint(x: 125.691, y: 139.603))
        path.addCurve(to: CGPoint(x: 150.522, y: 97.018), control1: CGPoint(x: 141.885, y: 122.449), control2: CGPoint(x: 150.522, y: 109.854))
        path.addCurve(to: CGPoint(x: 140.446, y: 74.588), control1: CGPoint(x: 150.522, y: 88.622), control2: CGPoint(x: 146.924, y: 80.465))
        path.addCurve(to: CGPoint(x: 141.406, y: 67.031), control1: CGPoint(x: 141.046, y: 72.068), control2: CGPoint(x: 141.406, y: 69.549))
        path.addCurve(to: CGPoint(x: 111.417, y: 37.041), control1: CGPoint(x: 141.406, y: 49.878), control2: CGPoint(x: 127.491, y: 37.041))
        path.addCurve(to: CGPoint(x: 101.94, y: 38.601), control1: CGPoint(x: 108.178, y: 37.041), control2: CGPoint(x: 105.059, y: 37.521))
        path.addCurve(to: CGPoint(x: 80.948, y: 29.964), control1: CGPoint(x: 96.542, y: 33.323), control2: CGPoint(x: 89.105, y: 29.964))
        path.addCurve(to: CGPoint(x: 51.558, y: 53.955), control1: CGPoint(x: 66.433, y: 29.964), control2: CGPoint(x: 54.318, y: 40.28))
        path.addCurve(to: CGPoint(x: 29.488, y: 82.865), control1: CGPoint(x: 38.124, y: 57.435), control2: CGPoint(x: 29.488, y: 70.029))
        path.addCurve(to: CGPoint(x: 39.563, y: 105.296), control1: CGPoint(x: 29.488, y: 91.261), control2: CGPoint(x: 33.086, y: 99.418))
        path.addCurve(to: CGPoint(x: 38.603, y: 112.852), control1: CGPoint(x: 38.963, y: 107.815), control2: CGPoint(x: 38.603, y: 110.334))
        path.addCurve(to: CGPoint(x: 68.593, y: 142.841), control1: CGPoint(x: 38.603, y: 130.006), control2: CGPoint(x: 52.518, y: 142.841))
        path.addCurve(to: CGPoint(x: 78.069, y: 141.282), control1: CGPoint(x: 71.831, y: 142.841), control2: CGPoint(x: 74.95, y: 142.362))
        path.addCurve(to: CGPoint(x: 99.061, y: 149.919), control1: CGPoint(x: 83.466, y: 146.56), control2: CGPoint(x: 90.904, y: 149.919))
        path.closeSubpath()
        return path
    }

    private static let antigravityPNG64Base64 = """
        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
        """
}
