import Foundation
import CoreGraphics

/// Represents a deduplicated logical resolution entry (grouped across refresh rates).
public struct ResolutionOption: Identifiable, Hashable, Sendable {
    public let width: Int
    public let height: Int
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let isHiDPI: Bool
    public let refreshRates: [Double]

    public var id: String {
        "\(width)x\(height)-\(isHiDPI ? "hidpi" : "lodpi")"
    }

    public var aspectRatio: Double {
        guard height > 0 else { return 16.0 / 9.0 }
        return Double(width) / Double(height)
    }

    public var label: String {
        "\(width) × \(height)"
    }

    public var pixelLabel: String {
        "\(pixelWidth) × \(pixelHeight)"
    }

    public var scaleFactor: Double {
        guard width > 0 else { return 1.0 }
        return Double(pixelWidth) / Double(width)
    }

    public init(
        width: Int,
        height: Int,
        pixelWidth: Int,
        pixelHeight: Int,
        isHiDPI: Bool,
        refreshRates: [Double]
    ) {
        self.width = width
        self.height = height
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.isHiDPI = isHiDPI
        self.refreshRates = refreshRates
    }

    public func matchesAspectRatio(_ targetAspect: Double, tolerance: Double = 0.035) -> Bool {
        abs(aspectRatio - targetAspect) <= tolerance
    }
}

/// Represents the status of the macOS DisplayVendorID override plist for a monitor.
public enum HiDPIOverrideStatus: Equatable, Sendable {
    case none
    case active(path: String, entryCount: Int)

    public var isActive: Bool {
        if case .active = self { return true }
        return false
    }

    public var summaryText: String {
        switch self {
        case .none:
            return "未安装自定义 HiDPI 配置"
        case .active(_, let count):
            return "已启用 HiDPI 配置（\(count) 项缩放条目）"
        }
    }
}

/// Snapshot of a connected display and all of its supported resolution modes.
public struct DisplayInfo: Identifiable, Equatable, Sendable {
    public let id: CGDirectDisplayID
    public let name: String
    public let vendorID: UInt32
    public let productID: UInt32
    public let isBuiltIn: Bool
    public let isMain: Bool
    public let isMirrored: Bool
    public let currentWidth: Int
    public let currentHeight: Int
    public let currentPixelWidth: Int
    public let currentPixelHeight: Int
    public let currentRefreshRate: Double
    public let currentIsHiDPI: Bool
    public let nativePixelWidth: Int
    public let nativePixelHeight: Int
    public let resolutions: [ResolutionOption]
    public let hidpiOverrideStatus: HiDPIOverrideStatus

    public var vendorHex: String {
        String(format: "%x", vendorID)
    }

    public var productHex: String {
        String(format: "%x", productID)
    }

    public var nativeAspectRatio: Double {
        guard nativePixelHeight > 0 else { return 16.0 / 9.0 }
        return Double(nativePixelWidth) / Double(nativePixelHeight)
    }

    public var currentResolutionOption: ResolutionOption? {
        resolutions.first {
            $0.width == currentWidth && $0.height == currentHeight && $0.isHiDPI == currentIsHiDPI
        }
    }

    public var hidpiCount: Int {
        resolutions.filter(\.isHiDPI).count
    }

    public var lodpiCount: Int {
        resolutions.filter { !$0.isHiDPI }.count
    }

    /// Whether the given option is the panel's exact 1:1 native pixel resolution.
    public func isNativeResolution(_ option: ResolutionOption) -> Bool {
        option.width == nativePixelWidth && option.height == nativePixelHeight
    }

    /// Logical width percentage relative to the display's native pixel width (BetterDisplay convention).
    /// e.g. 2048×1152 on a 2560×1440 panel => 80%, 2560×1440 => 100%.
    public func scalingPercentage(for option: ResolutionOption) -> Int {
        guard nativePixelWidth > 0 else { return 100 }
        return max(1, Int((Double(option.width) / Double(nativePixelWidth) * 100.0).rounded()))
    }

    public func filteredResolutions(hidpiOnly: Bool, matchNativeAspect: Bool) -> [ResolutionOption] {
        let hasNativeHiDPI = resolutions.contains { isNativeResolution($0) && $0.isHiDPI }

        let filtered = resolutions.filter { option in
            if matchNativeAspect && !option.matchesAspectRatio(nativeAspectRatio) { return false }
            if hidpiOnly {
                // Always retain the panel's 100% native 1:1 resolution when no 2x HiDPI native mode exists
                if option.isHiDPI { return true }
                return !hasNativeHiDPI && isNativeResolution(option)
            }
            return true
        }
        // Fallback so slider is never empty if a display has no HiDPI modes yet
        if filtered.isEmpty && hidpiOnly {
            return resolutions.filter { !matchNativeAspect || $0.matchesAspectRatio(nativeAspectRatio) }
        }
        return filtered
    }

