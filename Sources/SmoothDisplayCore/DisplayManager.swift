import Foundation
import CoreGraphics
import AppKit

/// Manages real-time enumeration, smooth resolution switching, refresh rate selection,
/// favorites, undo/safety-revert, and reconfiguration callbacks for all connected displays.
@MainActor
public final class DisplayManager: ObservableObject {
    @Published public private(set) var displays: [DisplayInfo] = []
    @Published public var selectedDisplayID: CGDirectDisplayID = CGMainDisplayID()

    // User preferences persisted in UserDefaults
    @Published public var hidpiOnly: Bool {
        didSet { UserDefaults.standard.set(hidpiOnly, forKey: Keys.hidpiOnly) }
    }
    @Published public var matchNativeAspect: Bool {
        didSet { UserDefaults.standard.set(matchNativeAspect, forKey: Keys.matchNativeAspect) }
    }
    @Published public var useSmoothFade: Bool {
        didSet { UserDefaults.standard.set(useSmoothFade, forKey: Keys.useSmoothFade) }
    }
    @Published public var enableSafetyRevert: Bool {
        didSet { UserDefaults.standard.set(enableSafetyRevert, forKey: Keys.enableSafetyRevert) }
    }
    @Published public var showResolutionInMenuBar: Bool {
        didSet { UserDefaults.standard.set(showResolutionInMenuBar, forKey: Keys.showResolutionInMenuBar) }
    }
    @Published public var favorites: [FavoriteResolution] {
        didSet { saveFavorites() }
    }

    // Undo & safety revert state
    public struct RevertState: Equatable {
        public let displayID: CGDirectDisplayID
        public let previousWidth: Int
        public let previousHeight: Int
        public let previousIsHiDPI: Bool
        public let previousRefreshRate: Double
        public var secondsRemaining: Int
    }

    @Published public private(set) var pendingRevert: RevertState?
    @Published public private(set) var lastStatusMessage: String?

    private var previousModeByDisplay: [CGDirectDisplayID: CGDisplayMode] = [:]
    private var modesByDisplay: [CGDirectDisplayID: [CGDisplayMode]] = [:]
    private var revertTimer: Timer?
    private var isReconfigurationRegistered = false

    private enum Keys {
        static let hidpiOnly = "SD.hidpiOnly"
        static let matchNativeAspect = "SD.matchNativeAspect"
        static let useSmoothFade = "SD.useSmoothFade"
        static let enableSafetyRevert = "SD.enableSafetyRevert"
        static let showResolutionInMenuBar = "SD.showResolutionInMenuBar"
        static let favorites = "SD.favorites"
    }

    public init() {
        let ud = UserDefaults.standard
        self.hidpiOnly = ud.object(forKey: Keys.hidpiOnly) as? Bool ?? true
        self.matchNativeAspect = ud.object(forKey: Keys.matchNativeAspect) as? Bool ?? true
        self.useSmoothFade = ud.object(forKey: Keys.useSmoothFade) as? Bool ?? true
        self.enableSafetyRevert = ud.object(forKey: Keys.enableSafetyRevert) as? Bool ?? false
        self.showResolutionInMenuBar = ud.object(forKey: Keys.showResolutionInMenuBar) as? Bool ?? false
        self.favorites = Self.loadFavorites()

        refreshDisplays()
        registerDisplayCallback()
    }

    deinit {
        revertTimer?.invalidate()
        if isReconfigurationRegistered {
            let unmanaged = Unmanaged.passUnretained(self).toOpaque()
            CGDisplayRemoveReconfigurationCallback(displayReconfigurationCallback, unmanaged)
        }
    }

    public var selectedDisplay: DisplayInfo? {
        displays.first { $0.id == selectedDisplayID } ?? displays.first
    }

    public var menuBarSummary: String {
        guard let d = selectedDisplay else { return "" }
        let hz = d.currentRefreshRate > 0 ? " \(Int(d.currentRefreshRate.rounded()))Hz" : ""
        return "\(d.currentWidth)×\(d.currentHeight)\(hz)"
    }

    // MARK: - Enumeration

