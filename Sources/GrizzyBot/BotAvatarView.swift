import AppKit
import GrizzyBotCore
import SwiftUI

/// Bot avatar: an uploaded picture, or else the bot's critter on its colour, in a circle.
struct BotAvatarView: View {
    let bot: Bot
    var size: CGFloat = 38
    @Environment(AppStore.self) private var store

    var body: some View {
        Group {
            if let image = AvatarImageCache.image(for: bot, url: store.avatarImageURL(for: bot)) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(Circle())
            } else {
                CritterView(number: BotCritter.resolve(bot.avatarCritter, botId: bot.id), color: bot.color)
            }
        }
        .frame(width: size, height: size)
    }
}

/// One bundled critter. Some are cut out, so the bot's colour shows behind them.
struct CritterView: View {
    let number: Int
    let color: String

    var body: some View {
        ZStack {
            Circle().fill(Color(hex: color))
            if let image = CritterImages.image(number) {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            }
        }
        .clipShape(Circle())
    }
}

/// The critter pictures in `Resources/Critters` (sources are listed in SOURCES.md there).
@MainActor
enum CritterImages {
    private static let cache = NSCache<NSString, NSImage>()

    static func image(_ number: Int) -> NSImage? {
        let name = BotCritter.resourceName(number)
        if let hit = cache.object(forKey: name as NSString) { return hit }
        guard let url = url(name), let image = NSImage(contentsOf: url) else { return nil }
        cache.setObject(image, forKey: name as NSString)
        return image
    }

    /// Bundled by Xcode at `Contents/Resources/Critters`, or by SwiftPM inside its resource bundle.
    private static func url(_ name: String) -> URL? {
        if let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "Critters") {
            return url
        }
        #if SWIFT_PACKAGE
        return Bundle.module.url(forResource: name, withExtension: "png", subdirectory: "Critters")
        #else
        return nil
        #endif
    }
}

/// Decoded avatars keyed by bot and revision, so list rows don't hit disk on every render.
@MainActor
enum AvatarImageCache {
    private static let cache = NSCache<NSString, NSImage>()

    static func image(for bot: Bot, url: URL?) -> NSImage? {
        guard let rev = bot.avatarImageRev, let url else { return nil }
        let key = "\(bot.id)-\(rev)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let image = NSImage(contentsOf: url) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    /// Centre-crops to a square and scales to `edge` px, returning PNG data.
    static func normalizedPNG(from url: URL, edge: Int = 256) -> Data? {
        guard let source = NSImage(contentsOf: url),
              let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: edge, pixelsHigh: edge,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return nil }
        let side = min(source.size.width, source.size.height)
        guard side > 0 else { return nil }
        let crop = NSRect(
            x: (source.size.width - side) / 2, y: (source.size.height - side) / 2,
            width: side, height: side)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        source.draw(in: NSRect(x: 0, y: 0, width: edge, height: edge), from: crop, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }
}
