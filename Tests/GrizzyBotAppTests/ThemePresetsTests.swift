import AppKit
import GrizzyBotCore
import Testing
@testable import GrizzyBot

@Suite("Theme presets")
@MainActor
struct ThemePresetsTests {
    @Test("Noir Gold presets are listed in the built-in gallery")
    func noirGoldIsBuiltIn() {
        let ids = ThemePresets.builtIn.map(\.id)
        #expect(ids.contains("noir-gold-dark"))
        #expect(ids.contains("noir-gold-light"))
        #expect(ThemePresets.preset(id: "noir-gold-dark")?.isDark == true)
        #expect(ThemePresets.preset(id: "noir-gold-light")?.isDark == false)
    }

    @Test("Applying any preset leaves System mode so it survives relaunch")
    func applyPresetLeavesSystemMode() {
        let manager = ThemeManager()
        manager.applySystemAppearance()

        manager.applyPreset(ThemePresets.noirGoldLight)
        #expect(manager.appearanceMode == .light)
        #expect(manager.activePresetId == "noir-gold-light")

        manager.applyPreset(ThemePresets.noirGold)
        #expect(manager.appearanceMode == .dark)
        #expect(manager.activePresetId == "noir-gold-dark")

        // A relaunch loads the saved config; the preset must not be swapped for Dark.
        var config = AppConfig()
        manager.snapshot(for: &config)
        let restored = ThemeManager()
        restored.load(from: config)
        #expect(restored.activePresetId == "noir-gold-dark")
        #expect(restored.appearanceMode == .dark)
    }

    @Test("Only Noir Gold (dark) ships a backdrop, matching the Reasonix pack")
    func onlyNoirGoldHasBackdrop() throws {
        let backdrop = try #require(ThemePresets.noirGold.backdrop)
        #expect(ThemePresets.noirGoldLight.backdrop == nil)
        #expect(ThemePresets.builtIn.filter { $0.id != "noir-gold-dark" && $0.backdrop != nil }.isEmpty)

        #expect(backdrop.resource == "noir-gold-background")
        #expect(backdrop.focusX == 0.73)
        #expect(backdrop.focusY == 0.43)
        #expect(backdrop.homeOpacity == 0.94)
        #expect(backdrop.taskOpacity == 0.18)
        #expect(backdrop.overlayStrength == 0.74)
        #expect(backdrop.paneOpacity == 0.5)
    }

    @Test("Noir Gold backdrop image is bundled and loads")
    func backdropImageIsBundled() throws {
        let url = try #require(
            Bundle.main.url(forResource: "noir-gold-background", withExtension: "webp", subdirectory: "Themes"),
            "Resources/Themes must be copied into the app bundle"
        )
        let image = try #require(NSImage(contentsOf: url))
        #expect(image.size.width == 2560)
        #expect(image.size.height == 1440)
        #expect(ThemePresets.noirGold.backdrop?.image() != nil)
    }

    @Test("Backdrop opacities follow the working state")
    func backdropOpacities() throws {
        let backdrop = try #require(ThemePresets.noirGold.backdrop)
        #expect(backdrop.activeOpacity(isWorking: false) == 0.94)
        #expect(backdrop.activeOpacity(isWorking: true) == 0.18)
        // A veiled idle picture: 0.74 of the page colour. While working the
        // picture dims and the veil is weaker.
        #expect(backdrop.veilOpacity(isDark: true, active: backdrop.homeOpacity) == 0.74)
        #expect(backdrop.veilOpacity(isDark: true, active: backdrop.taskOpacity) < 0.74)
        // A fully hidden picture leaves the page colour untouched.
        #expect(backdrop.veilOpacity(isDark: true, active: 0) == 0)
    }

    @Test("Backdrop covers the container and keeps its focus point")
    func backdropFillFrame() {
        let image = CGSize(width: 2560, height: 1440)
        // Wide window: the height binds, overflow is horizontal and the focus
        // point (0.73) pushes that overflow to the trailing edge.
        let wide = ThemeBackdropView.fillFrame(
            imageSize: image,
            container: CGSize(width: 1280, height: 800),
            focusX: 0.73,
            focusY: 0.43
        )
        #expect(abs(wide.width - 1422.222) < 0.01)
        #expect(wide.height == 800)
        #expect(wide.minY == 0)
        #expect(abs(wide.minX - -(wide.width - 1280) * 0.73) < 0.001)

        // Narrow container: the height still binds, overflow grows and stays
        // anchored by focusX with no vertical overflow to anchor.
        let tall = ThemeBackdropView.fillFrame(
            imageSize: image,
            container: CGSize(width: 600, height: 900),
            focusX: 0.73,
            focusY: 0.43
        )
        #expect(abs(tall.width - 1600) < 0.001)
        #expect(tall.height == 900)
        #expect(tall.minY == 0)
        #expect(abs(tall.minX - -(1600 - 600) * 0.73) < 0.001)

        // Always covers the container on both axes.
        #expect(wide.width >= 1280 && wide.height >= 800)
        #expect(tall.width >= 600 && tall.height >= 900)
    }

    @Test("Backdrop is available to the UI only while Noir Gold is active")
    func backdropFollowsActivePreset() {
        let manager = ThemeManager()
        #expect(manager.backdrop == nil)

        manager.applyPreset(ThemePresets.noirGold)
        #expect(manager.backdrop == ThemePresets.noirGold.backdrop)

        manager.applyPreset(ThemePresets.noirGoldLight)
        #expect(manager.backdrop == nil)

        manager.applySystemAppearance()
        #expect(manager.backdrop == nil)
    }
}
