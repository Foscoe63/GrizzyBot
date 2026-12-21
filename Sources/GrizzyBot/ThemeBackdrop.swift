import AppKit
import SwiftUI

/// A theme's optional picture behind the app, and how it wants to be shown.
///
/// Mirrors Reasonix's `background` block: the image is scaled to fill (never
/// stretched), anchored at a focal point so a portrait does not lose its
/// subject on a wide window, shown at `homeOpacity` while the bot is idle and
/// dimmed to `taskOpacity` while a turn is running, with a page-colour veil of
/// `overlayStrength` between the picture and the UI.
struct ThemeBackdrop: Sendable, Hashable {
    /// File name without extension of an image in `Resources/Themes`.
    var resource: String
    var resourceExtension: String = "webp"
    /// Focal point within the image, 0...1 from the top-leading corner.
    var focusX: Double = 0.5
    var focusY: Double = 0.5
    /// Opacity when nothing is running.
    var homeOpacity: Double = 1
    /// Opacity while a turn is running, so the picture does not fight a transcript.
    var taskOpacity: Double = 0.2
    /// How strongly the page colour veils the picture, 0...1.
    var overlayStrength: Double = 0.65
    /// Opacity of the side panes' own fill over the backdrop, 0...1.
    var paneOpacity: Double = 0.5

    /// The opacity of the picture at the given state.
    func activeOpacity(isWorking: Bool) -> Double {
        min(max(isWorking ? taskOpacity : homeOpacity, 0), 1)
    }

    /// The fraction of the page colour laid over the picture. Mirrors
    /// Reasonix: dark mode uses `overlayStrength` as written; light mode keeps
    /// a gentler scrim so a pale palette does not wash the picture out to
    /// white. The veil fades in with the picture, so a nearly invisible
    /// backdrop does not darken the page.
    func veilOpacity(isDark: Bool, active: Double) -> Double {
        let clamped = min(max(active, 0), 1)
        let strength = isDark ? overlayStrength : overlayStrength * 0.58
        return min(max(strength * min(clamped * 4, 1), 0), 1)
    }

    /// Resolves the image from the app bundle (or SwiftPM's resource bundle in
    /// a plain `swift build` run). Cached because the image is large and the
    /// backdrop view re-evaluates on state changes.
    @MainActor
    func image() -> NSImage? {
        BackdropImageCache.shared.image(resource: resource, ext: resourceExtension)
    }
}

@MainActor
private final class BackdropImageCache {
    static let shared = BackdropImageCache()
    private var cache: [String: NSImage?] = [:]

    func image(resource: String, ext: String) -> NSImage? {
        let key = "\(resource).\(ext)"
        if let cached = cache[key] { return cached }
        let image = Self.url(resource: resource, ext: ext).flatMap { NSImage(contentsOf: $0) }
        cache[key] = image
        return image
    }

    /// Bundled by Xcode (and make-app.sh) at `Contents/Resources/Themes`, or
    /// by SwiftPM inside its resource bundle for a plain `swift build` run.
    static func url(resource: String, ext: String) -> URL? {
        if let url = Bundle.main.url(forResource: resource, withExtension: ext, subdirectory: "Themes") {
            return url
        }
        guard let resources = Bundle.main.resourceURL else { return nil }
        let nested = (try? FileManager.default.contentsOfDirectory(
            at: resources,
            includingPropertiesForKeys: nil
        )) ?? []
        for bundle in nested where bundle.pathExtension == "bundle" {
            let candidate = bundle
                .appendingPathComponent("Contents/Resources/Themes", isDirectory: true)
                .appendingPathComponent("\(resource).\(ext)")
            if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
        }
        return nil
    }
}

/// The backdrop layer: page colour, the picture, and the page-colour veil over
/// it. Put behind the shell's content in a `ZStack`; the shell hides its own
/// opaque content fill while a backdrop is active so the picture shows through.
struct ThemeBackdropView: View {
    let backdrop: ThemeBackdrop
    let isDark: Bool
    /// True while the active bot has a running turn (or is waiting on input).
    let isWorking: Bool
    /// The page colour behind and veiling the picture.
    let pageColor: Color

    var body: some View {
        let opacity = backdrop.activeOpacity(isWorking: isWorking)
        let veil = backdrop.veilOpacity(isDark: isDark, active: opacity)
        let image = backdrop.image()
        GeometryReader { geo in
            ZStack {
                pageColor
                if let image {
                    let frame = Self.fillFrame(
                        imageSize: image.size,
                        container: geo.size,
                        focusX: backdrop.focusX,
                        focusY: backdrop.focusY
                    )
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: frame.width, height: frame.height)
                        .offset(x: frame.minX, y: frame.minY)
                        .opacity(opacity)
                }
                pageColor.opacity(veil)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .clipped()
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .animation(.easeInOut(duration: 0.25), value: isWorking)
    }

    /// The rect (in container coordinates, top-leading origin) an image must
    /// occupy to cover `container` like CSS `background-size: cover` while
    /// keeping the focal point fixed at `focusX`/`focusY` of the viewport.
    static func fillFrame(imageSize: CGSize, container: CGSize, focusX: Double, focusY: Double) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0,
              container.width > 0, container.height > 0 else {
            return CGRect(origin: .zero, size: container)
        }
        let scale = max(container.width / imageSize.width, container.height / imageSize.height)
        let scaled = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        // Overflow is how much of the picture hangs past each edge; positioning
        // the focal point at `focusX`/`focusY` of the viewport pushes that
        // overflow onto the opposite side, exactly like CSS background-position.
        let overflowX = scaled.width - container.width
        let overflowY = scaled.height - container.height
        let fx = min(max(focusX, 0), 1)
        let fy = min(max(focusY, 0), 1)
        return CGRect(
            origin: CGPoint(x: -overflowX * fx, y: -overflowY * fy),
            size: scaled
        )
    }
}

// MARK: - Environment + surface modifiers

private struct ThemeBackdropKey: EnvironmentKey {
    static let defaultValue: ThemeBackdrop? = nil
}

extension EnvironmentValues {
    var themeBackdrop: ThemeBackdrop? {
        get { self[ThemeBackdropKey.self] }
        set { self[ThemeBackdropKey.self] = newValue }
    }
}

/// A page-level fill that steps aside for an active theme backdrop so the
/// picture shows through. Without a backdrop it is the plain colour as before.
private struct ThemePageBackground: ViewModifier {
    @Environment(\.themeBackdrop) private var backdrop
    let color: Color

    func body(content: Content) -> some View {
        content.background(backdrop == nil ? color : Color.clear)
    }
}

/// A side pane's fill: opaque normally, and mixed with transparency at the
/// backdrop's `paneOpacity` over a picture so the text keeps its contrast.
private struct ThemePaneBackground: ViewModifier {
    @Environment(\.themeBackdrop) private var backdrop
    let color: Color

    func body(content: Content) -> some View {
        content.background {
            if let backdrop {
                color.opacity(backdrop.paneOpacity)
            } else {
                color
            }
        }
    }
}

extension View {
    /// Page fill that yields to the active theme's backdrop.
    func themePageBackground(_ color: Color) -> some View {
        modifier(ThemePageBackground(color: color))
    }

    /// Sidebar / panel fill that turns translucent over an active backdrop.
    func themePaneBackground(_ color: Color) -> some View {
        modifier(ThemePaneBackground(color: color))
    }
}
