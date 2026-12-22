//
//  FuzzTests.swift
//
//
//  Metafiles are written by other programs, so any bytes can arrive. Reading must throw, never crash.
//
//  Each run is the same. The default is short; set FUZZ_ITERATIONS for a long run, for example
//  FUZZ_ITERATIONS=100000 swift test --filter FuzzTests.
//

import DataStream
import Foundation
import WmfReader
import XCTest

final class FuzzTests: XCTestCase {
    /// SplitMix64: the same sequence on every platform, so a failure can be reproduced.
    struct Generator: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    private static var iterations: Int {
        return ProcessInfo.processInfo.environment["FUZZ_ITERATIONS"].flatMap(Int.init) ?? 200
    }

    private static let types: [(String, @Sendable (inout DataStream) throws -> Void)] = [
        ("ABORTDOC", { _ = try ABORTDOC(dataStream: &$0) }),
        ("BEGIN_PATH", { _ = try BEGIN_PATH(dataStream: &$0) }),
        ("CHECKJPEGFORMAT", { _ = try CHECKJPEGFORMAT(dataStream: &$0) }),
        ("CHECKPNGFORMAT", { _ = try CHECKPNGFORMAT(dataStream: &$0) }),
        ("CLIP_TO_PATH", { _ = try CLIP_TO_PATH(dataStream: &$0) }),
        ("CLOSECHANNEL", { _ = try CLOSECHANNEL(dataStream: &$0) }),
        ("DOWNLOADFACE", { _ = try DOWNLOADFACE(dataStream: &$0) }),
        ("DOWNLOADHEADER", { _ = try DOWNLOADHEADER(dataStream: &$0) }),
        ("DRAWPATTERNRECT", { _ = try DRAWPATTERNRECT(dataStream: &$0) }),
        ("ENCAPSULATED_POSTSCRIPT", { _ = try ENCAPSULATED_POSTSCRIPT(dataStream: &$0) }),
        ("ENDDOC", { _ = try ENDDOC(dataStream: &$0) }),
        ("END_PATH", { _ = try END_PATH(dataStream: &$0) }),
        ("EPSPRINTING", { _ = try EPSPRINTING(dataStream: &$0) }),
        ("EXTTEXTOUT", { _ = try EXTTEXTOUT(dataStream: &$0) }),
        ("GETCOLORTABLE", { _ = try GETCOLORTABLE(dataStream: &$0) }),
        ("GETDEVICEUNITS", { _ = try GETDEVICEUNITS(dataStream: &$0) }),
        ("GETEXTENDEDTEXTMETRICS", { _ = try GETEXTENDEDTEXTMETRICS(dataStream: &$0) }),
        ("GETFACENAME", { _ = try GETFACENAME(dataStream: &$0) }),
        ("GETPAIRKERNTABLE", { _ = try GETPAIRKERNTABLE(dataStream: &$0) }),
        ("GETPHYSPAGESIZE", { _ = try GETPHYSPAGESIZE(dataStream: &$0) }),
        ("GETPRINTINGOFFSET", { _ = try GETPRINTINGOFFSET(dataStream: &$0) }),
        ("GETSCALINGFACTOR", { _ = try GETSCALINGFACTOR(dataStream: &$0) }),
        ("GET_PS_FEATURESETTING", { _ = try GET_PS_FEATURESETTING(dataStream: &$0) }),
        ("METAFILE_DRIVER", { _ = try METAFILE_DRIVER(dataStream: &$0) }),
        ("META_ESCAPE_ENHANCED_METAFILE", { _ = try META_ESCAPE_ENHANCED_METAFILE(dataStream: &$0) }),
        ("NEWFRAME", { _ = try NEWFRAME(dataStream: &$0) }),
        ("NEXTBAND", { _ = try NEXTBAND(dataStream: &$0) }),
        ("OPENCHANNEL", { _ = try OPENCHANNEL(dataStream: &$0) }),
        ("PASSTHROUGH", { _ = try PASSTHROUGH(dataStream: &$0) }),
        ("POSTSCRIPT_DATA", { _ = try POSTSCRIPT_DATA(dataStream: &$0) }),
        ("POSTSCRIPT_IDENTIFY", { _ = try POSTSCRIPT_IDENTIFY(dataStream: &$0) }),
        ("POSTSCRIPT_IGNORE", { _ = try POSTSCRIPT_IGNORE(dataStream: &$0) }),
        ("POSTSCRIPT_INJECTION", { _ = try POSTSCRIPT_INJECTION(dataStream: &$0) }),
        ("POSTSCRIPT_PASSTHROUGH", { _ = try POSTSCRIPT_PASSTHROUGH(dataStream: &$0) }),
        ("QUERYESCSUPPORT", { _ = try QUERYESCSUPPORT(dataStream: &$0) }),
        ("SETCOLORTABLE", { _ = try SETCOLORTABLE(dataStream: &$0) }),
        ("SETCOPYCOUNT", { _ = try SETCOPYCOUNT(dataStream: &$0) }),
        ("SETLINECAP", { _ = try SETLINECAP(dataStream: &$0) }),
        ("SETLINEJOIN", { _ = try SETLINEJOIN(dataStream: &$0) }),
        ("SETMITERLIMIT", { _ = try SETMITERLIMIT(dataStream: &$0) }),
        ("SPCLPASSTHROUGH2", { _ = try SPCLPASSTHROUGH2(dataStream: &$0) }),
        ("STARTDOC", { _ = try STARTDOC(dataStream: &$0) }),
        ("LogColorSpace", { _ = try LogColorSpace(dataStream: &$0) }),
        ("LogColorSpaceW", { _ = try LogColorSpaceW(dataStream: &$0) }),
        ("BitmapV4Header", { _ = try BitmapV4Header(dataStream: &$0) }),
        ("BitmapV5Header", { _ = try BitmapV5Header(dataStream: &$0) }),
        ("Brush", { _ = try Brush(dataStream: &$0) }),
        ("DeviceIndependentBitmap", { _ = try DeviceIndependentBitmap(dataStream: &$0) }),
        ("Bitmap16", { _ = try Bitmap16(dataStream: &$0) }),
        ("Region", { _ = try Region(dataStream: &$0) }),
    ]

