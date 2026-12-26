import SwiftUI
import SmoothDisplayCore

enum MainTab: String, CaseIterable, Identifiable {
    case scaling = "缩放"
    case hidpi = "HiDPI"
    case virtual = "虚拟屏"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .scaling: return "slider.horizontal.3"
        case .hidpi: return "sparkles"
        case .virtual: return "rectangle.on.rectangle"
        }
    }
}

/// Keep the compact panel geometry while giving small controls a 20pt hit area.
struct CompactButton<Label: View>: View {
    var action: () -> Void
    @ViewBuilder var label: () -> Label

    var body: some View {
        label().hidden().overlay {
            Button(action: action) {
                label().frame(minWidth: 20, minHeight: 20).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
    }
}

/// High-density, zero-scroll 340pt menu bar panel following XStats / SwiftDown conventions.
struct PopoverContentView: View {
    @ObservedObject var displayManager: DisplayManager
    @ObservedObject var virtualDisplayManager: VirtualDisplayManager
    let onLayoutChange: () -> Void
    let onQuit: () -> Void
    var onBackToHub: (() -> Void)?

    @State private var activeTab: MainTab = .scaling
    @State private var showSettingsPopover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            compactHeader

            // Multi-display switcher (only shown when > 1 display connected)
            if displayManager.displays.count > 1 {
                HStack(spacing: 5) {
                    ForEach(displayManager.displays) { display in
                        let selected = display.id == displayManager.selectedDisplayID
                        Button {
                            displayManager.selectedDisplayID = display.id
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: display.isBuiltIn ? "laptopcomputer" : "display")
                                    .font(.system(size: 10))
                                Text(verbatim: display.name)
                                    .font(.system(size: 10.5, weight: selected ? .semibold : .medium))
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                            .padding(.horizontal, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(selected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.05))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(selected ? Color.accentColor.opacity(0.45) : Color.clear, lineWidth: 0.75)
                            )
                            .foregroundStyle(selected ? Color.accentColor : Color.primary)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Compact inline segmented tabs
            HStack(spacing: 3) {
                ForEach(MainTab.allCases) { tab in
                    let isSelected = activeTab == tab
                    Button {
                        activeTab = tab
                        onLayoutChange()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: tab.icon)
                                .font(.system(size: 10, weight: .semibold))
                            Text(verbatim: tab.rawValue)
                                .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4.5)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(isSelected ? Color.accentColor : Color.clear)
                        )
                        .foregroundStyle(isSelected ? .white : .secondary)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2.5)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06)))

            if let revert = displayManager.pendingRevert {
                SafetyRevertBanner(
                    revert: revert,
                    onKeep: { displayManager.confirmCurrentResolution() },
                    onRevert: { displayManager.undoLastSwitch(displayID: revert.displayID) }
                )
            }

            // Non-scrolling tab body (auto-fits exact content height)
            if let display = displayManager.selectedDisplay {
                switch activeTab {
                case .scaling:
                    ScalingTabView(display: display, displayManager: displayManager)
                case .hidpi:
                    HiDPIConfigTabView(
                        display: display,
                        displayManager: displayManager,
                        onLayoutChange: onLayoutChange
                    )
                case .virtual:
                    VirtualDisplayTabView(
                        displayManager: displayManager,
                        virtualDisplayManager: virtualDisplayManager,
                        onLayoutChange: onLayoutChange
                    )
                }
            } else {
                EmptyDisplayView {
                    displayManager.refreshDisplays()
                }
            }

            // Compact 1-line status bar when needed
            if let msg = displayManager.lastStatusMessage {
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 5, height: 5)
                    Text(verbatim: msg)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 2)
            }
        }
        .padding(10)
        .frame(width: 344)
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - SwiftDown / XStats Compact Header

    private var compactHeader: some View {
        HStack(spacing: onBackToHub == nil ? 6 : 4) {
            if let onBackToHub {
                Button(action: onBackToHub) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 24, height: 24)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("返回 ToolHub")
                .accessibilityLabel("返回 ToolHub")
            } else {
                Image(systemName: "display")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.tint)
            }

            Text(verbatim: "SmoothDisplay")
                .font(.system(size: 12.5, weight: .bold))
                .lineLimit(1)

            if let d = displayManager.selectedDisplay {
                Text(verbatim: "\(d.currentWidth)×\(d.currentHeight) \(Int(d.currentRefreshRate.rounded()))Hz")
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .padding(.horizontal, 5.5)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.14), in: Capsule())
                    .foregroundStyle(.tint)
                    .fixedSize(horizontal: true, vertical: false)
            }

            Spacer(minLength: 2)

            iconBtn("arrow.clockwise", help: "刷新显示器信息") {
                displayManager.refreshDisplays()
            }

            iconBtn("arrow.down.circle", help: "检查更新…") {
                MacUpdater.shared.check()
            }
            .accessibilityLabel("检查更新…")

            iconBtn("gearshape", help: "偏好设置") {
                showSettingsPopover.toggle()
            }
            .popover(isPresented: $showSettingsPopover, arrowEdge: .bottom) {
                SettingsPopoverView(displayManager: displayManager)
            }

            iconBtn("power", help: "退出 SmoothDisplay") {
                onQuit()
            }
        }
    }

    private func iconBtn(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .medium))
                .frame(width: 21, height: 20)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

// MARK: - Safety Revert Banner

struct SafetyRevertBanner: View {
    let revert: DisplayManager.RevertState
    let onKeep: () -> Void
    let onRevert: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "clock.badge.exclamationmark")
                .font(.system(size: 12))
                .foregroundStyle(.orange)
            Text(verbatim: "\(revert.secondsRemaining)s 后自动恢复")
                .font(.system(size: 10.5, weight: .semibold))
                .monospacedDigit()
            Spacer(minLength: 2)
            Button("保留") { onKeep() }
                .buttonStyle(.borderedProminent)
                .controlSize(.mini)
            Button {
                onRevert()
            } label: {
                Text(verbatim: "恢复 \(revert.previousWidth)×\(revert.previousHeight)")
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.12)))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.orange.opacity(0.32), lineWidth: 0.75))
    }
}

// MARK: - Settings Popover

struct SettingsPopoverView: View {
    @ObservedObject var displayManager: DisplayManager

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: "偏好设置")
                .font(.system(size: 12, weight: .semibold))

            Toggle("菜单栏显示当前分辨率", isOn: $displayManager.showResolutionInMenuBar)
            Toggle("切换时平滑淡入淡出", isOn: $displayManager.useSmoothFade)
            Toggle("切换后 12 秒安全确认", isOn: $displayManager.enableSafetyRevert)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .font(.system(size: 11.5))
        .padding(12)
        .frame(width: 225)
    }
}

struct EmptyDisplayView: View {
    let onRefresh: () -> Void

    var body: some View {
        HStack {
            Image(systemName: "display.trianglebadge.exclamationmark")
                .foregroundStyle(.secondary)
            Text(verbatim: "未检测到在线显示器")
                .font(.system(size: 12))
            Spacer()
            Button("重扫", action: onRefresh)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
    }
}
