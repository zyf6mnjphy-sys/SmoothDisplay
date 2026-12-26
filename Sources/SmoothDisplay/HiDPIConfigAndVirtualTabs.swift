import SwiftUI
import SmoothDisplayCore

/// Tab 2: High-density non-scrolling Native macOS HiDPI Override Configurator.
struct HiDPIConfigTabView: View {
    let display: DisplayInfo
    @ObservedObject var displayManager: DisplayManager
    let onLayoutChange: () -> Void

    @State private var selectedPreset: HiDPIStepPreset = .smooth16
    @State private var targetNativeWidth: Int = 2560
    @State private var targetNativeHeight: Int = 1440
    @State private var customWidthText: String = ""
    @State private var customHeightText: String = ""
    @State private var extraResolutions: [LogicalResolution] = []

    @State private var isWorking = false
    @State private var feedbackMessage: String?
    @State private var feedbackIsError = false

    private var generatedPreview: [LogicalResolution] {
        HiDPIOverrideManager.generateLogicalResolutions(
            nativeWidth: targetNativeWidth,
            nativeHeight: targetNativeHeight,
            preset: selectedPreset,
            extraResolutions: extraResolutions
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // 1. Compact Status Strip
            HStack(spacing: 6) {
                Image(systemName: display.hidpiOverrideStatus.isActive ? "checkmark.seal.fill" : "sparkles")
                    .font(.system(size: 12))
                    .foregroundStyle(display.hidpiOverrideStatus.isActive ? .green : .accentColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: display.hidpiOverrideStatus.summaryText)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(display.hidpiOverrideStatus.isActive ? .green : .primary)
                    Text(verbatim: "\(display.name) · VID 0x\(display.vendorHex) / PID 0x\(display.productHex)")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(cardBackground)

            // 2. Panel Benchmark + Step Granularity in one compact card
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Text(verbatim: "物理基准")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(verbatim: "\(targetNativeWidth)×\(targetNativeHeight)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }

                HStack(spacing: 5) {
                    nativePresetButton("1080p", w: 1920, h: 1080)
                    nativePresetButton("2K", w: 2560, h: 1440)
                    nativePresetButton("4K", w: 3840, h: 2160)
                    nativePresetButton("21:9", w: 3440, h: 1440)
                }

                Divider().opacity(0.45)

                HStack(spacing: 6) {
                    Text(verbatim: "步进密度")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(verbatim: "将生成 \(generatedPreview.count) 档")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.tint)
                }

                HStack(spacing: 5) {
                    stepPill(.smooth16, shortTitle: "16px 超平滑")
                    stepPill(.smooth32, shortTitle: "32px 均衡")
                    stepPill(.curated, shortTitle: "精选常用")
                }

                Text(verbatim: selectedPreset.subtitle)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .padding(9)
            .background(cardBackground)

            // 3. Inline Extra Custom Resolution Bar
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Text(verbatim: "追加")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    TextField("宽", text: $customWidthText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11, design: .monospaced))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3.5)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
                    Text(verbatim: "×")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    TextField("高", text: $customHeightText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11, design: .monospaced))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3.5)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
                    Button { addCustomResolution() } label: {
                        Text(verbatim: "添加")
                            .font(.system(size: 10.5, weight: .semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(Color.primary.opacity(0.09), in: RoundedRectangle(cornerRadius: 5))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                if !extraResolutions.isEmpty {
                    HStack(spacing: 5) {
                        ForEach(extraResolutions.prefix(4)) { res in
                            HStack(spacing: 3) {
                                Text(verbatim: "\(res.width)×\(res.height)")
                                    .font(.system(size: 9.5, design: .monospaced))
                                CompactButton {
                                    extraResolutions.removeAll { $0 == res }
                                    onLayoutChange()
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 8, weight: .bold))
                                }
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(Capsule().fill(Color.accentColor.opacity(0.15)))
                        }
                    }
                }
            }
            .padding(9)
            .background(cardBackground)

            // 4. Primary Action Row
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Button {
                        applyHiDPIOverride()
                    } label: {
                        HStack(spacing: 5) {
                            if isWorking {
                                ProgressView().controlSize(.mini)
                            } else {
                                Image(systemName: "wand.and.stars")
                                    .font(.system(size: 11))
                            }
                            Text(verbatim: display.hidpiOverrideStatus.isActive ? "更新平滑 HiDPI 配置" : "一键启用 HiDPI")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 7)
                                .fill(display.isBuiltIn ? Color.primary.opacity(0.12) : Color.accentColor)
                        )
                        .foregroundStyle(display.isBuiltIn ? Color.secondary : Color.white)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isWorking || display.isBuiltIn)

                    if display.hidpiOverrideStatus.isActive {
                        Button {
                            removeHiDPIOverride()
                        } label: {
                            Text(verbatim: "移除")
                                .font(.system(size: 11, weight: .medium))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: 7).fill(Color.red.opacity(0.14)))
                                .foregroundStyle(.red)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isWorking)
                    }
                }

                if let msg = feedbackMessage {
                    Text(verbatim: msg)
                        .font(.system(size: 10))
                        .foregroundStyle(feedbackIsError ? .red : .green)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(verbatim: display.isBuiltIn
                         ? "内建屏幕默认已原生支持 HiDPI，无需写入外部覆盖配置。"
                         : "写入前自动备份旧配置；需管理员授权，重插显示器或重启生效。")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .onAppear { syncNativeTarget() }
        .onChange(of: display.id) { _ in syncNativeTarget() }
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 9)
            .fill(Color.primary.opacity(0.048))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.primary.opacity(0.06), lineWidth: 0.5))
    }

    private func syncNativeTarget() {
        if display.nativePixelWidth >= 1280, display.nativePixelHeight >= 720 {
            targetNativeWidth = display.nativePixelWidth
            targetNativeHeight = display.nativePixelHeight
        }
    }

    private func nativePresetButton(_ title: String, w: Int, h: Int) -> some View {
        let isSelected = targetNativeWidth == w && targetNativeHeight == h
        return Button {
            targetNativeWidth = w
            targetNativeHeight = h
        } label: {
            Text(verbatim: title)
                .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 5.5)
                        .fill(isSelected ? Color.accentColor : Color.primary.opacity(0.06))
                )
                .foregroundStyle(isSelected ? .white : .primary)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func stepPill(_ preset: HiDPIStepPreset, shortTitle: String) -> some View {
        let isSelected = selectedPreset == preset
        return Button {
            selectedPreset = preset
            onLayoutChange()
        } label: {
            Text(verbatim: shortTitle)
                .font(.system(size: 10, weight: isSelected ? .semibold : .medium))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4.5)
                .background(
                    RoundedRectangle(cornerRadius: 5.5)
                        .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.06))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 5.5)
                        .stroke(isSelected ? Color.accentColor.opacity(0.5) : Color.clear, lineWidth: 0.75)
                )
                .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func addCustomResolution() {
        guard let w = Int(customWidthText.trimmingCharacters(in: .whitespaces)),
              let h = Int(customHeightText.trimmingCharacters(in: .whitespaces)),
              w >= 640, h >= 360, w <= 3840, h <= 2160 else {
            feedbackMessage = "请输入合理的逻辑宽高（如 2048 × 1152）"
            feedbackIsError = true
            onLayoutChange()
            return
        }
        let item = LogicalResolution(width: w, height: h)
        if !extraResolutions.contains(item) {
            extraResolutions.append(item)
        }
        customWidthText = ""
        customHeightText = ""
        feedbackMessage = nil
        onLayoutChange()
    }

    private func applyHiDPIOverride() {
        isWorking = true
        feedbackMessage = nil
        let resolutions = generatedPreview
        let vendorID = display.vendorID
        let productID = display.productID
        let name = display.name

        Task.detached(priority: .userInitiated) {
            do {
                _ = try HiDPIOverrideManager.installOverride(
                    vendorID: vendorID,
                    productID: productID,
                    displayName: name,
                    logicalResolutions: resolutions
                )
                await MainActor.run {
                    isWorking = false
                    feedbackIsError = false
                    feedbackMessage = "已写入配置，请重插显示器或重启生效。"
                    displayManager.refreshDisplays()
                    onLayoutChange()
                }
            } catch {
                await MainActor.run {
                    isWorking = false
                    feedbackIsError = true
                    feedbackMessage = error.localizedDescription
                    onLayoutChange()
                }
            }
        }
    }

    private func removeHiDPIOverride() {
        isWorking = true
        feedbackMessage = nil
        let vendorID = display.vendorID
        let productID = display.productID

        Task.detached(priority: .userInitiated) {
            do {
                try HiDPIOverrideManager.removeOverride(vendorID: vendorID, productID: productID)
                await MainActor.run {
                    isWorking = false
                    feedbackIsError = false
                    feedbackMessage = "已移除自定义配置（已自动备份），重启后生效。"
                    displayManager.refreshDisplays()
                    onLayoutChange()
                }
            } catch {
                await MainActor.run {
                    isWorking = false
                    feedbackIsError = true
                    feedbackMessage = error.localizedDescription
                    onLayoutChange()
                }
            }
        }
    }
}

