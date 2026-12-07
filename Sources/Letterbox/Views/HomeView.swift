import SwiftUI

/// All their chats, from the button on the chat's first screen, built like
/// an iOS screen rather than a web page: who they're talking to, one button
/// to start a new chat, and their chats in a plain grouped list. The brand's
/// color is kept for what they can press.
struct HomeView: View {
    @ObservedObject var store: ChatStore
    let config: ChatConfig
    let onClose: (() -> Void)?

    var body: some View {
        List {
            Section {
                header
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 8, trailing: 4))
            }
            if !store.conversations.isEmpty {
                Section {
                    ForEach(store.conversations) { conversation in
                        Button {
                            store.pick(conversation.id)
                        } label: {
                            HStack(spacing: 8) {
                                ConversationRow(conversation: conversation, config: config, store: store)
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                } header: {
                    Text(store.s("yourConversations"))
                } footer: {
                    poweredBy
                }
            } else {
                Section {} footer: { poweredBy }
            }
        }
        .listStyle(.insetGrouped)
        .themedBackground(config.background)
        .navigationTitle(config.company)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await store.refresh() }
        .toolbar {
            // The header says who they're talking to; the bar stays clear.
            ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
            if let onClose {
                ToolbarItem(placement: .primaryAction) {
                    CloseButton(label: store.s("closeChat"), action: onClose)
                }
            }
        }
    }

    private var header: some View {
        VStack(spacing: 14) {
            Identity(config: config, size: 76)
            VStack(spacing: 4) {
                Text(config.company)
                    .font(.chat(.title2).weight(.bold))
                    .multilineTextAlignment(.center)
                if !config.tagline.isEmpty {
                    Text(config.tagline)
                        .font(.chat(.subheadline))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            StatusChip(config: config, store: store)
            Button {
                Haptics.select()
                store.path.append(.newChat)
            } label: {
                Label(store.s("sendUsAMessage"), systemImage: "square.and.pencil")
                    .font(.chat(.body).weight(.semibold))
                    .foregroundStyle(config.onBrand)
                    .frame(maxWidth: .infinity)
            }
            .filledButton()
            .controlSize(.large)
            .padding(.top, 4)
        }
        .padding(.top, 8)
    }

    @ViewBuilder
    private var poweredBy: some View {
        if config.branded {
            Text("Powered by Letterbox")
                .font(.chat(.caption2))
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity)
                .padding(.top, 12)
        }
    }
}

/// The company's face: its logo like an app icon, else the team's photos,
/// else its initial on the brand's color.
struct Identity: View {
    let config: ChatConfig
    var size: CGFloat = 76
    /// Around the team's photos: the background they sit on.
    var ring = Color(.systemGroupedBackground)

    var body: some View {
        Group {
            if let picture = config.theme.logo {
                icon { Image(uiImage: picture).resizable().scaledToFill() }
            } else if let logo = config.logo, let url = URL(string: logo) {
                icon {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill()
                        } else {
                            Color(.secondarySystemGroupedBackground)
                        }
                    }
                }
            } else if !config.team.isEmpty {
                TeamAvatars(config: config, size: size * 0.72, ring: ring)
            } else {
                Text(String(config.company.first ?? "?").uppercased())
                    .font(.system(size: size * 0.42, weight: .semibold, design: .rounded))
                    .foregroundStyle(config.onBrand)
                    .frame(width: size, height: size)
                    .background(config.brand, in: Circle())
            }
        }
        .accessibilityHidden(true)
    }

    /// The logo shaped like an app icon.
    private func icon<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
        return content()
            .frame(width: size, height: size)
            .clipShape(shape)
            .overlay(shape.stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
    }
}

/// "● Typically replies in a few minutes" or "● We're away right now".
struct StatusChip: View {
    let config: ChatConfig
    @ObservedObject var store: ChatStore

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(config.teamIn() ? ChatColors.online : Color(.tertiaryLabel))
                .frame(width: 7, height: 7)
            Text(config.teamIn() ? config.replyTimeText : store.s("awayNow"))
                .font(.chat(.footnote).weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(.tertiarySystemFill), in: Capsule())
        .accessibilityElement(children: .combine)
    }
}

/// Closes the chat: a plain symbol on iOS 26's glass, the system's grey
/// circled one before that.
struct CloseButton: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if #available(iOS 26.0, *) {
                Image(systemName: "xmark")
            } else {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 26))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityLabel(label)
    }
}

struct ConversationRow: View {
    let conversation: ConversationSummary
    let config: ChatConfig
    @ObservedObject var store: ChatStore

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            AvatarView(
                name: author?.name ?? config.company,
                image: author?.image ?? (fromCompany ? config.logo : nil),
                picture: fromCompany && author?.image == nil ? config.theme.logo : nil,
                size: 40
            )
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(conversation.preview?.author?.name ?? config.company)
                        .font(.chat(.body).weight(conversation.unread > 0 ? .bold : .semibold))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(Format.short(conversation.lastActivityAt, locale: config.locale, yesterday: store.s("yesterday")))
                        .font(.chat(.footnote))
                        .foregroundStyle(conversation.unread > 0 ? config.brand : .secondary)
                }
                HStack(alignment: .top, spacing: 8) {
                    Text(preview)
                        .font(.chat(.subheadline))
                        .foregroundStyle(conversation.unread > 0 ? .primary : .secondary)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                    if conversation.unread > 0 {
                        Text("\(conversation.unread)")
                            .font(.chat(.caption2).weight(.bold))
                            .foregroundStyle(config.onBrand)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(config.brand, in: Capsule())
                    } else if conversation.status == "closed" {
                        Text(store.s("ended"))
                            .font(.chat(.caption))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var author: Author? { conversation.preview?.author }

    /// The last word was the company's own (no teammate's name on it).
    private var fromCompany: Bool { author == nil || author?.name == config.company }

    private var preview: String {
        guard let preview = conversation.preview else { return "" }
        let text = preview.text.isEmpty ? store.s("sentAFile") : preview.text
        return preview.fromTeam ? text : "\(store.s("you")): \(text)"
    }
}
