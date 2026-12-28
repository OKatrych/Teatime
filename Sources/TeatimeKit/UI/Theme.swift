import SwiftUI

extension Brew {
    var name: String { self == .light ? "Light" : "Strong" }
    var summary: String { self == .light ? "While the lid is open" : "Even with the lid closed" }

    /// Dark enough for white text.
    var accent: Color {
        self == .light ? Color(red: 0.72, green: 0.38, blue: 0.05) : Color(red: 0.58, green: 0.20, blue: 0.12)
    }
}

enum Tea {
    static let lightTop = Color(red: 0.98, green: 0.74, blue: 0.30)
    static let lightBottom = Color(red: 0.88, green: 0.50, blue: 0.12)
    static let strongTop = Color(red: 0.74, green: 0.30, blue: 0.14)
    static let strongBottom = Color(red: 0.40, green: 0.12, blue: 0.07)
}

struct PrimaryButtonStyle: ButtonStyle {
    var tint: Color?

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(tint == nil ? AnyShapeStyle(.primary) : AnyShapeStyle(.white))
            .frame(maxWidth: .infinity, minHeight: 38)
            .background(tint.map(AnyShapeStyle.init) ?? AnyShapeStyle(.primary.opacity(0.1)), in: .capsule)
            .contentShape(.capsule)
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

struct ChipButtonStyle: ButtonStyle {
    var isSelected = false
    var tint: Color

    func makeBody(configuration: Configuration) -> some View {
        ChipBody(configuration: configuration, isSelected: isSelected, tint: tint)
    }

    private struct ChipBody: View {
        let configuration: Configuration
        let isSelected: Bool
        let tint: Color
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .font(.callout.weight(isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .frame(maxWidth: .infinity, minHeight: 28)
                .background(isSelected ? AnyShapeStyle(tint) : AnyShapeStyle(.primary.opacity(isHovered ? 0.14 : 0.07)),
                            in: .capsule)
                .contentShape(.capsule)
                .opacity(configuration.isPressed ? 0.7 : 1)
                .onHover { isHovered = $0 }
        }
    }
}

extension View {
    func card() -> some View {
        background(.primary.opacity(0.06), in: .rect(cornerRadius: 14))
    }
}
