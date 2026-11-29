import AppKit
import SwiftUI

/// A row of one-click book colors followed by the system color picker.
struct ColorSwatches: View {
    let colors: [UInt32]
    let selected: UInt32
    let label: String
    let onSelect: (UInt32) -> Void

    private let pine = Theme.accent

    var body: some View {
        HStack(spacing: 5) {
            ForEach(Self.unique(colors), id: \.self) { value in
                let active = value == selected
                Button { onSelect(value) } label: {
                    Circle()
                        .fill(Color(cgColor: EditorialStyle.color(value)))
                        .overlay { Circle().strokeBorder(.black.opacity(0.18), lineWidth: 0.5) }
                        .padding(active ? 2.5 : 0)
                        .overlay { Circle().strokeBorder(active ? pine : .clear, lineWidth: 1.5) }
                        .frame(width: 18, height: 18)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(format: "#%06X", value))
                .accessibilityAddTraits(active ? .isSelected : [])
                .help(String(format: "#%06X", value))
            }
            ColorPicker(label, selection: Binding(
                get: { Color(cgColor: EditorialStyle.color(selected)) },
                set: { color in if let value = Self.rgb(color) { onSelect(value) } }
            ), supportsOpacity: false)
            .labelsHidden()
            .help(label)
        }
    }

    static func unique(_ colors: [UInt32]) -> [UInt32] {
        var seen = Set<UInt32>()
        return colors.filter { seen.insert($0).inserted }
    }

    static func rgb(_ color: Color) -> UInt32? {
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        let r = rgb.redComponent, g = rgb.greenComponent, b = rgb.blueComponent
        guard r.isFinite, g.isFinite, b.isFinite else { return nil }
        let clamp: (CGFloat) -> UInt32 = { UInt32((min(1, max(0, $0)) * 255).rounded()) }
        return (clamp(r) << 16) | (clamp(g) << 8) | clamp(b)
    }
}
