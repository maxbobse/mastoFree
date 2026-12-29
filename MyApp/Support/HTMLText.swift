import Foundation

/// Converts the limited HTML that Mastodon returns for post content into an `AttributedString`.
enum HTMLText {
    static func plain(_ html: String) -> String {
        String(attributed(html).characters)
    }

    static func attributed(_ html: String) -> AttributedString {
        var output = AttributedString()
        var hasContent = false
        var link: URL?
        var pendingBreaks = 0
        var hiddenDepth = 0
        var spanStack: [Bool] = []

        func emit(_ text: String) {
            guard hiddenDepth == 0, !text.isEmpty else { return }
            if pendingBreaks > 0, hasContent {
                output.append(AttributedString(String(repeating: "\n", count: min(pendingBreaks, 2))))
            }
            pendingBreaks = 0
            var piece = AttributedString(text)
            if let link { piece.link = link }
            output.append(piece)
            hasContent = true
        }

        func handleTag(_ raw: String) {
            let closing = raw.hasPrefix("/")
            let body = closing ? String(raw.dropFirst()) : raw
            let name = body.prefix { !$0.isWhitespace && $0 != "/" }.lowercased()
            switch (name, closing) {
            case ("br", _): pendingBreaks += 1
            case ("p", true): pendingBreaks += 2
            case ("li", false): pendingBreaks += 1; emit("• ")
            case ("a", false):
                if let href = attribute("href", in: body) { link = URL(string: decode(href)) }
            case ("a", true): link = nil
            case ("span", false):
                let invisible = (attribute("class", in: body) ?? "").contains("invisible")
                spanStack.append(invisible)
                if invisible { hiddenDepth += 1 }
            case ("span", true):
                if spanStack.popLast() == true { hiddenDepth -= 1 }
            default: break
            }
        }

        var index = html.startIndex
        while index < html.endIndex {
            if html[index] == "<" {
                guard let close = html[index...].firstIndex(of: ">") else {
                    emit(decode(String(html[index...])))
                    break
                }
                handleTag(String(html[html.index(after: index)..<close]))
                index = html.index(after: close)
            } else {
                let next = html[index...].firstIndex(of: "<") ?? html.endIndex
                emit(decode(String(html[index..<next])))
                index = next
            }
        }
        return output
    }

    private static func attribute(_ name: String, in tag: String) -> String? {
        for quote in ["\"", "'"] {
            guard let range = tag.range(of: "\(name)=\(quote)") else { continue }
            let rest = tag[range.upperBound...]
            if let end = rest.firstIndex(of: Character(quote)) { return String(rest[..<end]) }
        }
        return nil
    }

    private static func decode(_ string: String) -> String {
        guard string.contains("&") else { return string }
        var result = ""
        var index = string.startIndex
        while index < string.endIndex {
            if string[index] == "&",
               let semicolon = string[index...].firstIndex(of: ";"),
               string.distance(from: index, to: semicolon) <= 10,
               let replacement = entity(String(string[string.index(after: index)..<semicolon])) {
                result += replacement
                index = string.index(after: semicolon)
            } else {
                result.append(string[index])
                index = string.index(after: index)
            }
        }
        return result
    }

    private static func entity(_ name: String) -> String? {
        switch name {
        case "amp": return "&"
        case "lt": return "<"
        case "gt": return ">"
        case "quot": return "\""
        case "apos": return "'"
        case "nbsp": return " "
        default:
            if name.hasPrefix("#x"), let value = UInt32(name.dropFirst(2), radix: 16), let scalar = Unicode.Scalar(value) {
                return String(Character(scalar))
            }
            if name.hasPrefix("#"), let value = UInt32(name.dropFirst()), let scalar = Unicode.Scalar(value) {
                return String(Character(scalar))
            }
            return nil
        }
    }
}
