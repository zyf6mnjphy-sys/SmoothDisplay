import SwiftUI
import SmoothDisplayCore

/// High-density, non-scrolling primary tab modeled after XStats & SwiftDown compact panels.
struct ScalingTabView: View {
    let display: DisplayInfo
    @ObservedObject var displayManager: DisplayManager

    @State private var draggedOption: ResolutionOption?
    @State private var draggedRefreshRate: Double?

    private var filteredOptions: [ResolutionOption] {
        display.filteredResolutions(
            hidpiOnly: displayManager.hidpiOnly,
            matchNativeAspect: displayManager.matchNativeAspect
        )
    }

    private var sliderOptions: [ResolutionOption] {
        display.sliderResolutions(
            hidpiOnly: displayManager.hidpiOnly,
            matchNativeAspect: displayManager.matchNativeAspect
        )
    }

    private var isDraggingSlider: Bool {
        draggedOption != nil
    }

    private var previewOption: ResolutionOption? {
        if let draggedOption { return draggedOption }
        if let exact = display.currentResolutionOption { return exact }
        guard !sliderOptions.isEmpty else { return nil }
        let idx = displayManager.nearestIndex(in: sliderOptions, toWidth: display.currentWidth)
        return sliderOptions[idx]
    }

    var body: some View {
        VStack(spacing: 8) {
            // 1. Compact Display Meta Strip
            displayInfoStrip

            // 2. Smooth Resolution Slider Card
            sliderCard

            // 3. Inline Refresh Rate Strip (only when multiple refresh rates exist)
            if let currentOpt = display.currentResolutionOption, currentOpt.refreshRates.count > 1 {
                refreshRateStrip(rates: currentOpt.refreshRates)
            }

            // 4. Compact 3-Column Quick Favorites + Native All-Modes Menu
            quickPresetsCard
        }
        .onChange(of: display.id) { _ in
            draggedOption = nil
            draggedRefreshRate = nil
        }
    }

    // MARK: - 1. Compact Monitor Strip

