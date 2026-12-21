@testable import WmfReader
import XCTest
import DataStream

final class WmfFileTests: XCTestCase {
    func testExample() throws {
        do {
            let data = try getData(name: "online_sample", fileExtension: "wmf")
            let file = try WmfFile(data: data)
            try file.enumerateRecords { record in
                return .continue
            }
        }

        do {
            let data = try getData(name: "online_example", fileExtension: "wmf")
            let file = try WmfFile(data: data)
            try file.enumerateRecords { record in
                return .continue
            }
        }
    }
    func testColorSpaceFilenamesStopAtNull() throws {
        var header: [UInt8] = [0x43, 0x4F, 0x53, 0x50, 0x00, 0x04, 0x00, 0x00]
        header += [0x48, 0x01, 0x00, 0x00]
        header += [0, 0, 0, 0, 1, 0, 0, 0]
        header += Array(repeating: 0, count: 48)
        var asciiName: [UInt8] = [0x41, 0x00, 0xFF]
        asciiName += Array(repeating: 0, count: 257)
        var asciiStream = DataStream(header + asciiName)
        XCTAssertEqual("A", try LogColorSpace(dataStream: &asciiStream).filename)

        header.replaceSubrange(8..<12, with: [0x4C, 0x02, 0x00, 0x00])
        var unicodeName: [UInt8] = [0x41, 0x00, 0x3D, 0xD8, 0x00, 0xDE, 0xFD, 0xFF, 0x00, 0x00, 0x00, 0xD8]
        unicodeName += Array(repeating: 0, count: 508)
        var unicodeStream = DataStream(header + unicodeName)
        XCTAssertEqual("A\u{1F600}\u{FFFD}", try LogColorSpaceW(dataStream: &unicodeStream).filename)
    }

    func testInvalidColorSpaceFilenameThrows() throws {
        var header: [UInt8] = [0x43, 0x4F, 0x53, 0x50, 0x00, 0x04, 0x00, 0x00]
        header += [0x48, 0x01, 0x00, 0x00]
        header += [0, 0, 0, 0, 1, 0, 0, 0]
        header += Array(repeating: 0, count: 48)
        var asciiName: [UInt8] = [0xFF, 0x00]
        asciiName += Array(repeating: 0, count: 258)
        var asciiStream = DataStream(header + asciiName)
        XCTAssertThrowsError(try LogColorSpace(dataStream: &asciiStream))

        header.replaceSubrange(8..<12, with: [0x4C, 0x02, 0x00, 0x00])
        var name: [UInt8] = [0x00, 0xD8, 0x00, 0x00]
        name += Array(repeating: 0, count: 516)
        var stream = DataStream(header + name)
        XCTAssertThrowsError(try LogColorSpaceW(dataStream: &stream))

        name[1] = 0xDC
        stream = DataStream(header + name)
        XCTAssertThrowsError(try LogColorSpaceW(dataStream: &stream))
    }

    func testInvalidStartDocNameThrows() throws {
        var stream = DataStream([
            0x06, 0x00, 0x00, 0x00, 0x26, 0x06, 0x0A, 0x00,
            0x02, 0x00, 0xFF, 0xFF,
        ])
        XCTAssertThrowsError(try STARTDOC(dataStream: &stream))
    }
}
