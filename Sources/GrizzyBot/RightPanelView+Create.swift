import AppKit
import GrizzyBotCore
import SwiftUI
import UniformTypeIdentifiers

extension RightPanelView {
    var createPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("New bot")
                    .font(.system(size: 13.5))
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                closeButton
            }

            GrizzyField(label: "Name", placeholder: "Name this bot", text: $createName)
                .padding(.top, 24)

            Text("Start from")
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)
                .padding(.top, 16)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(BotTemplates.all) { template in
                    Button {
                        createName = template.name
                        createTitle = template.title
                        createDescription = template.blurb
                        _ = store.createBot(from: template, name: template.name)
                        createName = ""
                        createTitle = ""
                        createDescription = ""
                        store.openPanel(nil)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(template.name)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(Theme.textBright)
                            Text(template.blurb)
                                .font(.system(size: 12.5))
                                .foregroundStyle(Theme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(Theme.bgCard)
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }

            GrizzyField(label: "Title", placeholder: "Describe what this bot does", text: $createTitle)
                .padding(.top, 12)
            GrizzyField(
                label: "Description",
                placeholder: "What this bot is for",
                text: $createDescription,
                axis: .vertical,
                lineLimit: 4...8
            )
            .padding(.top, 12)

            Button {
                let name = createName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return }
                _ = store.createBot(
                    name: name,
                    title: createTitle,
                    description: createDescription,
                    instructions: createDescription,
                    enabledSkills: BotTemplates.standard.skillIds,
                    enabledTools: store.toolIds(for: BotTemplates.standard)
                )
                createName = ""
                createTitle = ""
                createDescription = ""
                store.openPanel(nil)
            } label: {
                Text("Create")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textCream)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Theme.bgCream)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .opacity(createName.trimmingCharacters(in: .whitespaces).isEmpty ? 0.45 : 1)
            }
            .buttonStyle(.plain)
            .disabled(createName.trimmingCharacters(in: .whitespaces).isEmpty)
            .padding(.top, 16)
        }
    }

    // MARK: - Settings

    func avatarControls(_ bot: Bot) -> some View {
        VStack(spacing: 10) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(36), spacing: 4), count: 8), spacing: 4) {
                ForEach(BotCritter.all, id: \.self) { number in
                    let selected = bot.avatarImageRev == nil
                        && BotCritter.resolve(bot.avatarCritter, botId: bot.id) == number
                    Button {
                        store.clearAvatarImage(botId: bot.id)
                        store.setAvatarCritter(botId: bot.id, critter: number)
                    } label: {
                        CritterView(number: number)
                            .frame(width: 30, height: 30)
                            .padding(3)
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .stroke(selected ? Color(hex: bot.color) : .clear, lineWidth: 2))
                    }
                    .buttonStyle(.plain)
                    .help("Critter \(number)")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            HStack(spacing: 14) {
                Button("Upload picture…") { pickAvatarImage(for: bot) }
                if bot.avatarImageRev != nil {
                    Button("Remove") { store.clearAvatarImage(botId: bot.id) }
                }
            }
            .buttonStyle(.plain)
            .font(.system(size: 12))
            .foregroundStyle(Theme.textMuted)
        }
        .frame(maxWidth: .infinity)
    }

    func pickAvatarImage(for bot: Bot) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.message = "Choose a picture for \(bot.name)"
        guard panel.runModal() == .OK, let url = panel.url,
              let png = AvatarImageCache.normalizedPNG(from: url)
        else { return }
        store.setAvatarImage(botId: bot.id, png: png)
    }
}