    private var displayInfoStrip: some View {
        HStack(spacing: 7) {
            Text(verbatim: display.name)
                .font(.system(size: 11.5, weight: .semibold))
                .lineLimit(1)

            if display.isMain {
                BadgePill(text: "主屏", color: .blue)
            }

            if display.currentIsHiDPI {
                BadgePill(text: "HiDPI", color: .green)
            } else if let cur = display.currentResolutionOption, display.isNativeResolution(cur) {
                BadgePill(text: "原生", color: .blue)
            }

            Spacer(minLength: 4)

            Text(verbatim: "0x\(display.vendorHex)/\(display.productHex) · \(display.hidpiCount)档")
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(.tertiary)
                .lineLimit(1)

            if let cur = display.currentResolutionOption {
                let fav = displayManager.isFavorite(cur)
                CompactButton {
                    displayManager.toggleFavorite(cur)
                } label: {
                    Image(systemName: fav ? "star.fill" : "star")
                        .font(.system(size: 11))
                        .foregroundStyle(fav ? .yellow : .secondary)
                }
                .help(fav ? "取消收藏当前分辨率" : "收藏当前分辨率")
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6.5)
        .background(cardBackground)
    }

    // MARK: - 2. High-Density Smooth Slider Card

    private var sliderCard: some View {
        VStack(alignment: .leading, spacing: 7) {
            // Top metric row: Percentage + Logical + Mode badge + Backing pixels
            if let preview = previewOption {
                let pct = display.scalingPercentage(for: preview)
                HStack(alignment: .center, spacing: 5) {
                    Text(verbatim: "\(pct)%")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(isDraggingSlider ? Color.accentColor : Color.primary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(
                            RoundedRectangle(cornerRadius: 5)
                                .fill(isDraggingSlider ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.08))
                        )

                    Text(verbatim: "\(preview.width)×\(preview.height)")
                        .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(isDraggingSlider ? Color.accentColor : Color.primary)

                    if preview.isHiDPI {
                        BadgePill(text: "HiDPI", color: .green)
                    } else if display.isNativeResolution(preview) {
                        BadgePill(text: "原生", color: .blue)
                    } else {
                        BadgePill(text: "LoDPI", color: .orange)
                    }

                    Spacer(minLength: 2)

                    Text(verbatim: "渲染 \(preview.pixelWidth)×\(preview.pixelHeight)")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            // Smooth Slider Row
            if sliderOptions.count > 1 {
                HStack(spacing: 7) {
                    CompactButton {
                        displayManager.stepResolution(displayID: display.id, delta: -1)
                    } label: {
                        Image(systemName: "minus.circle.fill")
                            .font(.system(size: 14.5))
                            .foregroundStyle(.secondary)
                    }
                    .help("调大文字（降一档）")

                    SmoothResolutionSlider(
                        options: sliderOptions,
                        currentWidth: draggedOption?.width ?? display.currentWidth,
                        onPreview: { opt in draggedOption = opt },
                        onCommit: { opt in
                            draggedOption = nil
                            displayManager.applyResolution(displayID: display.id, option: opt)
                        }
                    )

                    CompactButton {
                        displayManager.stepResolution(displayID: display.id, delta: 1)
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 14.5))
                            .foregroundStyle(.secondary)
                    }
                    .help("更多空间（升一档）")
                }

                // Compact range + filter chips merged cleanly
                HStack(spacing: 5) {
                    if let first = sliderOptions.first, let last = sliderOptions.last {
                        Text(verbatim: "\(display.scalingPercentage(for: first))%–\(display.scalingPercentage(for: last))%")
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }

                    Spacer(minLength: 2)

                    FilterChip(title: "仅 HiDPI", isOn: $displayManager.hidpiOnly)
                    FilterChip(title: "同比例", isOn: $displayManager.matchNativeAspect)

                    if displayManager.canUndo(displayID: display.id) {
                        Button {
                            displayManager.undoLastSwitch(displayID: display.id)
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "arrow.uturn.backward")
                                    .font(.system(size: 9))
                                Text(verbatim: "撤销")
                                    .font(.system(size: 10, weight: .medium))
                            }
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color.primary.opacity(0.08)))
                            .foregroundStyle(.primary)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else {
                Text(verbatim: "可用档位较少，请前往「HiDPI」标签页生成平滑缩放表。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(9)
        .background(cardBackground)
    }

    // MARK: - 3. Smooth Draggable Refresh Rate Card

    private func refreshRateStrip(rates: [Double]) -> some View {
        let sortedRates = rates.sorted()
        let activeHz = draggedRefreshRate ?? display.currentRefreshRate
        let isDraggingHz = draggedRefreshRate != nil

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(verbatim: "刷新率")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                Spacer(minLength: 4)

                Text(verbatim: formatHz(activeHz))
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(isDraggingHz ? Color.accentColor : Color.primary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(
                        RoundedRectangle(cornerRadius: 5)
                            .fill(isDraggingHz ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.08))
                    )
            }

            SmoothRefreshRateSlider(
                rates: sortedRates,
                currentRate: activeHz,
                onPreview: { hz in draggedRefreshRate = hz },
                onCommit: { hz in
                    draggedRefreshRate = nil
                    displayManager.applyRefreshRate(displayID: display.id, refreshRate: hz)
                }
            )

            // Clickable hardware-supported Hz stops under the slider
            HStack(spacing: 4) {
                ForEach(sortedRates, id: \.self) { hz in
                    let isSelected = abs(hz - activeHz) < 0.1
                    CompactButton {
                        displayManager.applyRefreshRate(displayID: display.id, refreshRate: hz)
                    } label: {
                        Text(verbatim: formatHz(hz))
                            .font(.system(size: 9.5, weight: isSelected ? .semibold : .regular, design: .monospaced))
                            .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    }
                    if hz != sortedRates.last {
                        Spacer(minLength: 2)
                    }
                }
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(cardBackground)
    }

    // MARK: - 4. Compact 3-Column Quick Presets + Native All-Modes Menu

    private var availableFavorites: [ResolutionOption] {
        var matched: [ResolutionOption] = []
        var seen = Set<String>()
        for fav in displayManager.favorites {
            let opt = display.resolutions.first(where: {
                $0.width == fav.width && $0.height == fav.height && $0.isHiDPI == fav.isHiDPI
            }) ?? display.resolutions.first(where: {
                $0.width == fav.width && $0.height == fav.height && display.isNativeResolution($0)
            })
            if let opt, seen.insert(opt.id).inserted {
                matched.append(opt)
            }
        }
        return matched
    }

    private var quickPresetsCard: some View {
        VStack(alignment: .leading, spacing: 6.5) {
            HStack {
                Text(verbatim: "快捷分辨率")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                // Native macOS dropdown menu for browsing all resolutions without making the panel scroll
                Menu {
                    ForEach(filteredOptions.reversed()) { opt in
                        let pct = display.scalingPercentage(for: opt)
                        let tag = opt.isHiDPI ? "HiDPI" : (display.isNativeResolution(opt) ? "原生" : "LoDPI")
                        let hzText = (opt.refreshRates.first ?? 0) > 0 ? " @ \(Int((opt.refreshRates.first ?? 0).rounded()))Hz" : ""
                        let isCur = opt.width == display.currentWidth && opt.height == display.currentHeight && opt.isHiDPI == display.currentIsHiDPI
                        Button {
                            displayManager.applyResolution(displayID: display.id, option: opt)
                        } label: {
                            Text(verbatim: "\(isCur ? "✓ " : "")\(pct)% · \(opt.width)×\(opt.height) (\(tag)\(hzText))")
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(verbatim: "全部 \(filteredOptions.count) 档")
                            .font(.system(size: 10, weight: .medium))
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 8.5, weight: .semibold))
                    }
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2.5)
                    .background(Capsule().fill(Color.primary.opacity(0.06)))
                    .foregroundStyle(.secondary)
                    .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }

            if availableFavorites.isEmpty {
                Text(verbatim: "暂无匹配的收藏分辨率，点亮右上角 ★ 即可添加当前档位。")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 3), spacing: 5) {
                    ForEach(availableFavorites.prefix(6)) { opt in
                        let isCurrent = opt.width == display.currentWidth && opt.height == display.currentHeight && opt.isHiDPI == display.currentIsHiDPI
                        let pct = display.scalingPercentage(for: opt)
                        Button {
                            displayManager.applyResolution(displayID: display.id, option: opt)
                        } label: {
                            VStack(spacing: 1.5) {
                                Text(verbatim: "\(opt.width)×\(opt.height)")
                                    .font(.system(size: 10.5, weight: isCurrent ? .semibold : .medium, design: .monospaced))
                                    .lineLimit(1)
                                HStack(spacing: 3) {
                                    Text(verbatim: "\(pct)%")
                                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                                        .monospacedDigit()
                                    if opt.isHiDPI {
                                        Text(verbatim: "2x")
                                            .font(.system(size: 8.5, weight: .bold))
                                            .foregroundStyle(isCurrent ? .white.opacity(0.9) : .green)
                                    } else if display.isNativeResolution(opt) {
                                        Text(verbatim: "原生")
                                            .font(.system(size: 8.5, weight: .bold))
                                            .foregroundStyle(isCurrent ? .white.opacity(0.9) : .blue)
                                    }
                                }
                                .foregroundStyle(isCurrent ? .white.opacity(0.85) : .secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 6.5)
                                    .fill(isCurrent ? Color.accentColor : Color.primary.opacity(0.055))
                            )
                            .foregroundStyle(isCurrent ? .white : .primary)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(9)
        .background(cardBackground)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 9)
            .fill(Color.primary.opacity(0.048))
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .stroke(Color.primary.opacity(0.06), lineWidth: 0.5)
            )
    }

    private func formatHz(_ hz: Double) -> String {
        if abs(hz - hz.rounded()) < 0.05 {
            return "\(Int(hz.rounded()))Hz"
        }
        return String(format: "%.1fHz", hz)
    }
}

// MARK: - Shared Compact Components

struct FilterChip: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            HStack(spacing: 3) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 9))
                Text(verbatim: title)
                    .font(.system(size: 10, weight: .medium))
            }
            .padding(.horizontal, 6.5)
            .padding(.vertical, 3)
            .background(
                Capsule().fill(isOn ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.06))
            )
            .foregroundStyle(isOn ? Color.accentColor : Color.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct BadgePill: View {
    let text: String
    let color: Color

    var body: some View {
        Text(verbatim: text)
            .font(.system(size: 9, weight: .semibold))
            .padding(.horizontal, 4.5)
            .padding(.vertical, 1)
            .background(Capsule().fill(color.opacity(0.16)))
            .foregroundStyle(color)
    }
}

/// Custom sleek resolution slider mapped linearly across logical width (percentage),
/// with proportional thumb sizing, instant click/drag support, and zero AppKit tick clutter.
struct SmoothResolutionSlider: View {
    let options: [ResolutionOption]
    let currentWidth: Int
    let onPreview: (ResolutionOption) -> Void
    let onCommit: (ResolutionOption) -> Void

    @State private var isDragging = false

    private let trackHeight: CGFloat = 4.5
    private let thumbDiameter: CGFloat = 14

    private var minWidth: Double { Double(options.first?.width ?? 1) }
    private var maxWidth: Double { Double(options.last?.width ?? 2) }

    private var currentFraction: CGFloat {
        let span = maxWidth - minWidth
        guard span > 0 else { return 0 }
        let raw = (Double(currentWidth) - minWidth) / span
        return CGFloat(min(max(raw, 0), 1))
    }

    var body: some View {
        GeometryReader { geo in
            let usableWidth = max(1, geo.size.width - thumbDiameter)
            let thumbCenterX = thumbDiameter / 2 + currentFraction * usableWidth
            let activeThumbSize = isDragging ? thumbDiameter + 2 : thumbDiameter

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.16))
                    .frame(height: trackHeight)

                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: max(trackHeight, thumbCenterX), height: trackHeight)

                Circle()
                    .fill(Color.white)
                    .frame(width: activeThumbSize, height: activeThumbSize)
                    .overlay(
                        Circle()
                            .stroke(Color.black.opacity(0.16), lineWidth: 0.5)
                    )
                    .shadow(color: .black.opacity(0.28), radius: isDragging ? 3 : 1.5, y: 1)
                    .position(x: thumbCenterX, y: geo.size.height / 2)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        isDragging = true
                        if let snapped = option(forX: value.location.x, totalWidth: geo.size.width) {
                            onPreview(snapped)
                        }
                    }
                    .onEnded { value in
                        isDragging = false
                        if let snapped = option(forX: value.location.x, totalWidth: geo.size.width) {
                            onCommit(snapped)
                        }
                    }
            )
        }
        .frame(height: 18)
    }

    private func option(forX x: CGFloat, totalWidth: CGFloat) -> ResolutionOption? {
        guard !options.isEmpty else { return nil }
        let usableWidth = max(1, totalWidth - thumbDiameter)
        let fraction = Double(min(max((x - thumbDiameter / 2) / usableWidth, 0), 1))
        let targetWidth = minWidth + fraction * (maxWidth - minWidth)
        return options.min {
            abs(Double($0.width) - targetWidth) < abs(Double($1.width) - targetWidth)
        }
    }
}

