// The web game's style.css tokens and a few shared controls.
import SwiftUI

enum Theme {
    static let text = Color(red: 0xEF / 255, green: 0xF8 / 255, blue: 0xF6 / 255)
    static let muted = Color(red: 0x94 / 255, green: 0xB5 / 255, blue: 0xBB / 255)
    static let accent = Color(red: 0xF5 / 255, green: 0xBD / 255, blue: 0x69 / 255)
    static let onAccent = Color(red: 0x14 / 255, green: 0x24 / 255, blue: 0x2A / 255)
    static let panel = Color(red: 0x16 / 255, green: 0x32 / 255, blue: 0x3E / 255)
    static let background = Color(red: 0x09 / 255, green: 0x1D / 255, blue: 0x27 / 255)
    static let button = Color(red: 0x17 / 255, green: 0x3A / 255, blue: 0x49 / 255)
    static let dialog = Color(red: 0x10 / 255, green: 0x2C / 255, blue: 0x38 / 255)
    static let solved = Color(red: 0x2B / 255, green: 0x4A / 255, blue: 0x50 / 255)
}

/// The page background: a soft radial glow, or black in high contrast.
struct PageBackground: View {
    var highContrast: Bool
    var body: some View {
        if highContrast {
            Color.black.ignoresSafeArea()
        } else {
            RadialGradient(colors: [Color(red: 0x16 / 255, green: 0x3E / 255, blue: 0x4C / 255), Theme.background],
                           center: UnitPoint(x: 0.7, y: 0.15), startRadius: 0, endRadius: 900)
                .ignoresSafeArea()
        }
    }
}

/// A row of 0–3 stars.
struct Stars: View {
    var count: Int
    var size: CGFloat = 12
    var body: some View {
        HStack(spacing: 1) {
            ForEach(0..<3, id: \.self) { i in
                Image(systemName: i < count ? "star.fill" : "star")
                    .font(.system(size: size, weight: .bold))
                    .foregroundStyle(i < count ? Theme.accent : Theme.muted.opacity(0.5))
            }
        }
        .accessibilityElement()
        .accessibilityLabel(count == 1 ? "1 star" : "\(count) stars")
    }
}

/// A rounded, tonal button style for the toolbar and dialogs.
struct TonalButtonStyle: ButtonStyle {
    var prominent = false
    var highContrast = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(prominent ? Theme.onAccent : Theme.text)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(prominent ? Theme.accent : Theme.button.opacity(highContrast ? 1 : 0.9)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(highContrast ? 0.45 : 0.08)))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
