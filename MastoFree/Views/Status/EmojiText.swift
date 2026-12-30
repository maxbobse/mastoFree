import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Renders text in which `:shortcode:` custom emoji are replaced by their images.
struct EmojiText: View {
    let attributed: AttributedString
    let emojis: [CustomEmoji]

    init(_ attributed: AttributedString, emojis: [CustomEmoji]) {
        self.attributed = attributed
        self.emojis = emojis
    }

    init(_ string: String, emojis: [CustomEmoji]) {
        self.init(AttributedString(string), emojis: emojis)
    }

    var body: some View {
        #if canImport(UIKit)
        if emojis.isEmpty {
            Text(attributed)
        } else {
            build(using: EmojiImageCache.shared)
                .task(id: emojis.map(\.shortcode)) { await EmojiImageCache.shared.load(emojis) }
        }
        #else
        Text(attributed)
        #endif
    }

    #if canImport(UIKit)
    private func build(using cache: EmojiImageCache) -> Text {
        var result = Text("")
        var cursor = attributed.startIndex
        while cursor < attributed.endIndex {
            // Find the earliest emoji shortcode (with a loaded image) after the cursor.
            var best: (range: Range<AttributedString.Index>, image: UIImage)?
            for emoji in emojis {
                guard let image = cache.images[emoji.staticUrl ?? emoji.url],
                      let range = attributed[cursor...].range(of: ":\(emoji.shortcode):") else { continue }
                if best == nil || range.lowerBound < best!.range.lowerBound { best = (range, image) }
            }
            guard let best else {
                result = Text("\(result)\(Text(AttributedString(attributed[cursor...])))")
                break
            }
            let before = Text(AttributedString(attributed[cursor..<best.range.lowerBound]))
            result = Text("\(result)\(before)\(Text(Image(uiImage: best.image)))")
            cursor = best.range.upperBound
        }
        return result
    }
    #endif
}

#if canImport(UIKit)
/// Downloads and caches custom emoji images, scaled to roughly text height.
@Observable
final class EmojiImageCache {
    static let shared = EmojiImageCache()

    private(set) var images: [String: UIImage] = [:]
    @ObservationIgnored private var inFlight: Set<String> = []

    func load(_ emojis: [CustomEmoji]) async {
        for emoji in emojis {
            let key = emoji.staticUrl ?? emoji.url
            guard images[key] == nil, !inFlight.contains(key), let url = URL(string: key) else { continue }
            inFlight.insert(key)
            defer { inFlight.remove(key) }
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let image = UIImage(data: data) else { continue }
            images[key] = Self.scaled(image, height: 20)
        }
    }

    private static func scaled(_ image: UIImage, height: CGFloat) -> UIImage {
        guard image.size.height > 0 else { return image }
        let size = CGSize(width: image.size.width * height / image.size.height, height: height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
#endif
