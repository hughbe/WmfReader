//
//  DeviceIndependentBitmap.swift
//  
//
//  Created by Hugh Bellamy on 25/11/2020.
//

import DataStream

/// [MS-WMF] 2.2.2.9 DeviceIndependentBitmap Object
/// The DeviceIndependentBitmap (DIB) Object defines an image in device-independent bitmap (DIB) format.
public struct DeviceIndependentBitmap: Hashable, Sendable {
    public let dibHeaderInfo: Header
    public let colors: Colors?
    public let bitmapBuffer: [UInt8]
    
    /// `colorUsage` is the ColorUsage field of the record that contains the bitmap. It says whether the color table holds colors or
    /// 16-bit indices into the current logical palette.
    public init(dataStream: inout DataStream, colorUsage: ColorUsage = .rgbColors) throws {
        let startPosition = dataStream.position
        
        /// DIBHeaderInfo (variable): Either a BitmapCoreHeader Object (section 2.2.2.2) or a BitmapInfoHeader Object (section 2.2.2.3)
        /// that specifies information about the image.
        /// The first 32 bits of this field is the HeaderSize value. If it is 0x0000000C, then this is a BitmapCoreHeader; otherwise, this is
        /// a BitmapInfoHeader.
        let size: UInt32 = try dataStream.peek(endianess: .littleEndian)
        switch size {
        case 0x0000000C:
            self.dibHeaderInfo = .coreHeader(try BitmapCoreHeader(dataStream: &dataStream))
        default:
            self.dibHeaderInfo = .bitmapInfoHeader(try BitmapInfoHeader(dataStream: &dataStream))
        }
        
        /// Windows also writes longer headers, such as BitmapV4Header (section 2.2.2.4) and BitmapV5Header (section 2.2.2.5), which
        /// start with the fields of a BitmapInfoHeader. The red, green and blue masks come right after those fields.
        let extraHeaderSize = Int64(self.dibHeaderInfo.headerSize) - Int64(dataStream.position - startPosition)
        guard extraHeaderSize >= 0 && extraHeaderSize <= Int64(dataStream.remainingCount) else {
            throw WmfReadError.corrupted
        }
        
        let headerEnd = dataStream.position + Int(extraHeaderSize)
        let masksAreInHeader = extraHeaderSize >= 12
        
        /// Colors (variable): An optional array of either RGBQuad Objects (section 2.2.2.20) or 16-bit unsigned integers that define a color table.
        /// The size and contents of this field SHOULD be determined from the metafile record or object that contains this
        /// DeviceIndependentBitmap Object and from information in the DIBHeaderInfo field. See ColorUsage Enumeration
        /// (section 2.1.1.6) and BitCount Enumeration (section 2.1.1.3) for additional details.
        let colorUsed: UInt32
        let hasMasks: Bool
        let isCoreHeader: Bool
        switch self.dibHeaderInfo {
        case .coreHeader:
            colorUsed = 0
            hasMasks = false
            isCoreHeader = true
        case .bitmapInfoHeader(let bitmapInfoHeader):
            colorUsed = bitmapInfoHeader.colorUsed
            hasMasks = bitmapInfoHeader.compression == .bitfields
            isCoreHeader = false
        }
        
        switch self.dibHeaderInfo.bitCount {
        case .one, .two, .three:
            dataStream.position = headerEnd
            
            /// If ColorUsed is nonzero and greater than the maximum possible size of the color table based on the BitCount value, the
            /// maximum color table size SHOULD be assumed.
            let maximumCount = 1 << self.dibHeaderInfo.bitCount.size
            let count = colorUsed == 0 ? maximumCount : Int(min(colorUsed, UInt32(maximumCount)))
            switch colorUsage {
            case .rgbColors:
                var colors: [RGBQuad] = []
                colors.reserveCapacity(count)
                for _ in 0..<count {
                    if isCoreHeader {
                        /// The BITMAPCOREINFO structure in Windows has 3-byte RGBTRIPLE colors, without the reserved byte.
                        colors.append(RGBQuad(blue: try dataStream.read(), green: try dataStream.read(), red: try dataStream.read()))
                    } else {
                        colors.append(try RGBQuad(dataStream: &dataStream))
                    }
                }
                
                self.colors = .rgbQuad(colors)
            case .palColors:
                var indices: [UInt16] = []
                indices.reserveCapacity(count)
                for _ in 0..<count {
                    indices.append(try dataStream.read(endianess: .littleEndian))
                }
                
                self.colors = .paletteIndices(indices)
            case .palIndices:
                self.colors = nil
            }
        case .four, .five, .six:
            if hasMasks {
                if !masksAreInHeader {
                    dataStream.position = headerEnd
                }
                
                var masks: [UInt32] = []
                masks.reserveCapacity(3)
                for _ in 0..<3 {
                    masks.append(try dataStream.read(endianess: .littleEndian))
                }
                
                self.colors = .colorTable(masks)
            } else {
                self.colors = nil
            }
            
            if dataStream.position < headerEnd {
                dataStream.position = headerEnd
            }
            
            /// If ColorUsed is nonzero and BitCount is 16 or greater, a color table for optimizing the system palette comes before the
            /// image. It isn't needed to draw the image, so it is skipped.
            let entrySize: Int64
            switch colorUsage {
            case .rgbColors: entrySize = 4
            case .palColors: entrySize = 2
            case .palIndices: entrySize = 0
            }
            
            let colorTableSize = Int64(colorUsed) * entrySize
            guard colorTableSize <= Int64(dataStream.remainingCount) else {
                throw WmfReadError.corrupted
            }
            
            dataStream.position += Int(colorTableSize)
        case .zero:
            dataStream.position = headerEnd
            self.colors = nil
        }

        /// BitmapBuffer (variable): A buffer containing the image, which is not required to be contiguous with the DIB header, unless this
        /// is a packed bitmap.
        /// UndefinedSpace (variable): An optional field that MUST be ignored. If this DIB is a packed bitmap, this field MUST NOT be present.
        /// aData (variable): An array of bytes that define the image.
        /// The size and format of this data is determined by information in the DIBHeaderInfo field. If it is a BitmapCoreHeader, the size in bytes
        /// MUST be calculated as follows: (((Width * Planes * BitCount + 31) & ~31) / 8) * abs(Height)
        /// This formula SHOULD also be used to calculate the size of aData when DIBHeaderInfo is a BitmapInfoHeader Object, using values
        /// from that object, but only if its Compression value is BI_RGB, BI_BITFIELDS, or BI_CMYK.
        /// Otherwise, the size of aData MUST be the BitmapInfoHeader Object value ImageSize
        let dataSize: Int?
        switch self.dibHeaderInfo {
        case .coreHeader(let coreHeader):
            dataSize = Self.imageSize(width: Int64(coreHeader.width), height: Int64(coreHeader.height), bitCount: coreHeader.bitCount)
        case .bitmapInfoHeader(let bitmapInfoHeader):
            switch bitmapInfoHeader.compression {
            case .rgb, .bitfields, .cmyk:
                dataSize = Self.imageSize(width: Int64(bitmapInfoHeader.width), height: Int64(bitmapInfoHeader.height), bitCount: bitmapInfoHeader.bitCount)
            default:
                dataSize = Int(exactly: bitmapInfoHeader.imageSize)
            }
        }
        
        guard let dataSize = dataSize else {
            throw WmfReadError.corrupted
        }
        
        self.bitmapBuffer = try dataStream.readCheckedBytes(count: dataSize)
    }
    
