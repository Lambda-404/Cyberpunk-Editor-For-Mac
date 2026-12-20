import SwiftUI

// MARK: - Design Tokens

enum CyberTheme {
    static let background = Color(red: 0.055, green: 0.065, blue: 0.088)
    static let surface = Color(red: 0.092, green: 0.104, blue: 0.136)
    static let surfaceElevated = Color(red: 0.132, green: 0.146, blue: 0.188)
    static let border = Color.white.opacity(0.085)
    static let borderStrong = Color.white.opacity(0.16)

    static let cyberYellow = Color(red: 0.988, green: 0.933, blue: 0.039) // #FCEE0A
    static let neonCyan = Color(red: 0.0, green: 0.941, blue: 1.0)         // #00F0FF
    static let crimson = Color(red: 1.0, green: 0.165, blue: 0.427)        // #FF2A6D
    static let emerald = Color(red: 0.18, green: 0.85, blue: 0.56)

    static let textPrimary = Color.white.opacity(0.95)
    static let textSecondary = Color.white.opacity(0.60)
    static let textTertiary = Color.white.opacity(0.42)

    /// Subtle ambient gradient used across the detail workspace.
    static let ambientBackground = LinearGradient(
        colors: [
            Color(red: 0.062, green: 0.072, blue: 0.098),
            Color(red: 0.048, green: 0.056, blue: 0.078),
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    /// Hairline brand divider gradient for headers and hero cards.
    static let accentRule = LinearGradient(
        colors: [
            cyberYellow.opacity(0.70),
            neonCyan.opacity(0.55),
            crimson.opacity(0.30),
            Color.clear,
        ],
        startPoint: .leading,
        endPoint: .trailing
    )
}

// MARK: - Brand Monogram

struct CPEMLogoBadge: View {
    var size: CGFloat = 34

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .fill(Color(red: 0.04, green: 0.05, blue: 0.07))
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [CyberTheme.neonCyan.opacity(0.85), CyberTheme.crimson.opacity(0.6)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: max(1, size * 0.038)
                        )
                )

            VStack(spacing: -size * 0.06) {
                Text("CP")
                Text("EM")
            }
            .font(.system(size: size * 0.34, weight: .black, design: .monospaced))
            .foregroundStyle(CyberTheme.cyberYellow)
            .shadow(color: CyberTheme.neonCyan.opacity(0.35), radius: 2, x: 0.6, y: 0.6)
        }
        .frame(width: size, height: size)
        .shadow(color: CyberTheme.cyberYellow.opacity(0.14), radius: 6, x: 0, y: 2)
    }
}

// MARK: - Surface Modifiers & Badges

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
                    .shadow(color: Color.black.opacity(0.24), radius: 8, x: 0, y: 3)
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
                    .overlay(Capsule().strokeBorder(color.opacity(0.36), lineWidth: 0.8))
            )
    }
}

extension View {
    func cyberCard(accent: Color = CyberTheme.border) -> some View {
        modifier(CyberCardModifier(accent: accent))
    }
}
