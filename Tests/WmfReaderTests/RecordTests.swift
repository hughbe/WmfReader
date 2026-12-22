import DataStream
import Foundation
import WmfReader
import XCTest

/// Records built by hand from MS-WMF, mostly for cases that the sample files don't contain.
final class RecordTests: XCTestCase {
    private func words(_ values: Int...) -> [UInt8] {
        return values.flatMap { [UInt8($0 & 0xFF), UInt8(($0 >> 8) & 0xFF)] }
    }

    private func dwords(_ values: Int...) -> [UInt8] {
        return values.flatMap { value in (0..<4).map { UInt8((value >> ($0 * 8)) & 0xFF) } }
    }

    private func record(_ function: Int, _ body: [UInt8]) -> [UInt8] {
        return join(dwords(3 + body.count / 2), words(function), body)
    }

    private func parse(_ bytes: [UInt8]) throws -> WmfRecord {
        var stream = DataStream(Data(bytes))
        let record = try WmfRecord(dataStream: &stream)
        XCTAssertEqual(stream.remainingCount, 0)
        return record
    }

    private func stream(_ bytes: [UInt8]) -> DataStream {
        return DataStream(Data(bytes))
    }

    // MARK: Damaged records, which used to crash

    func testDamagedCountsThrow() {
        XCTAssertThrowsError(try parse(record(0x0324, words(0x8000, 0, 0))), "META_POLYGON")
        XCTAssertThrowsError(try parse(record(0x0325, words(0x8000, 0, 0))), "META_POLYLINE")
        XCTAssertThrowsError(try parse(record(0x0538, words(0xFFFF, 0, 0))), "META_POLYPOLYGON")
        XCTAssertThrowsError(try parse(record(0x06FF, words(0, 6, 0, 0, 0, 0xFFFF, 0, 0, 0, 0, 0))), "META_CREATEREGION")
        XCTAssertThrowsError(try parse(record(0x0521, words(0xFFFF, 0, 0))), "META_TEXTOUT")
        XCTAssertThrowsError(try parse(record(0x0A32, words(0, 0, 0xFFFF, 0))), "META_EXTTEXTOUT")
    }

    func testRecordShorterThanItsHeaderThrows() {
        for size in 0..<3 {
            var s = stream(dwords(size) + words(0x001E))
            XCTAssertThrowsError(try WmfRecord(dataStream: &s))
        }
    }

    func testDamagedBitmapHeadersThrow() {
        func header(width: Int = 1, height: Int = 1, bitCount: Int = 24, compression: Int = 0, imageSize: Int = 0) -> [UInt8] {
            return join(dwords(40, width, height), words(1, bitCount), dwords(compression, imageSize, 0, 0, 0, 0))
        }

        for bytes in [
            header(compression: 0x10000),
            header(width: 0x7FFF_FFFF, height: 0x7FFF_FFFF, bitCount: 32),
            header(height: 0x8000_0000, bitCount: 32),
            header(bitCount: 0, compression: 4, imageSize: 0xFFFF_FFFF),
            dwords(0xFFFF_FFFF) + header().dropFirst(4),
        ] {
            var s = stream(bytes)
            XCTAssertThrowsError(try DeviceIndependentBitmap(dataStream: &s))
        }
    }

    // MARK: Bitmaps

    func testColorUsedAboveTheMaximumIsTheMaximum() throws {
        var s = stream(join(dwords(40, 1, 1), words(1, 1), dwords(0, 0, 0, 0, 0xFFFF_FFFF, 0), dwords(1, 2), [9, 0, 0, 0]))
        let bitmap = try DeviceIndependentBitmap(dataStream: &s)
        guard case .rgbQuad(let colors)? = bitmap.colors else { return XCTFail() }
        XCTAssertEqual(colors.map(\.blue), [1, 2])
        XCTAssertEqual(bitmap.bitmapBuffer, [9, 0, 0, 0])
    }