// MARK: - Tab 3: High-Density Non-Scrolling Virtual HiDPI Display

struct VirtualDisplayTabView: View {
    @ObservedObject var displayManager: DisplayManager
    @ObservedObject var virtualDisplayManager: VirtualDisplayManager
    let onLayoutChange: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Active virtual displays (compact single-row cards)
            if !virtualDisplayManager.activeDisplays.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text(verbatim: "运行中")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)

                    ForEach(virtualDisplayManager.activeDisplays) { vd in
                        HStack(spacing: 6) {
                            Circle().fill(Color.green).frame(width: 6, height: 6)
                            Text(verbatim: vd.preset.name.replacingOccurrences(of: "SmoothDisplay ", with: ""))
                                .font(.system(size: 11, weight: .semibold))
                                .lineLimit(1)
                            Spacer(minLength: 2)

                            if let main = displayManager.displays.first(where: { $0.isMain && $0.id != vd.displayID }) {
                                Button {
                                    displayManager.setMirroring(secondaryDisplayID: main.id, masterDisplayID: vd.displayID)
                                } label: {
                                    Text(verbatim: "镜像")
                                        .font(.system(size: 10, weight: .medium))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 3)
                                        .background(RoundedRectangle(cornerRadius: 5).fill(Color.accentColor.opacity(0.16)))
                                        .foregroundStyle(.tint)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                Button {
                                    displayManager.setMirroring(secondaryDisplayID: main.id, masterDisplayID: nil)
                                } label: {
                                    Text(verbatim: "取消镜像")
                                        .font(.system(size: 10))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 3)
                                        .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.07)))
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }

                            CompactButton {
                                virtualDisplayManager.destroyVirtualDisplay(id: vd.id)
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                                    displayManager.refreshDisplays()
                                    onLayoutChange()
                                }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .padding(4.5)
                                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.red.opacity(0.14)))
                                    .foregroundStyle(.red)
                            }
                            .help("关闭虚拟屏")
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5.5)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color.green.opacity(0.08)))
                    }
                }
                .padding(9)
                .background(cardBackground)
            }

            // 2×2 High-density preset grid
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(verbatim: "创建虚拟高分屏（免重启）")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(verbatim: "CGVirtualDisplay")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    ForEach(VirtualDisplayPreset.presets) { preset in
                        Button {
                            if virtualDisplayManager.createVirtualDisplay(preset: preset) != nil {
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                                    displayManager.refreshDisplays()
                                    onLayoutChange()
                                }
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 2.5) {
                                HStack {
                                    Text(verbatim: preset.name.replacingOccurrences(of: "SmoothDisplay ", with: ""))
                                        .font(.system(size: 11, weight: .semibold))
                                        .lineLimit(1)
                                    Spacer()
                                    Image(systemName: "plus.circle.fill")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.tint)
                                }
                                Text(verbatim: preset.aspectLabel.replacingOccurrences(of: "最高 ", with: ""))
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.05)))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!virtualDisplayManager.isSupported)
                    }
                }

                if let err = virtualDisplayManager.lastError {
                    Text(verbatim: err)
                        .font(.system(size: 10))
                        .foregroundStyle(.red)
                }
            }
            .padding(9)
            .background(cardBackground)
        }
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 9)
            .fill(Color.primary.opacity(0.048))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.primary.opacity(0.06), lineWidth: 0.5))
    }
}
