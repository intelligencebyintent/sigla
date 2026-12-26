import Foundation

public enum SyntaxTokenKind: Equatable, Sendable {
    case keyword
    case string
    case comment
    case number
    case typeName
    case property
}

public struct SyntaxToken: Equatable, Sendable {
    public let kind: SyntaxTokenKind
    /// UTF-16 range relative to the code snippet string
    public let range: NSRange
}

public struct SyntaxHighlighter: Sendable {
    public init() {}

    public func tokenize(_ code: String, language: String) -> [SyntaxToken] {
        let lang = language.lowercased()
        let ns = code as NSString
        let len = ns.length
        guard len > 0 else { return [] }

        let keywords: Set<String>
        let lineCommentPrefix: String
        let hashComment: Bool

        switch lang {
        case "swift":
            keywords = ["import", "struct", "class", "enum", "protocol", "extension", "func", "var", "let", "if", "else", "guard", "return", "switch", "case", "default", "for", "in", "while", "repeat", "break", "continue", "true", "false", "nil", "self", "Self", "public", "private", "internal", "fileprivate", "static", "final", "override", "async", "await", "throws", "try", "catch", "throw", "some", "any", "where", "init", "deinit", "as", "is", "nil"]
            lineCommentPrefix = "//"
            hashComment = false
        case "python", "py":
            keywords = ["def", "class", "import", "from", "as", "return", "if", "elif", "else", "for", "in", "while", "break", "continue", "pass", "try", "except", "finally", "raise", "with", "lambda", "and", "or", "not", "is", "None", "True", "False", "async", "await", "yield", "self"]
            lineCommentPrefix = ""
            hashComment = true
        case "javascript", "js", "typescript", "ts", "jsx", "tsx":
            keywords = ["const", "let", "var", "function", "return", "if", "else", "for", "of", "in", "while", "switch", "case", "default", "break", "continue", "import", "export", "from", "class", "extends", "new", "this", "async", "await", "try", "catch", "finally", "throw", "true", "false", "null", "undefined", "interface", "type"]
            lineCommentPrefix = "//"
            hashComment = false
        case "bash", "sh", "zsh", "shell":
            keywords = ["if", "then", "else", "elif", "fi", "for", "in", "do", "done", "while", "case", "esac", "function", "export", "local", "return", "echo", "cd", "ls", "grep", "curl", "python3", "git", "swift"]
            lineCommentPrefix = ""
            hashComment = true
        case "sql":
            keywords = ["SELECT", "FROM", "WHERE", "INSERT", "INTO", "VALUES", "UPDATE", "SET", "DELETE", "CREATE", "TABLE", "ALTER", "DROP", "JOIN", "LEFT", "RIGHT", "INNER", "ON", "AS", "AND", "OR", "NOT", "ORDER", "BY", "GROUP", "LIMIT", "DISTINCT", "NULL", "TRUE", "FALSE", "select", "from", "where", "insert", "into", "values", "update", "set", "delete", "create", "table", "join", "left", "right", "inner", "on", "as", "and", "or", "not", "order", "by", "group", "limit", "distinct", "null", "true", "false"]
            lineCommentPrefix = "--"
            hashComment = false
        case "json":
            keywords = ["true", "false", "null"]
            lineCommentPrefix = ""
            hashComment = false
        default:
            keywords = ["func", "function", "def", "class", "struct", "let", "var", "const", "if", "else", "for", "while", "return", "import", "from", "true", "false", "null", "nil", "None", "True", "False", "async", "await", "try", "catch"]
            lineCommentPrefix = "//"
            hashComment = (lang == "yaml" || lang == "yml" || lang == "toml" || lang == "ruby" || lang == "rb")
        }

        var tokens: [SyntaxToken] = []
        var idx = 0

        while idx < len {
            let ch = ns.character(at: idx)

            // Line comments (// or --)
            if !lineCommentPrefix.isEmpty {
                let pLen = lineCommentPrefix.utf16.count
                if idx + pLen <= len && ns.substring(with: NSRange(location: idx, length: pLen)) == lineCommentPrefix {
                    var e = idx + pLen
                    while e < len && ns.character(at: e) != 10 { e += 1 }
                    tokens.append(SyntaxToken(kind: .comment, range: NSRange(location: idx, length: e - idx)))
                    idx = e
                    continue
                }
            }

            // Hash comment (#)
            if hashComment && ch == 35 {
                var e = idx + 1
                while e < len && ns.character(at: e) != 10 { e += 1 }
                tokens.append(SyntaxToken(kind: .comment, range: NSRange(location: idx, length: e - idx)))
                idx = e
                continue
            }

            // Strings ("..." or '...')
            if ch == 34 || ch == 39 {
                let quote = ch
                var e = idx + 1
                while e < len {
                    let c = ns.character(at: e)
                    if c == 92 && e + 1 < len { e += 2; continue }
                    if c == quote { e += 1; break }
                    if c == 10 { break }
                    e += 1
                }
                tokens.append(SyntaxToken(kind: .string, range: NSRange(location: idx, length: e - idx)))
                idx = e
                continue
            }

            // Numbers
            if ch >= 48 && ch <= 57 {
                let prevIsIdent = idx > 0 && isIdentChar(ns.character(at: idx - 1))
                if !prevIsIdent {
                    var e = idx + 1
                    while e < len {
                        let c = ns.character(at: e)
                        if (c >= 48 && c <= 57) || c == 46 || c == 95 || c == 120 || (c >= 65 && c <= 70) || (c >= 97 && c <= 102) {
                            e += 1
                        } else {
                            break
                        }
                    }
                    tokens.append(SyntaxToken(kind: .number, range: NSRange(location: idx, length: e - idx)))
                    idx = e
                    continue
                }
            }

            // Identifiers / Keywords / Types
            if isIdentStart(ch) {
                var e = idx + 1
                while e < len && isIdentChar(ns.character(at: e)) { e += 1 }
                let wordRange = NSRange(location: idx, length: e - idx)
                let word = ns.substring(with: wordRange)
                if keywords.contains(word) {
                    tokens.append(SyntaxToken(kind: .keyword, range: wordRange))
                } else if lang == "json", e < len {
                    // Check if followed by whitespace + ':'
                    var k = e
                    while k < len && (ns.character(at: k) == 32 || ns.character(at: k) == 9) { k += 1 }
                    if k < len && ns.character(at: k) == 58 {
                        tokens.append(SyntaxToken(kind: .property, range: wordRange))
                    }
                } else if let first = word.unicodeScalars.first, CharacterSet.uppercaseLetters.contains(first), word.count > 1, !keywords.contains(word) {
                    tokens.append(SyntaxToken(kind: .typeName, range: wordRange))
                }
                idx = e
                continue
            }

            idx += 1
        }

        return tokens
    }

    private func isIdentStart(_ ch: unichar) -> Bool {
        (ch >= 65 && ch <= 90) || (ch >= 97 && ch <= 122) || ch == 95
    }

    private func isIdentChar(_ ch: unichar) -> Bool {
        isIdentStart(ch) || (ch >= 48 && ch <= 57)
    }
}