    func testOptimizationColorTableIsNotReadAsPixels() throws {
        var s = stream(join(dwords(40, 1, 1), words(1, 24), dwords(0, 0, 0, 0, 2, 0), dwords(0x11, 0x22), [1, 2, 3, 0]))
        XCTAssertEqual(try DeviceIndependentBitmap(dataStream: &s).bitmapBuffer, [1, 2, 3, 0])
    }

    func testPaletteIndices() throws {
        var s = stream(join(dwords(40, 1, 1), words(1, 1), dwords(0, 0, 0, 0, 0, 0), words(7, 8), [9, 0, 0, 0]))
        let bitmap = try DeviceIndependentBitmap(dataStream: &s, colorUsage: .palColors)
        XCTAssertEqual(bitmap.colors, .paletteIndices([7, 8]))
        XCTAssertEqual(bitmap.bitmapBuffer, [9, 0, 0, 0])
    }

    func testCoreHeaderHasThreeByteColors() throws {
        var s = stream(join(dwords(12), words(1, 1, 1, 1), [1, 2, 3, 4, 5, 6], [9, 0, 0, 0]))
        let bitmap = try DeviceIndependentBitmap(dataStream: &s)
        XCTAssertEqual(bitmap.colors, .rgbQuad([RGBQuad(blue: 1, green: 2, red: 3), RGBQuad(blue: 4, green: 5, red: 6)]))
        XCTAssertEqual(bitmap.bitmapBuffer, [9, 0, 0, 0])
    }

    func testVersion5HeaderMasks() throws {
        let info = join(dwords(124, 1, 1), words(1, 32), dwords(3, 0, 0, 0, 0, 0))
        var s = stream(join(info, dwords(0xFF, 0xFF00, 0xFF0000), [UInt8](repeating: 0, count: 72), [1, 2, 3, 4]))
        let bitmap = try DeviceIndependentBitmap(dataStream: &s)
        XCTAssertEqual(bitmap.colors, .colorTable([0xFF, 0xFF00, 0xFF0000]))
        XCTAssertEqual(bitmap.bitmapBuffer, [1, 2, 3, 4])
    }

    func testBitmap16PixelsFollowTheHeader() throws {
        // One 32-bit pixel, then 2 bytes that pad the record, as in libreoffice_test_libuemf_ref.wmf.
        let bitmap = join(words(0, 1, 1, 4), [1, 32], [1, 2, 3, 4], [0, 0])
        guard case .bitBlt(let blt) = try parse(record(0x0922, join(dwords(0x00CC0020), words(0, 0, 1, 1, 0, 0), bitmap))) else { return XCTFail() }
        XCTAssertEqual(blt.target?.bits, [1, 2, 3, 4])
    }

    // MARK: Fields that were misread

    func testPitchAndFamily() throws {
        // VARIABLE_PITCH | FF_SWISS, the usual value for Arial.
        var s = stream([0x22, 0x31, 0x63])
        let arial = try PitchAndFamily(dataStream: &s)
        XCTAssertEqual(arial.pitch, .variable)
        XCTAssertEqual(arial.family, .swiss)
        let courier = try PitchAndFamily(dataStream: &s)
        XCTAssertEqual(courier.pitch, .fixed)
        XCTAssertEqual(courier.family, .modern)
        let undefined = try PitchAndFamily(dataStream: &s)
        XCTAssertEqual(undefined.pitch, .default)
        XCTAssertEqual(undefined.family, .dontCare)
    }

    func testRegionScanCountIsCoordinatesNotPairs() throws {
        let scans = words(4, 0, 1, 5, 9, 12, 20, 4) + words(2, 1, 2, 3, 4, 2)
        guard case .createRegion(let region) = try parse(record(0x06FF, words(0, 6, 0, 0, 0, 2, 4, 0, 0, 20, 2) + scans)) else { return XCTFail() }
        XCTAssertEqual(region.region.aScans.map { $0.scanLines.map { [$0.left, $0.right] } }, [[[5, 9], [12, 20]], [[3, 4]]])
    }