    /// The size, in bytes, of an uncompressed image with one plane, or `nil` if it is too large for an `Int`.
    private static func imageSize(width: Int64, height: Int64, bitCount: BitCount) -> Int? {
        let rowSize = ((width * Int64(bitCount.size) + 31) & ~31) / 8
        let (size, overflow) = rowSize.multipliedReportingOverflow(by: abs(height))
        return overflow ? nil : Int(exactly: size)
    }
    
    /// DIBHeaderInfo (variable): Either a BitmapCoreHeader Object (section 2.2.2.2) or a BitmapInfoHeader Object (section 2.2.2.3)
    /// that specifies information about the image.
    /// The first 32 bits of this field is the HeaderSize value. If it is 0x0000000C, then this is a BitmapCoreHeader; otherwise, this is
    /// a BitmapInfoHeader.
    public enum Header: Hashable, Sendable {
        case coreHeader(_: BitmapCoreHeader)
        case bitmapInfoHeader(_: BitmapInfoHeader)
        
        public var bitCount: BitCount {
            switch self {
            case .coreHeader(let coreHeader):
                return coreHeader.bitCount
            case .bitmapInfoHeader(let bitmapInfoHeader):
                return bitmapInfoHeader.bitCount
            }
        }
        
        public var headerSize: UInt32 {
            switch self {
            case .coreHeader(let coreHeader):
                return coreHeader.headerSize
            case .bitmapInfoHeader(let bitmapInfoHeader):
                return bitmapInfoHeader.headerSize
            }
        }
    }
    
    /// Colors (variable): An optional array of either RGBQuad Objects (section 2.2.2.20) or 16-bit unsigned integers that define a color table.
    /// The size and contents of this field SHOULD be determined from the metafile record or object that contains this
    /// DeviceIndependentBitmap Object and from information in the DIBHeaderInfo field. See ColorUsage Enumeration
    /// (section 2.1.1.6) and BitCount Enumeration (section 2.1.1.3) for additional details.
    public enum Colors: Hashable, Sendable {
        case rgbQuad(_: [RGBQuad])
        
        /// The red, green and blue masks of a BI_BITFIELDS bitmap.
        case colorTable(_: [UInt32])
        
        /// Indices into the current logical palette, for a bitmap with a ColorUsage of DIB_PAL_COLORS.
        case paletteIndices(_: [UInt16])
    }
}
