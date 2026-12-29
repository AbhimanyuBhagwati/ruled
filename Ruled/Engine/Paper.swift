import Foundation
import simd

/// The kinds of paper a notebook can have.
enum PaperKind: String, CaseIterable, Codable {
    case cream, legal, green, night
}

enum Ruling: String, CaseIterable, Codable {
    case wide, college, plain

    /// Real distances on the iPad's glass, where 132 points are an inch: 11/32 inch for wide ruled paper and 9/32 inch
    /// for college ruled, rounded to a whole dot of the screen.
    var gap: Float {
        switch self {
        case .wide: 45.5
        case .college: 37
        case .plain: 0
        }
    }
}

/// Colours and measures of one sheet, laid out as the shader reads them (`Look` in InkShaders.swift).
struct Look {
    var paper: SIMD4<Float>
    var rule: SIMD4<Float>
    var margin: SIMD4<Float>
    var pigment: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
    var body: SIMD4<Float>
    var soft: SIMD4<Float>
    var desk: SIMD4<Float>
    var foot: SIMD4<Float>
    var page: SIMD2<Float>
    var ruleTop: Float
    var ruleGap: Float
    var ruleBottom: Float
    var ruleHalf: Float
    var marginAt: Float
    var marginHalf: Float
    var bite: Float
    var night: Float
    var mottle: Float
    var corner: Float = 12
    var gutter: Float = 1
    private var pad: (Float, Float, Float) = (0, 0, 0)

    init(_ kind: PaperKind, _ ruling: Ruling, page: SIMD2<Float>) {
        self.page = page
        switch kind {
        case .cream:
            paper = colour(0xF6EDD8)
            rule = colour(0x8FB0C4, 0.78)
            margin = colour(0xD9807C, 0.80)
        case .legal:
            paper = colour(0xF8E9A6)
            rule = colour(0x8AA9B0, 0.80)
            margin = colour(0xD07F70, 0.80)
        case .green:
            paper = colour(0xDDE8D0)
            rule = colour(0x8DAE97, 0.85)
            margin = colour(0xC98A7A, 0.80)
        case .night:
            paper = colour(0x26241F)
            rule = colour(0x4C5A63, 0.75)
            margin = colour(0x87504C, 0.75)
        }
        desk = colour(kind == .night ? 0x14130F : 0x7B7464)
        foot = colour(kind == .night ? 0x8A8F8E : 0x6E8A9B, 0.92)
        if kind == .night {
            pigment = (colour(0xDCD8CF), colour(0x8FB6E8), colour(0xEE8F80), colour(0xE8C54A))
            body = [0.90, 0.90, 0.90, 0.42]
        } else {
            pigment = (colour(0x262528), colour(0x1B458F), colour(0xB7241F), colour(0xFFCB1C))
            body = [0.95, 0.92, 0.92, 0.86]
        }
        night = kind == .night ? 1 : 0
        ruleGap = ruling.gap
        // Measured on an old composition book: the margin an inch from the edge, the first line an inch and a quarter
        // from the top. A smaller sheet has them in proportion.
        let small = min(page.x / 1024, 1)
        ruleTop = (164 * small * 2).rounded() / 2
        let foot: Float = 34
        ruleBottom = ruleGap > 0 ? ruleTop + ((page.y - foot - ruleTop) / ruleGap).rounded(.down) * ruleGap : 0
        ruleHalf = 0.55
        marginAt = ruling == .plain ? 0 : (132 * small * 2).rounded() / 2 + 0.25
        marginHalf = 0.55
        bite = 0.84
        soft = [0.55, 0.60, 0.60, 1.3]
        mottle = kind == .night ? 0.09 : 0.040
    }
}

/// A colour as it is written in a design (sRGB), turned into the linear light the shader mixes in.
func colour(_ hex: UInt32, _ alpha: Float = 1) -> SIMD4<Float> {
    func linear(_ byte: UInt32) -> Float {
        let v = Float(byte & 0xFF) / 255
        return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
    }
    return SIMD4(linear(hex >> 16), linear(hex >> 8), linear(hex), alpha)
}