    func testPaletteStartIsAnOffset() throws {
        let palette = words(5, 1) + [1, 2, 3, 0]
        guard case .setPalEntries(let set) = try parse(record(0x0037, palette)) else { return XCTFail() }
        XCTAssertEqual(set.palette.start, 5)
        XCTAssertNoThrow(try parse(record(0x0436, palette)))
        XCTAssertThrowsError(try parse(record(0x00F7, palette)), "META_CREATEPALETTE needs 0x0300")
    }

    func testRecordFunctionMatchesOnLowByte() throws {
        guard case .setBkMode = try parse(record(0x0202, words(1, 0))) else { return XCTFail() }
    }

    func testTextKeepsItsBytes() throws {
        guard case .textOut(let text) = try parse(record(0x0521, join(words(3), [0x82, 0xA0, 0xE9, 0], words(1, 2)))) else { return XCTFail() }
        XCTAssertEqual(text.stringBytes, [0x82, 0xA0, 0xE9])
        XCTAssertEqual(text.string, "\u{82}\u{A0}\u{E9}")
        XCTAssertEqual(text.yStart, 1)
    }

    func testVerticalDistances() throws {
        guard case .extTextOut(let text) = try parse(record(0x0A32, join(words(0, 0, 2, 0x2000), [0x61, 0x62], words(1, 2, 3, 4)))) else { return XCTFail() }
        XCTAssertEqual(text.dx, [1, 2, 3, 4])
    }

    func testPatternBrushStyle() throws {
        guard case .dibCreatePatternBrush(let brush) = try parse(record(0x0142, words(0x1234, 0))) else { return XCTFail() }
        XCTAssertEqual(brush.style, .dibPatternPt)
        XCTAssertEqual(ClipPrecision.strokePrecis.rawValue, 2)
    }

    // MARK: Escapes

    func testOddEscapeLength() throws {
        guard case .escape(let escape) = try parse(record(0x0626, words(0x13, 3) + [1, 2, 3, 0])),
              case .escape(let data) = escape.data else { return XCTFail() }
        XCTAssertEqual(data.escapeFunction, .PASSTHROUGH)
        XCTAssertEqual(data.escapeData, [1, 2, 3])
    }

    func testQueryEscSupport() throws {
        var s = stream(record(0x0626, words(8, 2, 0x13)))
        XCTAssertEqual(try QUERYESCSUPPORT(dataStream: &s).query, .PASSTHROUGH)
    }

    func testSpclPassthrough2() throws {
        var s = stream(record(0x0626, join(words(0x11D8, 10), dwords(0), words(4), [1, 2, 3, 4])))
        XCTAssertEqual(try SPCLPASSTHROUGH2(dataStream: &s).rawData, [1, 2, 3, 4])
    }

    func testEncapsulatedPostScript() throws {
        var s = stream(record(0x0626, join(words(0x1014, 36), dwords(36, 2, 0, 0, 0, 0, 0, 0), [1, 2, 3, 4])))
        XCTAssertEqual(try ENCAPSULATED_POSTSCRIPT(dataStream: &s).data, [1, 2, 3, 4])
    }

    func testEnhancedMetafileSpreadOverRecords() throws {
        // The first of two records: 4 of the 12 bytes of the EMF file are here.
        let body = join(words(15, 38), dwords(0x43464D57, 1, 0x10000), words(0), dwords(0, 2, 4, 8, 12), [1, 2, 3, 4])
        var s = stream(record(0x0626, body))
        XCTAssertEqual(try META_ESCAPE_ENHANCED_METAFILE(dataStream: &s).enhancedMetafileData, [1, 2, 3, 4])
    }
}

/// Joins byte arrays. A long chain of `+` takes Swift 5.9 too long to type-check.
private func join(_ parts: [UInt8]...) -> [UInt8] {
    return Array(parts.joined())
}
