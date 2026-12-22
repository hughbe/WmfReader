//
//  PolyPolygon.swift
//  
//
//  Created by Hugh Bellamy on 30/11/2020.
//

import DataStream

/// [MS-WMF] 2.2.2.17 PolyPolygon Object
/// The PolyPolygon Object defines a series of closed polygons.
public struct PolyPolygon: Hashable, Sendable {
    public let numberOfPolygons: UInt16
    public let aPointsPerPolygon: [UInt16]
    public let aPoints: [PointS]
    
    public init(dataStream: inout DataStream, recordSize: UInt32) throws {
        /// NumberOfPolygons (2 bytes): A 16-bit unsigned integer that defines the number of polygons in the object.
        self.numberOfPolygons = try dataStream.read(endianess: .littleEndian)
        guard recordSize >= 4 + UInt32(self.numberOfPolygons) else {
            throw WmfReadError.corrupted
        }
        
        /// aPointsPerPolygon (variable): A NumberOfPolygons array of 16-bit unsigned integers that define the number of points for each
        /// polygon in the object.
        var numberOfPolygonPoints: Int64 = 0
        var aPointsPerPolygon: [UInt16] = []
        aPointsPerPolygon.reserveCapacity(min(Int(self.numberOfPolygons), dataStream.remainingCount / 2))
        for _ in 0..<self.numberOfPolygons {
            let value: UInt16 = try dataStream.read(endianess: .littleEndian)
            aPointsPerPolygon.append(value)
            numberOfPolygonPoints += Int64(value)
        }
        
        self.aPointsPerPolygon = aPointsPerPolygon
        
        guard Int64(recordSize) == 4 + Int64(self.numberOfPolygons) + 2 * Int64(numberOfPolygonPoints) else {
            throw WmfReadError.corrupted
        }
        
        /// aPoints (variable): An array of PointS values that define the coordinates of
        /// the polygons. The length of the array is equal to the sum of all 16-bit integers in the
        /// aPointsPerPolygon array.
        self.aPoints = try dataStream.readPoints(count: Int(numberOfPolygonPoints))
    }
}
