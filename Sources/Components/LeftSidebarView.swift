import SwiftUI

struct LeftSidebarView: View {
    @EnvironmentObject private var store: AuboAppStore

    var body: some View {
        VStack(spacing: 0) {
            // Upper section: 5 primary navigation items
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 4) {
                    ForEach(PrimaryTab.allCases) { tab in
                        sidebarTabButton(tab)
                    }
                }
                .padding(.top, 6)
                .padding(.horizontal, 6)
            }

            Spacer(minLength: 4)

            Rectangle()
                .fill(Color.white.opacity(0.28))
                .frame(height: 1)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)

            // Lower section: Speed + Program Controls + Safety Checksum
            VStack(spacing: 6) {
                // Speed Button (pops up slider popover)
                Button {
                    store.showSpeedPopover.toggle()
                } label: {
                    VStack(spacing: 1) {
                        HStack(spacing: 2) {
                            Image(systemName: "speedometer")
                                .font(.system(size: 10, weight: .bold))
                            Text("\(store.snapshot.speedPercent)%")
                                .font(.system(size: 13, weight: .bold).monospacedDigit())
                        }
                        Text("\(String(format: "%.0f", store.snapshot.tcpSpeedMMPerSec)) mm/s")
                            .font(.system(size: 9, weight: .medium).monospacedDigit())
                            .opacity(0.92)
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.18))
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(Color.white.opacity(0.35), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .popover(isPresented: $store.showSpeedPopover, arrowEdge: .leading) {
                    SpeedSliderPopoverView()
                        .environmentObject(store)
                }

                // 2x2 Program Control Buttons: Run/Resume, Stop, Pause, Step
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4)], spacing: 4) {
                    programControlButton(
                        icon: "play.fill",
                        label: store.snapshot.programState == .paused ? "恢复" : "运行",
                        isActive: store.snapshot.programState == .running
                    ) {
                        store.runOrResumeProgram()
                    }
                    programControlButton(
                        icon: "stop.fill",
                        label: "停止",
                        isActive: false
                    ) {
                        store.stopProgram()
                    }
                    programControlButton(
                        icon: "pause.fill",
                        label: "暂停",
                        isActive: store.snapshot.programState == .paused
                    ) {
                        store.pauseProgram()
                    }
                    programControlButton(
                        icon: "forward.frame.fill",
                        label: "步进",
                        isActive: false
                    ) {
                        store.stepProgram()
                    }
                }

                // Safety Parameter 4-Hex Checksum
                VStack(spacing: 1) {
                    Text("安全参数")
                        .font(.system(size: 8, weight: .medium))
                        .foregroundColor(.white.opacity(0.85))
                    Text(store.snapshot.safetyChecksum)
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundColor(store.snapshot.robotMode.isPowered ? .white : Color.white.opacity(0.75))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 3)
                        .background(Color.black.opacity(0.16))
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 6)
        }
        .frame(width: 82)
        .background(AuboTheme.brandOrange)
    }

    private func sidebarTabButton(_ tab: PrimaryTab) -> some View {
        let isSelected = store.selectedTab == tab
        return Button {
            store.selectedTab = tab
        } label: {
            VStack(spacing: 3) {
                Image(systemName: tab.iconName)
                    .font(.system(size: 14, weight: .semibold))
                Text(tab.rawValue)
                    .font(.system(size: 11, weight: isSelected ? .bold : .medium))
            }
            .foregroundColor(isSelected ? AuboTheme.brandOrange : .white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? AuboTheme.surfaceWhite : Color.clear)
            )
            .shadow(color: isSelected ? Color.black.opacity(0.12) : .clear, radius: 3, x: 0, y: 1)
        }
        .buttonStyle(.plain)
    }

    private func programControlButton(
        icon: String,
        label: String,
        isActive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 1) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .bold))
                Text(label)
                    .font(.system(size: 8, weight: .semibold))
            }
            .foregroundColor(isActive ? AuboTheme.brandOrange : .white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isActive ? Color.white : Color.white.opacity(0.18))
            )
        }
        .buttonStyle(.plain)
    }
}

struct SpeedSliderPopoverView: View {
    @EnvironmentObject private var store: AuboAppStore

    private let presets = [10, 25, 50, 75, 100]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("全局运行速度调节", systemImage: "speedometer")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(AuboTheme.textPrimary)
                Spacer()
                Text("\(store.snapshot.speedPercent)%")
                    .font(.system(size: 16, weight: .bold).monospacedDigit())
                    .foregroundColor(AuboTheme.brandOrange)
            }

            HStack(spacing: 8) {
                Text("1%")
                    .font(.system(size: 11))
                    .foregroundColor(AuboTheme.textSecondary)
                Slider(
                    value: Binding(
                        get: { Double(store.snapshot.speedPercent) },
                        set: { store.setSpeedPercent(Int($0.rounded())) }
                    ),
                    in: 1...100,
                    step: 1
                )
                .tint(AuboTheme.brandOrange)
                Text("100%")
                    .font(.system(size: 11))
                    .foregroundColor(AuboTheme.textSecondary)
            }

            HStack(spacing: 6) {
                ForEach(presets, id: \.self) { value in
                    Button("\(value)%") {
                        store.setSpeedPercent(value)
                    }
                    .buttonStyle(AuboNeutralButtonStyle(isSelected: store.snapshot.speedPercent == value))
                }
            }

            Divider()

            HStack {
                Text("当前 TCP 线速度:")
                    .font(.system(size: 11))
                    .foregroundColor(AuboTheme.textSecondary)
                Spacer()
                Text("\(String(format: "%.1f", store.snapshot.tcpSpeedMMPerSec)) mm/s")
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundColor(AuboTheme.brandOrange)
            }
        }
        .padding(14)
        .frame(width: 280)
        .background(AuboTheme.surfaceWhite)
        .preferredColorScheme(.light)
    }
}
