import SwiftUI

enum CyberTheme {
    static let background = Color(red: 0.06, green: 0.07, blue: 0.09)
    static let surface = Color(red: 0.10, green: 0.11, blue: 0.14)
    static let surfaceElevated = Color(red: 0.14, green: 0.15, blue: 0.19)
    static let border = Color.white.opacity(0.08)

    static let cyberYellow = Color(red: 0.988, green: 0.933, blue: 0.039) // #FCEE0A
    static let neonCyan = Color(red: 0.0, green: 0.941, blue: 1.0)      // #00F0FF
    static let crimson = Color(red: 1.0, green: 0.165, blue: 0.427)     // #FF2A6D
    static let emerald = Color(red: 0.18, green: 0.85, blue: 0.56)

    static let textPrimary = Color.white.opacity(0.95)
    static let textSecondary = Color.white.opacity(0.62)
}

struct CyberCardModifier: ViewModifier {
    var accent: Color = CyberTheme.border

    func body(content: Content) -> some View {
        content
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(CyberTheme.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(accent, lineWidth: 1)
                    )
            )
    }
}

struct FieldBadge: View {
    let text: String
    var color: Color = CyberTheme.neonCyan

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(
                Capsule()
                    .fill(color.opacity(0.12))
                    .overlay(Capsule().strokeBorder(color.opacity(0.35), lineWidth: 0.8))
            )
    }
}

extension View {
    func cyberCard(accent: Color = CyberTheme.border) -> some View {
        modifier(CyberCardModifier(accent: accent))
    }
}
