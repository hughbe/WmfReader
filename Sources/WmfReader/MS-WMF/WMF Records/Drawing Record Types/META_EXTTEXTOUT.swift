//
//  META_EXTTEXTOUT.swift
//
//
//  Created by Hugh Bellamy on 30/11/2020.
//

import DataStream
import Foundation

/// [MS-WMF] 2.3.3.5 META_EXTTEXTOUT Record
/// The META_EXTTEXTOUT Record outputs text by using the font, background color, and text color that are defined in the playback device
/// context. Optionally, dimensions can be provided for clipping, opaquing, or both.
public struct META_EXTTEXTOUT: Hashable, Sendable {
    public let recordSize: UInt32
    public let recordFunction: UInt16
    public let y: Int16
    public let x: Int16
    public let stringLength: Int16
    public let fwOpts: ExtTextOutOptions
    public let rectangle: Rect?
    public let string: String
    public let stringBytes: [UInt8]
    public let dx: [Int16]?
    
    public init(dataStream: inout DataStream) throws {
        let startPosition = dataStream.position
        
        /// RecordSize (4 bytes): A 32-bit unsigned integer that defines the number of 16-bit WORD structures, defined in [MS-DTYP]
        /// section 2.2.61, in the record.
        self.recordSize = try dataStream.read(endianess: .littleEndian)
        guard self.recordSize >= 7 else {
            throw WmfReadError.corrupted
        }
        
        /// RecordFunction (2 bytes): A 16-bit unsigned integer that defines this WMF record type. The lower byte MUST match the lower byte
        /// of the RecordType Enumeration (section 2.1.1.1) table value META_EXTTEXTOUT.
        self.recordFunction = try dataStream.read(endianess: .littleEndian)
        guard self.recordFunction & 0xFF == RecordType.META_EXTTEXTOUT.rawValue & 0xFF else {
            throw WmfReadError.corrupted
        }
        
        /// Y (2 bytes): A 16-bit signed integer that defines the y-coordinate, in logical units, where the text string is to be located.
        self.y = try dataStream.read(endianess: .littleEndian)
        
        /// X (2 bytes): A 16-bit signed integer that defines the x-coordinate, in logical units, where the text string is to be located.
        self.x = try dataStream.read(endianess: .littleEndian)
        
        /// StringLength (2 bytes): A 16-bit signed integer that defines the length of the string.
        self.stringLength = try dataStream.read(endianess: .littleEndian)
        let minExpectedSize = 7 + (Int(self.stringLength) + 1) / 2
        guard self.stringLength >= 0 && self.recordSize >= minExpectedSize else {
            throw WmfReadError.corrupted
        }
        
        /// fwOpts (2 bytes): A 16-bit unsigned integer that defines the use of the application-defined rectangle. This member can be a
        /// combination of one or more values in the ExtTextOutOptions Flags (section 2.1.2.2).
        let fwOpts = try ExtTextOutOptions(dataStream: &dataStream)
        self.fwOpts = fwOpts
        
        let shouldHaveRectangle = fwOpts.contains(.clipped) || fwOpts.contains(.opaque)
        let expectedSize = minExpectedSize + (shouldHaveRectangle ? 4 : 0)
        guard self.recordSize >= expectedSize else {
            throw WmfReadError.corrupted
        }

        /// Rectangle (8 bytes): An optional 8-byte Rect Object (section 2.2.2.18).) When either ETO_CLIPPED, ETO_OPAQUE, or both are specified,
        /// the rectangle defines the dimensions, in logical coordinates, used for clipping, opaquing, or both. When neither ETO_CLIPPED nor ETO_OPAQUE
        /// is specified, the coordinates in Rectangle are ignored.
        if shouldHaveRectangle {
            self.rectangle = try Rect(dataStream: &dataStream)
        } else {
            self.rectangle = nil
        }
        
        /// String (variable): A variable-length string that specifies the text to be drawn. The string does not need to be null-terminated,
        /// because StringLength specifies the length of the string. If the length is odd, an extra byte is placed after it so that the following
        /// member (optional Dx) is aligned on a 16-bit boundary. The string will be decoded based on the font object currently selected
        /// into the playback device context. If a font matching the font object’s specification is not found, the decoding is undefined.
        /// If a matching font is found that matches the charset specified in the font object, the string should be decoded with the
        /// codepages in the following table.
        /// CharSet CodePage ID
        /// ANSI_CHARSET 1252
        /// OEM_CHARSET 437
        /// SHIFTJIS_CHARSET 932
        /// HANGEUL_CHARSET 949
        /// JOHAB_CHARSET 1361
        /// GB2312_CHARSET 936
        /// CHINESEBIG5_CHARSET 950
        /// HEBREW_CHARSET 1255
        /// ARABIC_CHARSET 1256
        /// GREEK_CHARSET 1253
        /// TURKISH_CHARSET 1254
        /// BALTIC_CHARSET 1257
        /// EASTEUROPE_CHARSET 1250
        /// RUSSIAN_CHARSET 1251
        /// THAI_CHARSET 874
        /// VIETNAMESE_CHARSET 1258
        /// SYMBOL_CHARSET 42
        /// Decoding the string needs the character set of the font selected at this point, which this record doesn't have. `stringBytes`
        /// keeps the bytes as they are in the file, and `string` has them decoded as ISO 8859-1.
        self.stringBytes = try dataStream.readPaddedBytes(count: Int(self.stringLength))
        self.string = String(latin1: self.stringBytes)
        
        if self.recordSize == expectedSize {
            self.dx = nil
            return
        } else if self.recordSize < expectedSize + Int(stringLength) {
            // No space for dx. Skip these bytes.
            // Skip this so that we don't crash.
            while (dataStream.position - startPosition) / 2  < self.recordSize {
                let _: UInt16 = try dataStream.read(endianess: .littleEndian)
            }

            self.dx = nil
            return
        }
        
        /// Dx (variable): An optional array of 16-bit signed integers that indicate the distance between origins of adjacent character cells.
        /// For example, Dx[i] logical units separate the origins of character cell i and character cell i + 1. If this field is present, there
        /// MUST be the same number of values as there are characters in the string.
        /// With ETO_PDY there are two values for each character: the horizontal distance, then the vertical one.
        let hasVerticalDistances = fwOpts.contains(.pdy) && self.recordSize >= expectedSize + 2 * Int(self.stringLength)
        let dxCount = Int(self.stringLength) * (hasVerticalDistances ? 2 : 1)
        var dx: [Int16] = []
        dx.reserveCapacity(dxCount)
        for _ in 0..<dxCount {
            dx.append(try dataStream.read(endianess: .littleEndian))
        }
        
        self.dx = dx
        
        // Seen some cases where there is zero padding of a few more bytes...
        // Skip this so that we don't crash.
        while (dataStream.position - startPosition) / 2  < self.recordSize {
            let _: UInt16 = try dataStream.read(endianess: .littleEndian)
        }
        
        guard (dataStream.position - startPosition) / 2 == self.recordSize else {
             throw WmfReadError.corrupted
        }
    }
}
