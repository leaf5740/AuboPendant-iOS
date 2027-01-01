import SwiftUI

enum AuboTheme {
    // Official ARCS / AuboStudio Light Theme Colors
    static let canvasBackground = Color(hex: 0xF5F5F5)
    static let surfaceWhite = Color(hex: 0xFFFFFF)
    static let surfaceSubtle = Color(hex: 0xFAFAFA)
    static let brandOrange = Color(hex: 0xF97316)
    static let brandOrangeDark = Color(hex: 0xEA580C)
    static let softOrangeBg = Color(hex: 0xFFF7ED)
    static let softOrangeBorder = Color(hex: 0xF97316)

    static let textPrimary = Color(hex: 0x1F2937)
    static let textSecondary = Color(hex: 0x6B7280)
    static let textMuted = Color(hex: 0x9CA3AF)
    static let borderGray = Color(hex: 0xE5E7EB)
    static let dividerGray = Color(hex: 0xECEEF2)

    static let warningBg = Color(hex: 0xFEF3C7)
    static let warningBorder = Color(hex: 0xF59E0B)
    static let warningText = Color(hex: 0xB45309)

    static let dangerRed = Color(hex: 0xDC2626)
    static let dangerBg = Color(hex: 0xFEE2E2)
    static let successGreen = Color(hex: 0x16A34A)
    static let successBg = Color(hex: 0xDCFCE7)
    static let simulationBlue = Color(hex: 0x2563EB)
    static let simulationBg = Color(hex: 0xDBEAFE)

    static let cardCornerRadius: CGFloat = 10
    static let cardShadowColor = Color.black.opacity(0.05)
}

extension Color {
    init(hex: UInt, alpha: Double = 1.0) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: alpha
        )
    }
}

struct AuboCardModifier: ViewModifier {
    var padding: CGFloat = 10
    var cornerRadius: CGFloat = AuboTheme.cardCornerRadius

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(AuboTheme.surfaceWhite)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(AuboTheme.borderGray, lineWidth: 1)
            )
            .shadow(color: AuboTheme.cardShadowColor, radius: 4, x: 0, y: 1)
    }
}

extension View {
    func auboCard(padding: CGFloat = 10, cornerRadius: CGFloat = AuboTheme.cardCornerRadius) -> some View {
        modifier(AuboCardModifier(padding: padding, cornerRadius: cornerRadius))
    }
}

struct AuboPrimaryCapsuleButtonStyle: ButtonStyle {
    var isDisabled: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(
                Capsule()
                    .fill(
                        isDisabled
                            ? AuboTheme.textMuted
                            : (configuration.isPressed ? AuboTheme.brandOrangeDark : AuboTheme.brandOrange)
                    )
            )
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

struct AuboSecondaryButtonStyle: ButtonStyle {
    var cornerRadius: CGFloat = 7

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(AuboTheme.brandOrange)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(configuration.isPressed ? AuboTheme.brandOrange.opacity(0.18) : AuboTheme.softOrangeBg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(AuboTheme.softOrangeBorder, lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
    }
}

struct AuboNeutralButtonStyle: ButtonStyle {
    var isSelected: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
            .foregroundColor(isSelected ? AuboTheme.brandOrange : AuboTheme.textPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(
                        isSelected
                            ? AuboTheme.softOrangeBg
                            : (configuration.isPressed ? AuboTheme.canvasBackground : AuboTheme.surfaceWhite)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(isSelected ? AuboTheme.brandOrange : AuboTheme.borderGray, lineWidth: 1)
            )
    }
}

struct AuboCardHeader: View {
    let title: String
    var icon: String? = nil
    var trailing: AnyView? = nil

    var body: some View {
        HStack(spacing: 6) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(AuboTheme.brandOrange)
            }
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(AuboTheme.textPrimary)
            Spacer(minLength: 4)
            if let trailing {
                trailing
            }
        }
    }
}
