import SwiftUI

/// A horizontal row of tappable capsules. One tap to choose, no menus.
struct ChipPicker<Value: Hashable>: View {
    let options: [Value]
    @Binding var selection: Value
    let label: (Value) -> String
    var onPick: (() -> Void)?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(options, id: \.self) { option in
                    let isSelected = option == selection
                    Button {
                        selection = option
                        onPick?()
                        Haptics.tap()
                    } label: {
                        Text(label(option))
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(isSelected ? Theme.primary : Theme.surfaceSecondary, in: Capsule())
                            .foregroundStyle(isSelected ? Theme.onPrimary : Theme.text)
                            .overlay { if !isSelected { Capsule().strokeBorder(Theme.outline) } }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.vertical, 2)
        }
    }
}
