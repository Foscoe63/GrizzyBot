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
}
