import SwiftUI

/// Motion button supporting AUBO Basic Mode (press-and-hold jog, stop immediately on release)
/// and Step Mode (single tap moves by configured step increment).
struct HoldToJogButton: View {
    let title: String
    var subtitle: String? = nil
    let controlMode: MoveControlMode
    let isDisabled: Bool
    let onStartJog: () -> Void
    let onStopJog: () -> Void
    let onStep: () -> Void

    @State private var isPressing: Bool = false

    var body: some View {
        Group {
            if controlMode == .step {
                Button {
                    guard !isDisabled else { return }
                    onStep()
                } label: {
                    buttonLabel(pressed: false)
                }
                .buttonStyle(.plain)
            } else {
                buttonLabel(pressed: isPressing)
                    .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { _ in
                                guard !isDisabled else { return }
                                if !isPressing {
                                    isPressing = true
                                    onStartJog()
                                }
                            }
                            .onEnded { _ in
                                stopIfNeeded()
                            }
                    )
                    .onDisappear {
                        stopIfNeeded()
                    }
            }
        }
        .opacity(isDisabled ? 0.5 : 1.0)
    }

    private func stopIfNeeded() {
        if isPressing {
            isPressing = false
            onStopJog()
        }
    }

    private func buttonLabel(pressed: Bool) -> some View {
        VStack(spacing: 1) {
            Text(title)
                .font(.system(size: 12, weight: .bold))
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 8, weight: .medium))
                    .opacity(0.85)
            }
        }
        .foregroundColor(pressed ? .white : AuboTheme.brandOrange)
        .frame(maxWidth: .infinity, minHeight: 32)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(pressed ? AuboTheme.brandOrange : AuboTheme.softOrangeBg)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(AuboTheme.brandOrange, lineWidth: pressed ? 1.5 : 1)
        )
        .scaleEffect(pressed ? 0.96 : 1.0)
        .animation(.easeOut(duration: 0.08), value: pressed)
    }
}
