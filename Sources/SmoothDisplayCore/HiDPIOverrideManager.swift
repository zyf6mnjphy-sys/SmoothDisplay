import Foundation

/// Generates, inspects, backs up, installs, and removes macOS DisplayVendorID HiDPI override plists
/// compatible with Apple Silicon and Intel Macs.
public enum HiDPIOverrideManager {
    public static let overridesBaseDirectory = "/Library/Displays/Contents/Resources/Overrides"

    public enum OverrideError: LocalizedError {
        case invalidParameters(String)
        case serializationFailed(String)
        case adminCancelledOrFailed(String)

        public var errorDescription: String? {
            switch self {
            case .invalidParameters(let msg): return "参数无效：\(msg)"
            case .serializationFailed(let msg): return "生成配置文件失败：\(msg)"
            case .adminCancelledOrFailed(let msg): return "管理员授权失败或已取消：\(msg)"
            }
        }
    }

    public static func overrideDirectoryPath(vendorID: UInt32) -> String {
        let vendorHex = String(format: "%x", vendorID)
        return "\(overridesBaseDirectory)/DisplayVendorID-\(vendorHex)"
    }

    public static func overrideFilePath(vendorID: UInt32, productID: UInt32) -> String {
        let productHex = String(format: "%x", productID)
        return "\(overrideDirectoryPath(vendorID: vendorID))/DisplayProductID-\(productHex)"
    }

