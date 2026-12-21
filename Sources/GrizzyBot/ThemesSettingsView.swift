import GrizzyBotCore
import SwiftUI

struct ThemesSettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(ThemeManager.self) private var themeManager
    @State private var search = ""
    @State private var filter: ThemeGalleryFilter = .all
    @State private var hoveredId: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Customize the look and feel of your chat interface.")
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)

            HStack(spacing: 8) {
                ForEach(ThemeGalleryFilter.allCases) { item in
                    filterChip(item, count: count(for: item))
                }
                Spacer(minLength: 8)
                searchField
            }

            if let active = activePreset {
                activeBanner(active)
            }

            HStack(spacing: 8) {
                Text(sectionTitle)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textBright)
                Text("\(filteredPresets.count)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Theme.bgChip))
            }

            ScrollView {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 230, maximum: 320), spacing: 14)],
                    spacing: 14
                ) {
                    ForEach(filteredPresets) { preset in
                        themeCard(preset)
                    }
                }
                .padding(.bottom, 8)
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
                .foregroundStyle(Theme.textMuted)
            TextField("Search themes", text: $search)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(Theme.textBright)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(width: 200)
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Theme.borderInputsDark, lineWidth: 1)
        }
    }

    private var sectionTitle: String {
        switch filter {
        case .all: return search.isEmpty ? "Built-in Themes" : "Search Results"
        case .builtIn: return "Built-in Themes"
        case .grizzy: return "Grizzy Themes"
        }
    }

    private var activePreset: ThemePreset? {
        if themeManager.appearanceMode == .system {
            return ThemePresets.system
        }
        return ThemePresets.preset(id: themeManager.activePresetId)
            ?? ThemePresets.builtIn.first { $0.id == themeManager.activePresetId }
    }

    private func count(for item: ThemeGalleryFilter) -> Int {
        ThemePresets.builtIn.filter { preset in
            switch item {
            case .all: return true
            case .builtIn: return preset.id != ThemePresets.grizzy.id
            case .grizzy: return preset.id == ThemePresets.grizzy.id
            }
        }.count
    }

    private func filterChip(_ item: ThemeGalleryFilter, count: Int) -> some View {
        Button {
            filter = item
        } label: {
            HStack(spacing: 4) {
                Text(item.title)
                Text("(\(count))")
                    .foregroundStyle(filter == item ? Theme.textSecondary : Theme.textMuted)
            }
            .font(.system(size: 12, weight: filter == item ? .semibold : .regular))
            .foregroundStyle(filter == item ? Theme.textBright : Theme.textSecondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(filter == item ? Theme.bgSelectedRow : Theme.bgChip)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var filteredPresets: [ThemePreset] {
        ThemePresets.builtIn.filter { preset in
            switch filter {
            case .all: break
            case .builtIn:
                if preset.id == ThemePresets.grizzy.id { return false }
            case .grizzy:
                if preset.id != ThemePresets.grizzy.id { return false }
            }
            let q = search.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !q.isEmpty else { return true }
            let hay = "\(preset.name) \(preset.author)".lowercased()
            return hay.contains(q.lowercased())
        }
    }

    private func isActive(_ preset: ThemePreset) -> Bool {
        if preset.isSystem {
            return themeManager.appearanceMode == .system
        }
        return themeManager.activePresetId == preset.id
    }

    private func activeBanner(_ preset: ThemePreset) -> some View {
        HStack {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.green)
                Text("Currently Active")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.textBright)
                Text(preset.name)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Theme.green.opacity(0.15)))
            }
            Spacer()
            Button {
                resetToDefault()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 10, weight: .semibold))
                    Text("Reset to Default")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(Theme.textSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Capsule().fill(Theme.bgChip))
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Theme.green.opacity(0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Theme.green.opacity(0.2), lineWidth: 1)
                )
        )
    }

    private func themeCard(_ preset: ThemePreset) -> some View {
        let preview = GrizzyThemePalette.fromOsaurus(preset.colors, isDark: preset.isDark)
        let active = isActive(preset)
        let hovered = hoveredId == preset.id
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

        return Button {
            if !active { apply(preset) }
        } label: {
            VStack(spacing: 0) {
                ThemePreviewMockup(palette: preview)
                    .frame(height: 140)
                    .overlay(alignment: .topTrailing) {
                        if active {
                            HStack(spacing: 4) {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 9, weight: .heavy))
                                Text("Active")
                                    .font(.system(size: 10, weight: .bold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(preview.orange))
                            .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                            .padding(10)
                        }
                    }
                    .overlay(alignment: .bottom) {
                        if hovered && !active {
                            Text("Apply Theme")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(.black.opacity(0.65)))
                                .padding(.bottom, 10)
                                .transition(.opacity.combined(with: .scale(scale: 0.95)))
                        }
                    }

                Divider().overlay(Theme.borderListRowsAlt)

                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(preset.name)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.textBright)
                            .lineLimit(1)
                        HStack(spacing: 6) {
                            Text(preset.author)
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.textMuted)
                                .lineLimit(1)
                            Image(systemName: preset.isSystem ? "circle.lefthalf.filled" : (preset.isDark ? "moon.fill" : "sun.max.fill"))
                                .font(.system(size: 9))
                                .foregroundStyle(Theme.textMuted)
                        }
                    }
                    Spacer(minLength: 4)
                    HStack(spacing: -5) {
                        swatch(preview.orange)
                        swatch(preview.green)
                        swatch(preview.bgSidebar)
                        swatch(preview.textPrimary)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
            }
            .background(Theme.bgCard)
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    active ? preview.orange : (hovered ? preview.orange.opacity(0.5) : Theme.borderListRowsAlt),
                    lineWidth: active ? 2 : 1
                )
            }
            .shadow(color: .black.opacity(hovered || active ? 0.18 : 0.08), radius: hovered ? 14 : 7, y: hovered ? 6 : 2)
            .scaleEffect(hovered && !active ? 1.015 : 1)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.15)) {
                hoveredId = inside ? preset.id : (hoveredId == preset.id ? nil : hoveredId)
            }
        }
        .accessibilityLabel("\(preset.name) theme\(active ? ", active" : "")")
    }

    private func swatch(_ color: Color) -> some View {
        Circle()
            .fill(color)
            .frame(width: 16, height: 16)
            .overlay(Circle().stroke(Theme.bgCard, lineWidth: 1.5))
            .overlay(Circle().stroke(Theme.borderListRows, lineWidth: 0.5))
    }

    private func resetToDefault() {
        apply(ThemePresets.grizzy)
    }

    private func apply(_ preset: ThemePreset) {
        if preset.id == ThemePresets.dark.id {
            themeManager.applyAppearanceMode(.dark)
        } else if preset.id == ThemePresets.light.id {
            themeManager.applyAppearanceMode(.light)
        } else if preset.isSystem {
            themeManager.applySystemAppearance()
        } else {
            themeManager.applyPreset(preset)
        }
        var config = store.appConfig
        themeManager.snapshot(for: &config)
        store.saveAppConfig(config)
    }
}

