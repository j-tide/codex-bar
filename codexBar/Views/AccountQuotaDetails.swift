import SwiftUI

struct AccountQuotaSection: Identifiable {
    struct Reading: Identifiable {
        let id: String
        let label: String?
        let usedPercent: Double?
        let resetAt: Date?
    }

    struct Pin {
        let title: String
        let name: String
        let symbol: String
        let tint: Color
        let isSelected: Bool
        let select: () -> Void
    }

    let id: String
    var pin: Pin?
    let readings: [Reading]

    static func window(_ label: String?, usedPercent: Double?, resetAt: Date?) -> Self {
        let id = label ?? ""
        return Self(id: id, readings: [.init(id: id, label: label, usedPercent: usedPercent, resetAt: resetAt)])
    }
}

struct AccountQuotaDetails: View {
    let sections: [AccountQuotaSection]
    let now: Date
    let reveal: CGFloat

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .topLeading),
                            count: min(2, max(1, sections.count)))
        LazyVGrid(columns: columns, spacing: 7) {
            ForEach(sections) { section in
                VStack(alignment: .leading, spacing: 4) {
                    if let pin = section.pin { groupHeader(pin) }
                    ForEach(section.readings) { reading in
                        AccountQuotaBar(label: reading.label, groupName: section.pin?.name,
                                        usedPercent: reading.usedPercent, resetAt: reading.resetAt,
                                        now: now, reveal: reveal)
                    }
                }
            }
        }
    }

    private func groupHeader(_ pin: AccountQuotaSection.Pin) -> some View {
        Button(action: pin.select) {
            HStack(spacing: 5) {
                Image(systemName: pin.symbol)
                    .foregroundStyle(pin.tint)
                Text(pin.title)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: pin.isSelected ? "pin.fill" : "pin")
                    .font(.system(size: 9))
                    .foregroundStyle(pin.isSelected ? PopupLayout.accent : Color.secondary)
            }
            .font(.system(size: 10.5, weight: .semibold))
            .padding(.horizontal, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .help("\(pin.name) · \(L.zh ? "点击在菜单栏关注此模型组" : "Pin this group in the menu bar")")
        .accessibilityLabel(pin.name)
        .accessibilityHint(L.zh ? "在菜单栏关注此模型组" : "Pin this group in the menu bar")
        .accessibilityAddTraits(pin.isSelected ? .isSelected : [])
    }
}