    private static let interestingBytes: [UInt8] = [0x00, 0x01, 0x05, 0x08, 0x7F, 0x80, 0xFE, 0xFF]

    private static func damage(_ bytes: inout [UInt8], in range: Range<Int>, using g: inout Generator) {
        for _ in 0..<Int.random(in: 1...4, using: &g) {
            bytes[Int.random(in: range, using: &g)] = interestingBytes.randomElement(using: &g)!
        }
    }

    /// Every kind of record in the sample files, at most 4 KB each, with the first bytes damaged.
    func testDamagedRecords() throws {
        var samples: [UInt16: [UInt8]] = [:]
        let urls = ["wmf", "WMF"].flatMap { Bundle.module.urls(forResourcesWithExtension: $0, subdirectory: nil) ?? [] }
        for url in urls.sorted(by: { $0.path < $1.path }) {
            guard let file = try? WmfFile(data: Data(contentsOf: url)) else { continue }
            var stream = file.data
            while stream.remainingCount >= 6 {
                let start = stream.position
                let size: UInt32 = try stream.peek(endianess: .littleEndian)
                let bytes = try stream.peekBytes(count: 6)
                guard (try? WmfRecord(dataStream: &stream)) != nil else { break }
                let function = UInt16(bytes[4]) | UInt16(bytes[5]) << 8
                if samples[function] == nil && size <= 2048 {
                    var copy = file.data
                    copy.position = start
                    samples[function] = try copy.readBytes(count: Int(size) * 2)
                }
            }
        }
        XCTAssertGreaterThan(samples.count, 30)

        var g = Generator(state: 0x3D70)
        for (_, sample) in samples.sorted(by: { $0.key < $1.key }) {
            for _ in 0..<Self.iterations {
                var bytes = sample
                Self.damage(&bytes, in: 0..<min(bytes.count, 80), using: &g)
                var stream = DataStream(Data(bytes))
                _ = try? WmfRecord(dataStream: &stream)
            }
        }
    }

    /// Types that records don't read by themselves, from mostly random bytes that start with plausible fields.
    func testDamagedTypes() {
        for (index, (_, parse)) in Self.types.enumerated() {
            var g = Generator(state: 0x3D70 &+ UInt64(index))
            for _ in 0..<Self.iterations {
                var bytes = (0..<Int.random(in: 0...160, using: &g)).map { _ in UInt8.random(in: 0...3, using: &g) }
                if bytes.count >= 40 {
                    let header: [UInt8] = [40, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, [0, 1, 4, 8, 16, 24, 32].randomElement(using: &g)!, 0, 0, 0, 0, 0]
                    bytes.replaceSubrange(0..<header.count, with: header)
                    Self.damage(&bytes, in: 0..<40, using: &g)
                }
                var stream = DataStream(Data(bytes))
                _ = try? parse(&stream)
            }
        }
    }
}