    public func refreshDisplays() {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else {
            displays = []
            return
        }

        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else {
            return
        }

        let screenNamesByID = Self.screenNameMap()
        var newDisplays: [DisplayInfo] = []
        var newModeCache: [CGDirectDisplayID: [CGDisplayMode]] = [:]

        for id in ids.prefix(Int(count)) {
            guard let currentMode = CGDisplayCopyDisplayMode(id) else { continue }
            let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
            let rawModes = (CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode]) ?? [currentMode]
            let usableModes = rawModes.filter { $0.isUsableForDesktopGUI() }
            let activeModes = usableModes.isEmpty ? rawModes : usableModes

            newModeCache[id] = activeModes

            let groupedOptions = Self.groupModes(activeModes)

            // Estimate native panel resolution (largest pixel dimensions among non-HiDPI modes, fallback to largest pixelWidth)
            let nativeCandidate = activeModes
                .filter { $0.pixelWidth == $0.width && $0.pixelHeight == $0.height }
                .max { ($0.width * $0.height) < ($1.width * $1.height) }
                ?? activeModes.max { ($0.pixelWidth * $0.pixelHeight) < ($1.pixelWidth * $1.pixelHeight) }
                ?? currentMode

            let vendorID = CGDisplayVendorNumber(id)
            let productID = CGDisplayModelNumber(id)
            let isBuiltIn = CGDisplayIsBuiltin(id) != 0
            let isMain = CGDisplayIsMain(id) != 0
            let isMirrored = CGDisplayMirrorsDisplay(id) != kCGNullDirectDisplay

            let name = screenNamesByID[id] ?? (isBuiltIn ? "内建视网膜显示器" : "显示器 #\(id)")
            let overrideStatus = HiDPIOverrideManager.inspectStatus(vendorID: vendorID, productID: productID)

            let info = DisplayInfo(
                id: id,
                name: name,
                vendorID: vendorID,
                productID: productID,
                isBuiltIn: isBuiltIn,
                isMain: isMain,
                isMirrored: isMirrored,
                currentWidth: currentMode.width,
                currentHeight: currentMode.height,
                currentPixelWidth: currentMode.pixelWidth,
                currentPixelHeight: currentMode.pixelHeight,
                currentRefreshRate: currentMode.refreshRate,
                currentIsHiDPI: currentMode.pixelWidth > currentMode.width,
                nativePixelWidth: nativeCandidate.pixelWidth,
                nativePixelHeight: nativeCandidate.pixelHeight,
                resolutions: groupedOptions,
                hidpiOverrideStatus: overrideStatus
            )
            newDisplays.append(info)
        }

        // Main display first, then external displays sorted by name
        newDisplays.sort { lhs, rhs in
            if lhs.isMain != rhs.isMain { return lhs.isMain }
            return lhs.name < rhs.name
        }

        self.modesByDisplay = newModeCache
        self.displays = newDisplays

