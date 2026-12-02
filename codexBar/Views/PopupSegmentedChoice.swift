import SwiftUI

struct PopupSegmentedChoice<Choice: Hashable>: View {
    let choices: [Choice]
    @Binding var selection: Choice
    let minimumWidth: CGFloat
    let text: (Choice) -> String
    let accessibleName: (Choice) -> String
    @Namespace private var indicator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(choices, id: \.self) { choice in
                let selected = choice == selection
                Button { selection = choice } label: {
                    Text(text(choice))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(selected ? PopupLayout.accent : Color.secondary)
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .frame(minWidth: minimumWidth, minHeight: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .background {
                    if selected {
                        RoundedRectangle(cornerRadius: PopupControlMetrics.selectionRadius)
                            .fill(PopupLayout.accent.opacity(0.16))
                            .matchedGeometryEffect(id: "selection", in: indicator)
                    }
                }
                .accessibilityLabel(accessibleName(choice))
                .accessibilityAddTraits(selected ? .isSelected : [])
                .help(accessibleName(choice))
            }
        }
        .fixedSize()
        .padding(3)
        .popupGlass()
        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.85), value: selection)
    }
}