private struct ThemePreviewMockup: View {
    let palette: GrizzyThemePalette

    var body: some View {
        VStack(spacing: 0) {
            // Title bar
            HStack(spacing: 4) {
                ForEach([Color(red: 1, green: 0.37, blue: 0.34), Color(red: 1, green: 0.74, blue: 0.18), Color(red: 0.16, green: 0.79, blue: 0.25)], id: \.self) { c in
                    Circle().fill(c).frame(width: 6, height: 6)
                }
                Spacer()
            }
            .padding(.horizontal, 10)
            .frame(height: 20)
            .background(palette.bgSidebar)

            HStack(spacing: 0) {
                // Sidebar
                VStack(alignment: .leading, spacing: 7) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(palette.bgSelectedRow)
                        .frame(height: 10)
                    line(palette.textPrimary.opacity(0.35), 30)
                    line(palette.textPrimary.opacity(0.22), 36)
                    line(palette.textPrimary.opacity(0.22), 26)
                    Spacer(minLength: 0)
                }
                .padding(10)
                .frame(width: 64)
                .frame(maxHeight: .infinity, alignment: .top)
                .background(palette.bgSidebar)

                // Chat
                VStack(spacing: 7) {
                    HStack {
                        Spacer()
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(palette.orange)
                            .frame(width: 70, height: 16)
                    }
                    HStack(alignment: .top, spacing: 6) {
                        Circle().fill(palette.green).frame(width: 10, height: 10)
                        VStack(alignment: .leading, spacing: 4) {
                            line(palette.textPrimary.opacity(0.7), 88)
                            line(palette.textPrimary.opacity(0.4), 64)
                        }
                        .padding(7)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(palette.bgBubble))
                        Spacer(minLength: 0)
                    }
                    Spacer(minLength: 0)
                    HStack(spacing: 6) {
                        line(palette.textPrimary.opacity(0.3), 50)
                        Spacer()
                        Circle().fill(palette.orange).frame(width: 10, height: 10)
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 20)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(palette.bgCard))
                }
                .padding(10)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(palette.bgMain)
            }
        }
    }

    private func line(_ color: Color, _ width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 2, style: .continuous)
            .fill(color)
            .frame(width: width, height: 4)
    }
}

private enum ThemeGalleryFilter: String, CaseIterable, Identifiable {
    case all
    case builtIn
    case grizzy

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "All"
        case .builtIn: return "Built-in"
        case .grizzy: return "Grizzy"
        }
    }
}
