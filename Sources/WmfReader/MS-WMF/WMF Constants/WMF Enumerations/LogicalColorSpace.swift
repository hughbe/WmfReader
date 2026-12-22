//
//  LogicalColorSpace.swift
//
//
//  Created by Hugh Bellamy on 30/11/2020.
//

/// [MS-WMF] 2.1.1.14 LogicalColorSpace Enumeration
/// The LogicalColorSpace Enumeration specifies the type of color space.<12>
/// typedef enum
/// {
///  LCS_CALIBRATED_RGB = 0x00000000,
///  LCS_sRGB = 0x73524742,
///  LCS_WINDOWS_COLOR_SPACE = 0x57696E20
/// } LogicalColorSpace;
public enum LogicalColorSpace: UInt32, DataStreamCreatable, Sendable {
    /// LCS_CALIBRATED_RGB: Color values are calibrated red green blue (RGB) values.
    case calibratedRGB = 0x00000000
    
    /// LCS_sRGB: The value is an encoding of the ASCII characters "sRGB", and it indicates that the color values are sRGB values.
    case srgb = 0x73524742
    
    /// LCS_WINDOWS_COLOR_SPACE: The value is an encoding of the ASCII characters "Win ", including the trailing space, and
    /// it indicates that the color values are Windows default color space values.
    case windowsColorSpace = 0x57696E20
    
    /// LogicalColorSpaceV5 (section 2.1.1.15) values, which a BitmapV4Header can have when it is part of a BitmapV5Header.
    /// PROFILE_LINKED: The value consists of the string "LINK" from the Windows character set (code page 1252).
    case profileLinked = 0x4C494E4B
    
    /// PROFILE_EMBEDDED: The value consists of the string "MBED" from the Windows character set (code page 1252).
    case profileEmbedded = 0x4D424544
}