    /// Inspects whether an override plist already exists for the specified display.
    public static func inspectStatus(vendorID: UInt32, productID: UInt32) -> HiDPIOverrideStatus {
        let path = overrideFilePath(vendorID: vendorID, productID: productID)
        guard FileManager.default.fileExists(atPath: path),
              let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            return .none
        }
        let entries = (plist["scale-resolutions"] as? [Data])?.count ?? 0
        return .active(path: path, entryCount: entries)
    }

    /// Encodes a single 16-byte Apple Silicon HiDPI entry:
    /// [pixelWidth: UInt32 BE][pixelHeight: UInt32 BE][0x00000009 BE][0x00200000 BE]
    public static func encodeHiDPIEntry(pixelWidth: Int, pixelHeight: Int) -> Data {
        var bytes = Data(capacity: 16)
        appendBigEndianUInt32(UInt32(pixelWidth), to: &bytes)
        appendBigEndianUInt32(UInt32(pixelHeight), to: &bytes)
        appendBigEndianUInt32(0x0000_0009, to: &bytes)
        appendBigEndianUInt32(0x0020_0000, to: &bytes)
        return bytes
    }

    /// Encodes an 8-byte resolution entry:
    /// [width: UInt32 BE][height: UInt32 BE]
    public static func encodeBasicEntry(width: Int, height: Int) -> Data {
        var bytes = Data(capacity: 8)
        appendBigEndianUInt32(UInt32(width), to: &bytes)
        appendBigEndianUInt32(UInt32(height), to: &bytes)
        return bytes
    }

    private static func appendBigEndianUInt32(_ value: UInt32, to data: inout Data) {
        var big = value.bigEndian
        withUnsafeBytes(of: &big) { data.append(contentsOf: $0) }
    }

    /// Generates logical HiDPI target resolutions matching the display's aspect ratio.
    public static func generateLogicalResolutions(
        nativeWidth: Int,
        nativeHeight: Int,
        preset: HiDPIStepPreset,
        extraResolutions: [LogicalResolution] = []
    ) -> [LogicalResolution] {
        guard nativeWidth >= 800, nativeHeight >= 600 else {
            return extraResolutions
        }

        let aspect = Double(nativeWidth) / Double(nativeHeight)
        var results: [LogicalResolution] = []
        var seen = Set<LogicalResolution>()

        func add(_ w: Int, _ h: Int) {
            guard w >= 640, h >= 360, w * 2 <= 7680, h * 2 <= 4320 else { return }
            let item = LogicalResolution(width: w, height: h)
            if seen.insert(item).inserted {
                results.append(item)
            }
        }

        switch preset {
        case .smooth16, .smooth32:
            let step = (preset == .smooth16) ? 16 : 32
            // From ~45% of native width (min 1024) up to native width (capped safely for 4K/2K)
            let minW = max(1024, align(Int(Double(nativeWidth) * 0.45), to: step))
            let maxW = min(3840, align(nativeWidth, to: step))
            var w = minW
            while w <= maxW {
                let h = Int((Double(w) / aspect).rounded())
                add(w, h)
                w += step
            }
            // Ensure classic standard anchor resolutions are always included if matching aspect
            for anchor in standardAnchors(forAspect: aspect, maxWidth: maxW) {
                add(anchor.width, anchor.height)
            }

        case .curated:
            let maxW = min(3840, nativeWidth)
            for anchor in standardAnchors(forAspect: aspect, maxWidth: maxW) {
                add(anchor.width, anchor.height)
            }
            // Also include 75%, 80%, 90% of native width
            for ratio in [0.5, 0.625, 0.75, 0.8, 0.875, 0.9, 1.0] {
                let w = align(Int((Double(nativeWidth) * ratio).rounded()), to: 16)
                let h = Int((Double(w) / aspect).rounded())
                add(w, h)
            }
        }

        for extra in extraResolutions {
            add(extra.width, extra.height)
        }

        return results.sorted { $0.width < $1.width }
    }

    private static func align(_ value: Int, to step: Int) -> Int {
        guard step > 0 else { return value }
        return ((value + step / 2) / step) * step
    }

    private static func standardAnchors(forAspect aspect: Double, maxWidth: Int) -> [LogicalResolution] {
        let candidates: [LogicalResolution]
        if abs(aspect - 16.0 / 9.0) < 0.05 {
            candidates = [
                LogicalResolution(width: 1280, height: 720),
                LogicalResolution(width: 1440, height: 810),
                LogicalResolution(width: 1536, height: 864),
                LogicalResolution(width: 1600, height: 900),
                LogicalResolution(width: 1728, height: 972),
                LogicalResolution(width: 1792, height: 1008),
                LogicalResolution(width: 1920, height: 1080),
                LogicalResolution(width: 2048, height: 1152),
                LogicalResolution(width: 2304, height: 1296),
                LogicalResolution(width: 2560, height: 1440),
                LogicalResolution(width: 3008, height: 1692),
                LogicalResolution(width: 3200, height: 1800)
            ]
        } else if abs(aspect - 16.0 / 10.0) < 0.05 {
            candidates = [
                LogicalResolution(width: 1280, height: 800),
                LogicalResolution(width: 1440, height: 900),
                LogicalResolution(width: 1680, height: 1050),
                LogicalResolution(width: 1920, height: 1200),
                LogicalResolution(width: 2048, height: 1280),
                LogicalResolution(width: 2304, height: 1440),
                LogicalResolution(width: 2560, height: 1600)
            ]
        } else if aspect > 2.1 {
            // 21:9 ultrawide
            candidates = [
                LogicalResolution(width: 1720, height: 720),
                LogicalResolution(width: 1920, height: 800),
                LogicalResolution(width: 2160, height: 900),
                LogicalResolution(width: 2560, height: 1080),
                LogicalResolution(width: 2880, height: 1200),
                LogicalResolution(width: 3072, height: 1280),
                LogicalResolution(width: 3440, height: 1440)
            ]
        } else {
            candidates = []
        }
        return candidates.filter { $0.width <= maxWidth }
    }

    /// Builds the XML plist Data ready to be installed at DisplayVendorID-XXXX/DisplayProductID-XXXX.
    public static func buildOverridePlistData(
        vendorID: UInt32,
        productID: UInt32,
        displayName: String? = nil,
        logicalResolutions: [LogicalResolution]
    ) throws -> Data {
        guard vendorID > 0, productID > 0 else {
            throw OverrideError.invalidParameters("VendorID 或 ProductID 为 0")
        }
        guard !logicalResolutions.isEmpty else {
            throw OverrideError.invalidParameters("分辨率列表不能为空")
        }

        var scaleDataEntries: [Data] = []
        var seen = Set<Data>()

        func appendUnique(_ d: Data) {
            if seen.insert(d).inserted {
                scaleDataEntries.append(d)
            }
        }

        for res in logicalResolutions {
            let backingW = res.width * 2
            let backingH = res.height * 2
            // 16-byte HiDPI scaled entry (Apple Silicon + Intel WindowServer)
            appendUnique(encodeHiDPIEntry(pixelWidth: backingW, pixelHeight: backingH))
            // 8-byte 2x backing entry
            appendUnique(encodeBasicEntry(width: backingW, height: backingH))
            // 8-byte 1x logical entry
            appendUnique(encodeBasicEntry(width: res.width, height: res.height))
        }

        var dict: [String: Any] = [
            "DisplayVendorID": Int(vendorID),
            "DisplayProductID": Int(productID),
            "scale-resolutions": scaleDataEntries
        ]
        if let displayName, !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            dict["DisplayProductName"] = displayName
        }

        do {
            let data = try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
            return data
        } catch {
            throw OverrideError.serializationFailed(error.localizedDescription)
        }
    }

    /// Backs up any existing override plist into ~/Library/Application Support/SmoothDisplay/Backups/
    @discardableResult
    public static func backupExistingOverride(vendorID: UInt32, productID: UInt32) -> URL? {
        let sourcePath = overrideFilePath(vendorID: vendorID, productID: productID)
        guard FileManager.default.fileExists(atPath: sourcePath) else { return nil }

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let backupDir = appSupport.appendingPathComponent("SmoothDisplay/Backups", isDirectory: true)
        try? FileManager.default.createDirectory(at: backupDir, withIntermediateDirectories: true)

        let formatter = ISO8601DateFormatter()
        let stamp = formatter.string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let filename = String(format: "DisplayVendorID-%x_DisplayProductID-%x_%@.plist", vendorID, productID, stamp)
        let dest = backupDir.appendingPathComponent(filename)
        try? FileManager.default.copyItem(at: URL(fileURLWithPath: sourcePath), to: dest)
        return dest
    }

    /// Installs the generated HiDPI override plist using macOS's native administrator authorization dialog.
    public static func installOverride(
        vendorID: UInt32,
        productID: UInt32,
        displayName: String?,
        logicalResolutions: [LogicalResolution]
    ) throws -> String {
        let plistData = try buildOverridePlistData(
            vendorID: vendorID,
            productID: productID,
            displayName: displayName,
            logicalResolutions: logicalResolutions
        )

        // Backup existing file if any
        _ = backupExistingOverride(vendorID: vendorID, productID: productID)

        // Stage to temporary file
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("SmoothDisplay_\(UUID().uuidString).plist")
        try plistData.write(to: tempURL, options: .atomic)
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let targetDir = overrideDirectoryPath(vendorID: vendorID)
        let targetFile = overrideFilePath(vendorID: vendorID, productID: productID)

        let shellCommand = """
        mkdir -p '\(shellEscape(targetDir))' && \
        cp '\(shellEscape(tempURL.path))' '\(shellEscape(targetFile))' && \
        chown root:wheel '\(shellEscape(targetFile))' && \
        chmod 644 '\(shellEscape(targetFile))' && \
        defaults write /Library/Preferences/com.apple.windowserver DisplayResolutionEnabled -bool true
        """

        try runWithAdminPrivileges(shellCommand)
        return targetFile
    }

    /// Removes the DisplayVendorID override plist for this monitor via native admin authorization.
    public static func removeOverride(vendorID: UInt32, productID: UInt32) throws {
        _ = backupExistingOverride(vendorID: vendorID, productID: productID)
        let targetDir = overrideDirectoryPath(vendorID: vendorID)
        let targetFile = overrideFilePath(vendorID: vendorID, productID: productID)

        let shellCommand = """
        rm -f '\(shellEscape(targetFile))' && \
        rmdir '\(shellEscape(targetDir))' 2>/dev/null || true
        """
        try runWithAdminPrivileges(shellCommand)
    }

    private static func shellEscape(_ path: String) -> String {
        path.replacingOccurrences(of: "'", with: "'\\''")
    }

    private static func runWithAdminPrivileges(_ shellCommand: String) throws {
        let escapedForAppleScript = shellCommand
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script = "do shell script \"\(escapedForAppleScript)\" with administrator privileges"

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]

        let errorPipe = Pipe()
        process.standardError = errorPipe

        try process.run()
        process.waitUntilExit()

        if process.terminationStatus != 0 {
            let errData = errorPipe.fileHandleForReading.readDataToEndOfFile()
            let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "未知错误"
            throw OverrideError.adminCancelledOrFailed(errText)
        }
    }
}
