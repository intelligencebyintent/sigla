import Foundation

public enum ViewMode: String, Codable, CaseIterable, Sendable {
    case formatted
    case textual

    public var displayName: String {
        switch self {
        case .formatted: return "Formatted"
        case .textual: return "Textual"
        }
    }

    public mutating func toggle() {
        self = (self == .formatted) ? .textual : .formatted
    }
}

public enum AppearanceMode: String, Codable, CaseIterable, Sendable {
    case system
    case light
    case dark

    public var displayName: String {
        switch self {
        case .system: return "Match System"
        case .light: return "Light Paper"
        case .dark: return "Dark Ink"
        }
    }
}

public struct DocumentStats: Equatable, Sendable {
    public let words: Int
    public let characters: Int
    public let lines: Int
    public let readingMinutes: Int

    public static func compute(for text: String) -> DocumentStats {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return DocumentStats(words: 0, characters: 0, lines: 0, readingMinutes: 0)
        }
        let words = trimmed.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).count
        let chars = text.count
        let lines = text.components(separatedBy: .newlines).count
        let minutes = max(1, Int(ceil(Double(words) / 225.0)))
        return DocumentStats(words: words, characters: chars, lines: lines, readingMinutes: minutes)
    }
}

public enum FilenameSuggester {
    public static func suggestedFilename(for markdown: String, fallback: String = "Untitled") -> String {
        let lines = markdown.components(separatedBy: .newlines)
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            var candidate = trimmed
            // Strip leading markdown heading markers
            if candidate.hasPrefix("#") {
                candidate = String(candidate.drop(while: { $0 == "#" })).trimmingCharacters(in: .whitespaces)
            }
            // Strip simple inline markdown markers
            candidate = candidate
                .replacingOccurrences(of: "**", with: "")
                .replacingOccurrences(of: "__", with: "")
                .replacingOccurrences(of: "`", with: "")
                .replacingOccurrences(of: "~~", with: "")
            // Remove filesystem-unsafe chars
            let disallowed = CharacterSet(charactersIn: "/\\:?%*|\"<>")
            candidate = candidate.components(separatedBy: disallowed).joined(separator: " ")
            candidate = candidate.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            if candidate.count > 64 {
                candidate = String(candidate.prefix(64)).trimmingCharacters(in: .whitespaces)
            }
            if !candidate.isEmpty {
                return candidate
            }
        }
        return fallback
    }
}