    /// Deduplicated resolutions for the smooth slider (one best entry per logical width, preferring HiDPI).
    public func sliderResolutions(hidpiOnly: Bool, matchNativeAspect: Bool) -> [ResolutionOption] {
        let base = filteredResolutions(hidpiOnly: hidpiOnly, matchNativeAspect: matchNativeAspect)
        var bestByWidth: [Int: ResolutionOption] = [:]
        for opt in base {
            if let existing = bestByWidth[opt.width] {
                if opt.isHiDPI && !existing.isHiDPI {
                    bestByWidth[opt.width] = opt
                }
            } else {
                bestByWidth[opt.width] = opt
            }
        }
        return bestByWidth.values.sorted { $0.width < $1.width }
    }
}

/// Granularity presets for generating smooth-scaling HiDPI override plists.
public enum HiDPIStepPreset: String, CaseIterable, Identifiable, Sendable {
    case smooth16 = "smooth16"
    case smooth32 = "smooth32"
    case curated = "curated"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .smooth16: return "超平滑 (16px 步进)"
        case .smooth32: return "均衡平滑 (32px 步进)"
        case .curated: return "精选常用档位"
        }
    }

    public var subtitle: String {
        switch self {
        case .smooth16: return "类似 BetterDisplay 平滑滑块，提供约 80~120 档精细 HiDPI 分辨率"
        case .smooth32: return "更精简的系统列表，提供约 40~60 档平滑 HiDPI 分辨率"
        case .curated: return "仅注入常见黄金比例 HiDPI 档位（如 1600×900 / 1920×1080 / 2048×1152）"
        }
    }
}

/// Represents a simple logical width × height pair.
public struct LogicalResolution: Hashable, Codable, Sendable, Identifiable {
    public let width: Int
    public let height: Int

    public var id: String { "\(width)x\(height)" }
    public var label: String { "\(width) × \(height)" }

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }
}

/// Preset definition for creating an in-memory CGVirtualDisplay HiDPI dummy screen.
public struct VirtualDisplayPreset: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let aspectLabel: String
    public let maxPixelWidth: UInt32
    public let maxPixelHeight: UInt32
    public let refreshRate: Double
    public let diagonalInches: Double

    public static let presets: [VirtualDisplayPreset] = [
        VirtualDisplayPreset(
            id: "16x9-4k",
            name: "SmoothDisplay 4K (16:9)",
            aspectLabel: "16:9 · 最高 3840×2160 HiDPI",
            maxPixelWidth: 3840,
            maxPixelHeight: 2160,
            refreshRate: 60.0,
            diagonalInches: 27.0
        ),
        VirtualDisplayPreset(
            id: "16x9-2k",
            name: "SmoothDisplay 2K (16:9)",
            aspectLabel: "16:9 · 最高 2560×1440 HiDPI",
            maxPixelWidth: 5120,
            maxPixelHeight: 2880,
            refreshRate: 60.0,
            diagonalInches: 27.0
        ),
        VirtualDisplayPreset(
            id: "16x10-retina",
            name: "SmoothDisplay 16:10 Retina",
            aspectLabel: "16:10 · 最高 3840×2400 HiDPI",
            maxPixelWidth: 3840,
            maxPixelHeight: 2400,
            refreshRate: 60.0,
            diagonalInches: 16.0
        ),
        VirtualDisplayPreset(
            id: "21x9-uw",
            name: "SmoothDisplay 21:9 超宽屏",
            aspectLabel: "21:9 · 最高 5120×2160 HiDPI",
            maxPixelWidth: 5120,
            maxPixelHeight: 2160,
            refreshRate: 60.0,
            diagonalInches: 34.0
        )
    ]
}

/// Saved favorite resolution for quick one-click switching.
public struct FavoriteResolution: Codable, Hashable, Identifiable, Sendable {
    public let width: Int
    public let height: Int
    public let isHiDPI: Bool

    public var id: String { "\(width)x\(height)-\(isHiDPI ? "h" : "l")" }
    public var label: String { "\(width)×\(height)" }

    public init(width: Int, height: Int, isHiDPI: Bool = true) {
        self.width = width
        self.height = height
        self.isHiDPI = isHiDPI
    }
}
