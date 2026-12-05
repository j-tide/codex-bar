import AppKit
import SwiftUI

enum PopupSpacing {
    static let compact: CGFloat = 4
    static let regular: CGFloat = 8
    static let section: CGFloat = 12
    static let block: CGFloat = 16
}

/// Both rows use the same column metric; borders cannot drift with their contents.
enum PopupLayout {
    static let width: CGFloat = 736
    static let columnWidth: CGFloat = (width - 1) / 2
    static let insightsHeight: CGFloat = 210
    static var activityHeight: CGFloat {
        min(372, max(220, (NSScreen.main?.visibleFrame.height ?? 800) - 310))
    }
    static let background = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: 0.145, green: 0.153, blue: 0.173, alpha: 1)
            : NSColor(red: 0.973, green: 0.977, blue: 0.985, alpha: 1)
    })
    static let accent = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: 0.510, green: 0.718, blue: 1, alpha: 1) : .systemBlue
    })
    static let plan = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: 0.780, green: 0.659, blue: 0.961, alpha: 1) : .systemPurple
    })
    static let sidebar = Color.primary.opacity(0.025)
}

struct PopupSection<Accessories: View, Content: View>: View {
    let title: String
    let spacing: CGFloat
    @ViewBuilder var accessories: () -> Accessories
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            HStack(spacing: 7) {
                Text(title).font(.system(size: 13, weight: .medium)).fixedSize()
                accessories()
            }
            .frame(height: 25)
            content()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

private struct PopupLiveUpdatesKey: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues {
    var popupLiveUpdates: Bool {
        get { self[PopupLiveUpdatesKey.self] }
        set { self[PopupLiveUpdatesKey.self] = newValue }
    }
}