        if !newDisplays.contains(where: { $0.id == selectedDisplayID }), let first = newDisplays.first {
            selectedDisplayID = first.id
        }
    }

    private static func screenNameMap() -> [CGDirectDisplayID: String] {
        var map: [CGDirectDisplayID: String] = [:]
        for screen in NSScreen.screens {
            if let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
                map[CGDirectDisplayID(num.uint32Value)] = screen.localizedName
            }
        }
        return map
    }

    /// Groups raw CGDisplayMode items into deduplicated ResolutionOptions sorted by logical width ascending.
    public static func groupModes(_ modes: [CGDisplayMode]) -> [ResolutionOption] {
        struct Key: Hashable {
            let width: Int
            let height: Int
            let isHiDPI: Bool
        }
        struct Bucket {
            var pixelWidth: Int
            var pixelHeight: Int
            var rates: [Double]
        }

        var buckets: [Key: Bucket] = [:]
        for m in modes {
            let isHiDPI = m.pixelWidth > m.width
            let key = Key(width: m.width, height: m.height, isHiDPI: isHiDPI)
            let roundedRate = (m.refreshRate * 100).rounded() / 100.0
            if var existing = buckets[key] {
                if !existing.rates.contains(where: { abs($0 - roundedRate) < 0.05 }) {
                    existing.rates.append(roundedRate)
                }
                if m.pixelWidth > existing.pixelWidth {
                    existing.pixelWidth = m.pixelWidth
                    existing.pixelHeight = m.pixelHeight
                }
                buckets[key] = existing
            } else {
                buckets[key] = Bucket(
                    pixelWidth: m.pixelWidth,
                    pixelHeight: m.pixelHeight,
                    rates: [roundedRate]
                )
            }
        }

        return buckets.map { key, bucket in
            ResolutionOption(
                width: key.width,
                height: key.height,
                pixelWidth: bucket.pixelWidth,
                pixelHeight: bucket.pixelHeight,
                isHiDPI: key.isHiDPI,
                refreshRates: bucket.rates.sorted(by: >)
            )
        }.sorted { lhs, rhs in
            if lhs.width != rhs.width { return lhs.width < rhs.width }
            if lhs.height != rhs.height { return lhs.height < rhs.height }
            return lhs.isHiDPI && !rhs.isHiDPI
        }
    }

    // MARK: - Smooth Switching

    /// Finds the best matching CGDisplayMode for the target resolution and preferred refresh rate.
    public static func selectBestMode(
        from modes: [CGDisplayMode],
        width: Int,
        height: Int,
        isHiDPI: Bool,
        preferredRefreshRate: Double?
    ) -> CGDisplayMode? {
        let matching = modes.filter {
            $0.width == width && $0.height == height && ($0.pixelWidth > $0.width) == isHiDPI
        }
        guard !matching.isEmpty else { return nil }

        if let targetHz = preferredRefreshRate, targetHz > 0 {
            return matching.min { lhs, rhs in
                let dl = abs(lhs.refreshRate - targetHz)
                let dr = abs(rhs.refreshRate - targetHz)
                if abs(dl - dr) > 0.05 { return dl < dr }
                return lhs.pixelWidth > rhs.pixelWidth
            }
        }
        return matching.max { lhs, rhs in
            if abs(lhs.refreshRate - rhs.refreshRate) > 0.05 {
                return lhs.refreshRate < rhs.refreshRate
            }
            return lhs.pixelWidth < rhs.pixelWidth
        }
    }

    @discardableResult
    public func applyResolution(
        displayID: CGDirectDisplayID,
        option: ResolutionOption,
        preferredRefreshRate: Double? = nil,
        recordUndo: Bool = true
    ) -> Bool {
        let currentMode = CGDisplayCopyDisplayMode(displayID)
        let targetHz = preferredRefreshRate ?? currentMode?.refreshRate

        let candidates = modesByDisplay[displayID] ?? (CGDisplayCopyAllDisplayModes(
            displayID,
            [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
        ) as? [CGDisplayMode] ?? [])

        guard let targetMode = Self.selectBestMode(
            from: candidates,
            width: option.width,
            height: option.height,
            isHiDPI: option.isHiDPI,
            preferredRefreshRate: targetHz
        ) else {
            lastStatusMessage = "未找到匹配的显示模式：\(option.label)"
            return false
        }

        // Skip no-op switch
        if let cur = currentMode,
           cur.width == targetMode.width,
           cur.height == targetMode.height,
           cur.pixelWidth == targetMode.pixelWidth,
           abs(cur.refreshRate - targetMode.refreshRate) < 0.05 {
            return true
        }

        if recordUndo, let cur = currentMode {
            previousModeByDisplay[displayID] = cur
        }

        let success = performModeSwitch(displayID: displayID, to: targetMode, smoothFade: useSmoothFade)
        if success {
            let hzText = targetMode.refreshRate > 0 ? " @ \(Int(targetMode.refreshRate.rounded()))Hz" : ""
            lastStatusMessage = "已切换到 \(targetMode.width)×\(targetMode.height)\(targetMode.pixelWidth > targetMode.width ? " HiDPI" : "")\(hzText)"
            if recordUndo && enableSafetyRevert, let cur = currentMode {
                startSafetyRevertCountdown(displayID: displayID, previousMode: cur)
            } else {
                cancelSafetyRevert()
            }
            refreshDisplays()
        } else {
            lastStatusMessage = "切换分辨率失败，请重试"
        }
        return success
    }

    @discardableResult
    public func applyRefreshRate(displayID: CGDirectDisplayID, refreshRate: Double) -> Bool {
        guard let display = displays.first(where: { $0.id == displayID }),
              let currentOption = display.currentResolutionOption else {
            return false
        }
        return applyResolution(
            displayID: displayID,
            option: currentOption,
            preferredRefreshRate: refreshRate,
            recordUndo: true
        )
    }

    /// Steps one resolution up (+1) or down (-1) in the deduplicated smooth slider list.
    @discardableResult
    public func stepResolution(displayID: CGDirectDisplayID, delta: Int) -> Bool {
        guard let display = displays.first(where: { $0.id == displayID }) else { return false }
        let list = display.sliderResolutions(hidpiOnly: hidpiOnly, matchNativeAspect: matchNativeAspect)
        guard !list.isEmpty else { return false }

        let currentIndex = list.firstIndex {
            $0.width == display.currentWidth && $0.height == display.currentHeight && $0.isHiDPI == display.currentIsHiDPI
        } ?? nearestIndex(in: list, toWidth: display.currentWidth)

        let nextIndex = max(0, min(list.count - 1, currentIndex + delta))
        guard nextIndex != currentIndex else { return false }
        return applyResolution(displayID: displayID, option: list[nextIndex])
    }

    public func nearestIndex(in list: [ResolutionOption], toWidth width: Int) -> Int {
        guard !list.isEmpty else { return 0 }
        return list.enumerated().min {
            abs($0.element.width - width) < abs($1.element.width - width)
        }?.offset ?? 0
    }

    public func canUndo(displayID: CGDirectDisplayID) -> Bool {
        previousModeByDisplay[displayID] != nil
    }

    @discardableResult
    public func undoLastSwitch(displayID: CGDirectDisplayID) -> Bool {
        guard let prev = previousModeByDisplay[displayID] else { return false }
        cancelSafetyRevert()
        let ok = performModeSwitch(displayID: displayID, to: prev, smoothFade: useSmoothFade)
        if ok {
            previousModeByDisplay.removeValue(forKey: displayID)
            lastStatusMessage = "已恢复至 \(prev.width)×\(prev.height)"
            refreshDisplays()
        }
        return ok
    }

    public func confirmCurrentResolution() {
        cancelSafetyRevert()
        lastStatusMessage = "已保留当前分辨率"
    }

    private func startSafetyRevertCountdown(displayID: CGDirectDisplayID, previousMode: CGDisplayMode) {
        cancelSafetyRevert()
        pendingRevert = RevertState(
            displayID: displayID,
            previousWidth: previousMode.width,
            previousHeight: previousMode.height,
            previousIsHiDPI: previousMode.pixelWidth > previousMode.width,
            previousRefreshRate: previousMode.refreshRate,
            secondsRemaining: 12
        )
        revertTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, var state = self.pendingRevert else { return }
                state.secondsRemaining -= 1
                if state.secondsRemaining <= 0 {
                    _ = self.undoLastSwitch(displayID: state.displayID)
                } else {
                    self.pendingRevert = state
                }
            }
        }
    }

    private func cancelSafetyRevert() {
        revertTimer?.invalidate()
        revertTimer = nil
        pendingRevert = nil
    }

    private func performModeSwitch(displayID: CGDirectDisplayID, to mode: CGDisplayMode, smoothFade: Bool) -> Bool {
        var fadeToken: CGDisplayFadeReservationToken = 0
        var acquiredFade = false

        if smoothFade {
            if CGAcquireDisplayFadeReservation(1.5, &fadeToken) == .success {
                acquiredFade = true
                // Gentle brief dim rather than a harsh full blackout
                CGDisplayFade(
                    fadeToken,
                    0.10,
                    Float(kCGDisplayBlendNormal),
                    0.55,
                    0, 0, 0,
                    boolean_t(1)
                )
            }
        }

        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else {
            if acquiredFade {
                CGDisplayFade(fadeToken, 0.12, 0.55, Float(kCGDisplayBlendNormal), 0, 0, 0, boolean_t(0))
                CGReleaseDisplayFadeReservation(fadeToken)
            }
            return false
        }

        let configureErr = CGConfigureDisplayWithDisplayMode(config, displayID, mode, nil)
        let completeErr: CGError
        if configureErr == .success {
            completeErr = CGCompleteDisplayConfiguration(config, .permanently)
        } else {
            CGCancelDisplayConfiguration(config)
            completeErr = configureErr
        }

        if acquiredFade {
            CGDisplayFade(
                fadeToken,
                0.16,
                0.55,
                Float(kCGDisplayBlendNormal),
                0, 0, 0,
                boolean_t(0)
            )
            CGReleaseDisplayFadeReservation(fadeToken)
        }

        return completeErr == .success
    }

    // MARK: - Mirroring Helper

    @discardableResult
    public func setMirroring(secondaryDisplayID: CGDirectDisplayID, masterDisplayID: CGDirectDisplayID?) -> Bool {
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return false }
        let target = masterDisplayID ?? kCGNullDirectDisplay
        let err = CGConfigureDisplayMirrorOfDisplay(config, secondaryDisplayID, target)
        if err == .success {
            let done = CGCompleteDisplayConfiguration(config, .forSession) == .success
            if done { refreshDisplays() }
            return done
        } else {
            CGCancelDisplayConfiguration(config)
            return false
        }
    }

    // MARK: - Favorites

    public func isFavorite(_ option: ResolutionOption) -> Bool {
        favorites.contains { $0.width == option.width && $0.height == option.height && $0.isHiDPI == option.isHiDPI }
    }

    public func toggleFavorite(_ option: ResolutionOption) {
        let item = FavoriteResolution(width: option.width, height: option.height, isHiDPI: option.isHiDPI)
        if let idx = favorites.firstIndex(of: item) {
            favorites.remove(at: idx)
        } else {
            favorites.append(item)
            favorites.sort { $0.width < $1.width }
        }
    }

    private func saveFavorites() {
        if let data = try? JSONEncoder().encode(favorites) {
            UserDefaults.standard.set(data, forKey: Keys.favorites)
        }
    }

    private static func loadFavorites() -> [FavoriteResolution] {
        if let data = UserDefaults.standard.data(forKey: Keys.favorites),
           let decoded = try? JSONDecoder().decode([FavoriteResolution].self, from: data) {
            return decoded
        }
        return [
            FavoriteResolution(width: 1600, height: 900, isHiDPI: true),
            FavoriteResolution(width: 1920, height: 1080, isHiDPI: true),
            FavoriteResolution(width: 2048, height: 1152, isHiDPI: true),
            FavoriteResolution(width: 2304, height: 1296, isHiDPI: true),
            FavoriteResolution(width: 2560, height: 1440, isHiDPI: true)
        ]
    }

    // MARK: - Reconfiguration Callback

    private func registerDisplayCallback() {
        let unmanaged = Unmanaged.passUnretained(self).toOpaque()
        if CGDisplayRegisterReconfigurationCallback(displayReconfigurationCallback, unmanaged) == .success {
            isReconfigurationRegistered = true
        }
    }

    fileprivate func handleDisplayReconfiguration() {
        Task { @MainActor [weak self] in
            // Debounce slightly so WindowServer finishes settling
            try? await Task.sleep(nanoseconds: 180_000_000)
            self?.refreshDisplays()
        }
    }
}

private func displayReconfigurationCallback(
    display: CGDirectDisplayID,
    flags: CGDisplayChangeSummaryFlags,
    userInfo: UnsafeMutableRawPointer?
) {
    guard let userInfo else { return }
    // Only refresh once reconfiguration finishes (not on beginConfigurationFlag)
    if flags.contains(.beginConfigurationFlag) { return }
    let manager = Unmanaged<DisplayManager>.fromOpaque(userInfo).takeUnretainedValue()
    Task { @MainActor in
        manager.handleDisplayReconfiguration()
    }
}
