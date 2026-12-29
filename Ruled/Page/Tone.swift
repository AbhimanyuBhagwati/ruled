import UIKit

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }
}

/// Colours of what lies on the paper without belonging to it.
struct Tone {
    let ink: UIColor
    let card: UIColor
    let words: UIColor

    init(_ paper: PaperKind) {
        switch paper {
        case .cream: (ink, card, words) = (UIColor(hex: 0x55707F), UIColor(hex: 0xFBF5E6), UIColor(hex: 0x3A3A3D))
        case .legal: (ink, card, words) = (UIColor(hex: 0x5C6E6C), UIColor(hex: 0xFCF2C4), UIColor(hex: 0x3A3A3D))
        case .green: (ink, card, words) = (UIColor(hex: 0x4F7060), UIColor(hex: 0xEAF1E1), UIColor(hex: 0x3A3A3D))
        case .night: (ink, card, words) = (UIColor(hex: 0x93A2A9), UIColor(hex: 0x34322C), UIColor(hex: 0xDCD8CF))
        }
    }
}

/// What the user has got used to: kept from one day to the next.
enum Habits {
    private static let store = UserDefaults.standard

    static var tool: Tool {
        get { Tool(rawValue: UInt8(clamping: store.integer(forKey: "tool"))) ?? .graphite }
        set { store.set(Int(newValue.rawValue), forKey: "tool") }
    }
    static var grade: Grade {
        get { store.object(forKey: "grade") == nil ? .medium : Grade(rawValue: UInt8(clamping: store.integer(forKey: "grade"))) ?? .medium }
        set { store.set(Int(newValue.rawValue), forKey: "grade") }
    }
    static var toolsOnRight: Bool {
        get { store.bool(forKey: "toolsOnRight") }
        set { store.set(newValue, forKey: "toolsOnRight") }
    }
    /// Where the tools are, as a share of the height.
    static var toolsAt: CGFloat {
        get { store.object(forKey: "toolsAt") == nil ? 0.5 : CGFloat(store.double(forKey: "toolsAt")) }
        set { store.set(Double(newValue), forKey: "toolsAt") }
    }
    static var book: UUID? {
        get { store.string(forKey: "book").flatMap(UUID.init) }
        set { store.set(newValue?.uuidString, forKey: "book") }
    }
}
