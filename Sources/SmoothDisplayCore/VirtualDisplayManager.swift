import Foundation
import CoreGraphics
import CSmoothDisplayBridge

/// Manages BetterDisplay-style in-memory Virtual HiDPI Displays (Dummy Screens)
/// powered by CoreGraphics's CGVirtualDisplay.
@MainActor
public final class VirtualDisplayManager: ObservableObject {
    public struct ActiveVirtualDisplay: Identifiable {
        public let id: UUID
        public let preset: VirtualDisplayPreset
        public let displayID: CGDirectDisplayID
        fileprivate let handle: CGVirtualDisplay
    }

    @Published public private(set) var activeDisplays: [ActiveVirtualDisplay] = []
    @Published public private(set) var lastError: String?

    public var isSupported: Bool {
        SDVirtualDisplayIsSupported()
    }

    private var nextSerial: UInt32 = 1001
    private let queue = DispatchQueue(label: "com.smoothdisplay.virtualdisplay", qos: .userInteractive)

    public init() {}

    @discardableResult
    public func createVirtualDisplay(preset: VirtualDisplayPreset) -> ActiveVirtualDisplay? {
        guard isSupported else {
            lastError = "当前 macOS 版本不支持 CGVirtualDisplay"
            return nil
        }

        // Compute realistic physical dimensions in mm from diagonal inches and aspect ratio
        let aspect = Double(preset.maxPixelWidth) / Double(preset.maxPixelHeight)
        let diagMM = preset.diagonalInches * 25.4
        let heightMM = diagMM / sqrt(aspect * aspect + 1.0)
        let widthMM = heightMM * aspect

        // Generate smooth HiDPI modes (logical widths stepped cleanly up to half of maxPixelWidth)
        let logicalMaxW = Int(preset.maxPixelWidth / 2)
        let logicalResolutions = HiDPIOverrideManager.generateLogicalResolutions(
            nativeWidth: logicalMaxW,
            nativeHeight: Int(preset.maxPixelHeight / 2),
            preset: .smooth32
        )

        var modeSpecs: [[NSNumber]] = []
        // Always include the native 2x logical resolution first
        modeSpecs.append([
            NSNumber(value: logicalMaxW),
            NSNumber(value: Int(preset.maxPixelHeight / 2)),
            NSNumber(value: preset.refreshRate)
        ])
        for res in logicalResolutions.reversed() {
            if res.width == logicalMaxW { continue }
            modeSpecs.append([
                NSNumber(value: res.width),
                NSNumber(value: res.height),
                NSNumber(value: preset.refreshRate)
            ])
        }

        let serial = nextSerial
        nextSerial += 1

        guard let vd = SDCreateVirtualDisplay(
            preset.name,
            preset.maxPixelWidth,
            preset.maxPixelHeight,
            CGSize(width: widthMM, height: heightMM),
            serial,
            modeSpecs,
            true,
            queue
        ) else {
            lastError = "创建虚拟高分屏失败"
            return nil
        }

        let item = ActiveVirtualDisplay(
            id: UUID(),
            preset: preset,
            displayID: vd.displayID,
            handle: vd
        )
        activeDisplays.append(item)
        lastError = nil
        return item
    }

    public func destroyVirtualDisplay(id: UUID) {
        activeDisplays.removeAll { $0.id == id }
    }

    public func destroyAll() {
        activeDisplays.removeAll()
    }
}
