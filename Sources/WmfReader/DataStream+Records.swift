//
//  DataStream+Records.swift
//
//

import DataStream

internal extension DataStream {
    /// Reads `count` bytes. Throws before allocating anything if the stream doesn't hold that many, because a damaged file can
    /// give any length.
    mutating func readCheckedBytes(count: Int) throws -> [UInt8] {
        guard count >= 0 && count <= remainingCount else {
            throw WmfReadError.corrupted
        }

        return try readBytes(count: count)
    }

    /// Reads `count` bytes and, if `count` is odd, the byte that pads them to a whole number of 16-bit words.
    mutating func readPaddedBytes(count: Int) throws -> [UInt8] {
        let result = try readCheckedBytes(count: count)
        if count % 2 != 0 {
            let _: UInt8 = try read()
        }

        return result
    }

    /// Reads from the current position to the end of the record that starts at `startPosition` and is `recordSize` words long.
    mutating func readRestOfRecord(startPosition: Int, recordSize: UInt32) throws -> [UInt8] {
        let end = Int64(startPosition) + Int64(recordSize) * 2
        guard end >= Int64(position) && end <= Int64(count) else {
            throw WmfReadError.corrupted
        }

        return try readBytes(count: Int(end) - position)
    }

    /// Reads `count` points.
    mutating func readPoints(count: Int) throws -> [PointS] {
        guard count >= 0 && count <= remainingCount / 4 else {
            throw WmfReadError.corrupted
        }

        var points: [PointS] = []
        points.reserveCapacity(count)
        for _ in 0..<count {
            points.append(try PointS(dataStream: &self))
        }

        return points
    }
}

internal extension String {
    /// Decodes each byte as the Unicode character with the same number (ISO 8859-1), which gives the same text on every platform.
    init(latin1 bytes: [UInt8]) {
        self = String(decoding: bytes.map(UInt16.init), as: UTF16.self)
    }
}

internal extension UInt16 {
    /// The number of 16-bit words that hold this many bytes.
    var wordCount: UInt32 { (UInt32(self) + 1) / 2 }
}
