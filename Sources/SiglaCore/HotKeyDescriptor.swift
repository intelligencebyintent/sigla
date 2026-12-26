import Foundation

#if canImport(Carbon)
import Carbon.HIToolbox
#endif

public struct HotKeyDescriptor: Codable, Equatable, Sendable {
    public var keyCode: UInt32
    /// Carbon modifier flags: cmdKey (256), shiftKey (512), optionKey (2048), controlKey (4096)
    public var modifiers: UInt32

    public static let cmdFlag: UInt32 = 1 << 8       // 256
    public static let shiftFlag: UInt32 = 1 << 9     // 512
    public static let optionFlag: UInt32 = 1 << 11   // 2048
    public static let controlFlag: UInt32 = 1 << 12  // 4096

    /// Default: Control + Option + M (keyCode 46), avoids Dictum (⌃⌥D/C/V) and macOS Minimize All (⌥⌘M).
    public static let defaultNewWindow = HotKeyDescriptor(
        keyCode: 46,
        modifiers: controlFlag | optionFlag
    )

    public init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    public var isValid: Bool {
        // Require at least one of Control, Option, or Command so normal typing isn't swallowed.
        let required = Self.controlFlag | Self.optionFlag | Self.cmdFlag
        return (modifiers & required) != 0
    }

    public var displayString: String {
        var parts = ""
        if (modifiers & Self.controlFlag) != 0 { parts += "⌃" }
        if (modifiers & Self.optionFlag) != 0 { parts += "⌥" }
        if (modifiers & Self.shiftFlag) != 0 { parts += "⇧" }
        if (modifiers & Self.cmdFlag) != 0 { parts += "⌘" }
        parts += Self.keyLabel(for: keyCode)
        return parts
    }

    public var spokenName: String {
        var words: [String] = []
        if (modifiers & Self.controlFlag) != 0 { words.append("Control") }
        if (modifiers & Self.optionFlag) != 0 { words.append("Option") }
        if (modifiers & Self.shiftFlag) != 0 { words.append("Shift") }
        if (modifiers & Self.cmdFlag) != 0 { words.append("Command") }
        words.append(Self.keyLabel(for: keyCode))
        return words.joined(separator: " + ")
    }

    public static func keyLabel(for keyCode: UInt32) -> String {
        switch keyCode {
        case 0: return "A"
        case 1: return "S"
        case 2: return "D"
        case 3: return "F"
        case 4: return "H"
        case 5: return "G"
        case 6: return "Z"
        case 7: return "X"
        case 8: return "C"
        case 9: return "V"
        case 11: return "B"
        case 12: return "Q"
        case 13: return "W"
        case 14: return "E"
        case 15: return "R"
        case 16: return "Y"
        case 17: return "T"
        case 18: return "1"
        case 19: return "2"
        case 20: return "3"
        case 21: return "4"
        case 22: return "6"
        case 23: return "5"
        case 24: return "="
        case 25: return "9"
        case 26: return "7"
        case 27: return "-"
        case 28: return "8"
        case 29: return "0"
        case 30: return "]"
        case 31: return "O"
        case 32: return "U"
        case 33: return "["
        case 34: return "I"
        case 35: return "P"
        case 36: return "↩"
        case 37: return "L"
        case 38: return "J"
        case 39: return "'"
        case 40: return "K"
        case 41: return ";"
        case 42: return "\\"
        case 43: return ","
        case 44: return "/"
        case 45: return "N"
        case 46: return "M"
        case 47: return "."
        case 48: return "⇥"
        case 49: return "Space"
        case 50: return "`"
        case 51: return "⌫"
        case 53: return "Esc"
        case 96: return "F5"
        case 97: return "F6"
        case 98: return "F7"
        case 99: return "F3"
        case 100: return "F8"
        case 101: return "F9"
        case 103: return "F11"
        case 105: return "F13"
        case 109: return "F10"
        case 111: return "F12"
        case 118: return "F4"
        case 120: return "F2"
        case 122: return "F1"
        default: return "Key \(keyCode)"
        }
    }
}
