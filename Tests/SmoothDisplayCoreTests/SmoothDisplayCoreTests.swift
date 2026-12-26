import XCTest
@testable import SmoothDisplayCore

final class SmoothDisplayCoreTests: XCTestCase {

    func testHiDPIEntryBigEndianEncodingMatchesAppleSiliconFormat() {
        // 1520x855 HiDPI -> 2x backing 3040x1710 = 0x0be0 x 0x06ae + flags 0x00000009 0x00200000
        let entry = HiDPIOverrideManager.encodeHiDPIEntry(pixelWidth: 3040, pixelHeight: 1710)
        XCTAssertEqual(entry.count, 16)
        let expected = Data([
            0x00, 0x00, 0x0b, 0xe0,
            0x00, 0x00, 0x06, 0xae,
            0x00, 0x00, 0x00, 0x09,
            0x00, 0x20, 0x00, 0x00
        ])
        XCTAssertEqual(entry, expected)
    }

    func testBasicEntryBigEndianEncoding() {
        // 1920x1080 = 0x0780 x 0x0438
        let entry = HiDPIOverrideManager.encodeBasicEntry(width: 1920, height: 1080)
        XCTAssertEqual(entry.count, 8)
        let expected = Data([
            0x00, 0x00, 0x07, 0x80,
            0x00, 0x00, 0x04, 0x38
        ])
        XCTAssertEqual(entry, expected)
    }

    func testGenerateSmooth16ResolutionsFor2K16x9() {
        let list = HiDPIOverrideManager.generateLogicalResolutions(
            nativeWidth: 2560,
            nativeHeight: 1440,
            preset: .smooth16
        )
        XCTAssertGreaterThan(list.count, 80)
        XCTAssertTrue(list.contains(LogicalResolution(width: 1920, height: 1080)))
        XCTAssertTrue(list.contains(LogicalResolution(width: 2048, height: 1152)))
        XCTAssertTrue(list.contains(LogicalResolution(width: 2560, height: 1440)))
        // Verify sorted ascending by width
        for i in 1..<list.count {
            XCTAssertLessThanOrEqual(list[i - 1].width, list[i].width)
        }
    }

    func testBuildOverridePlistProducesValidPropertyList() throws {
        let logical = HiDPIOverrideManager.generateLogicalResolutions(
            nativeWidth: 2560,
            nativeHeight: 1440,
            preset: .curated,
            extraResolutions: [LogicalResolution(width: 2048, height: 1152)]
        )
        let data = try HiDPIOverrideManager.buildOverridePlistData(
            vendorID: 0x4d67,
            productID: 0x2792,
            displayName: "M27T6S",
            logicalResolutions: logical
        )
        let parsed = try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any]
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?["DisplayVendorID"] as? Int, 0x4d67)
        XCTAssertEqual(parsed?["DisplayProductID"] as? Int, 0x2792)
        XCTAssertEqual(parsed?["DisplayProductName"] as? String, "M27T6S")
        let entries = parsed?["scale-resolutions"] as? [Data]
        XCTAssertNotNil(entries)
        XCTAssertGreaterThan(entries?.count ?? 0, logical.count)
    }

    func testAspectRatioFilteringExcludesNonNativeRatios() {
        let modes = [
            ResolutionOption(width: 1024, height: 768, pixelWidth: 2048, pixelHeight: 1536, isHiDPI: true, refreshRates: [60]),
            ResolutionOption(width: 1920, height: 1080, pixelWidth: 3840, pixelHeight: 2160, isHiDPI: true, refreshRates: [144, 60]),
            ResolutionOption(width: 2048, height: 1152, pixelWidth: 4096, pixelHeight: 2304, isHiDPI: true, refreshRates: [144]),
            ResolutionOption(width: 2560, height: 1440, pixelWidth: 2560, pixelHeight: 1440, isHiDPI: false, refreshRates: [144])
        ]
        let display = DisplayInfo(
            id: 1,
            name: "Test Monitor",
            vendorID: 0x1234,
            productID: 0x5678,
            isBuiltIn: false,
            isMain: true,
            isMirrored: false,
            currentWidth: 2048,
            currentHeight: 1152,
            currentPixelWidth: 4096,
            currentPixelHeight: 2304,
            currentRefreshRate: 144,
            currentIsHiDPI: true,
            nativePixelWidth: 2560,
            nativePixelHeight: 1440,
            resolutions: modes,
            hidpiOverrideStatus: .none
        )

        let hidpi16x9 = display.filteredResolutions(hidpiOnly: true, matchNativeAspect: true)
        // Includes HiDPI modes PLUS the 100% native 1:1 resolution (2560x1440) when no 2x native mode exists
        XCTAssertEqual(hidpi16x9.count, 3)
        XCTAssertEqual(hidpi16x9.map(\.width), [1920, 2048, 2560])

        let all16x9 = display.filteredResolutions(hidpiOnly: false, matchNativeAspect: true)
        XCTAssertEqual(all16x9.count, 3)
        XCTAssertEqual(all16x9.map(\.width), [1920, 2048, 2560])

        XCTAssertEqual(display.scalingPercentage(for: modes[1]), 75)  // 1920 / 2560
        XCTAssertEqual(display.scalingPercentage(for: modes[2]), 80)  // 2048 / 2560
        XCTAssertEqual(display.scalingPercentage(for: modes[3]), 100) // 2560 / 2560
        XCTAssertTrue(display.isNativeResolution(modes[3]))
    }

    func testOverridePathHexFormatting() {
        let path = HiDPIOverrideManager.overrideFilePath(vendorID: 0x4d67, productID: 0x2792)
        XCTAssertEqual(
            path,
            "/Library/Displays/Contents/Resources/Overrides/DisplayVendorID-4d67/DisplayProductID-2792"
        )
    }
}