/// Smooth draggable slider for monitor-supported refresh rates (snaps cleanly to valid hardware Hz stops).
struct SmoothRefreshRateSlider: View {
    let rates: [Double]
    let currentRate: Double
    let onPreview: (Double) -> Void
    let onCommit: (Double) -> Void

    @State private var dragFraction: CGFloat?

    private let trackHeight: CGFloat = 4.5
    private let thumbDiameter: CGFloat = 14

    private var minRate: Double { rates.first ?? 60 }
    private var maxRate: Double { rates.last ?? 144 }

    private func fraction(for rate: Double) -> CGFloat {
        let span = maxRate - minRate
        guard span > 0 else { return 1 }
        return CGFloat(min(max((rate - minRate) / span, 0), 1))
    }

    private var displayedFraction: CGFloat {
        dragFraction ?? fraction(for: currentRate)
    }

    var body: some View {
        GeometryReader { geo in
            let usableWidth = max(1, geo.size.width - thumbDiameter)
            let thumbCenterX = thumbDiameter / 2 + displayedFraction * usableWidth
            let isDragging = dragFraction != nil
            let activeThumbSize = isDragging ? thumbDiameter + 2 : thumbDiameter

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.16))
                    .frame(height: trackHeight)

                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: max(trackHeight, thumbCenterX), height: trackHeight)

                // Subtle anchor dots marking each hardware-supported Hz stop
                ForEach(rates, id: \.self) { rate in
                    let stopX = thumbDiameter / 2 + fraction(for: rate) * usableWidth
                    Circle()
                        .fill(stopX <= thumbCenterX ? Color.white.opacity(0.85) : Color.primary.opacity(0.32))
                        .frame(width: 4, height: 4)
                        .position(x: stopX, y: geo.size.height / 2)
                }

                Circle()
                    .fill(Color.white)
                    .frame(width: activeThumbSize, height: activeThumbSize)
                    .overlay(
                        Circle()
                            .stroke(Color.black.opacity(0.16), lineWidth: 0.5)
                    )
                    .shadow(color: .black.opacity(0.28), radius: isDragging ? 3 : 1.5, y: 1)
                    .position(x: thumbCenterX, y: geo.size.height / 2)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let frac = min(max((value.location.x - thumbDiameter / 2) / usableWidth, 0), 1)
                        dragFraction = frac
                        if let snapped = nearestRate(forFraction: Double(frac)) {
                            onPreview(snapped)
                        }
                    }
                    .onEnded { value in
                        let frac = min(max((value.location.x - thumbDiameter / 2) / usableWidth, 0), 1)
                        dragFraction = nil
                        if let snapped = nearestRate(forFraction: Double(frac)) {
                            onCommit(snapped)
                        }
                    }
            )
        }
        .frame(height: 18)
    }

    private func nearestRate(forFraction frac: Double) -> Double? {
        guard !rates.isEmpty else { return nil }
        let target = minRate + frac * (maxRate - minRate)
        return rates.min { abs($0 - target) < abs($1 - target) }
    }
}
