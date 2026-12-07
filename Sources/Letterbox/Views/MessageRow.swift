import SwiftUI

/// Where a message sits in a run of messages from the same person.
struct RunPosition {
    /// The first of the run: the author's name goes above it.
    var first: Bool
    /// The last of the run: it gets the tail and the avatar.
    var last: Bool
}

/// A message in the chat, laid out like Messages: theirs on the right in the
/// brand's color, the team's on the left with who wrote it. AI answers say
/// so, can be reported, and note that AI can make mistakes.
struct MessageRow: View {
    let message: ChatMessage
    let config: ChatConfig
    @ObservedObject var store: ChatStore
    let run: RunPosition
    let status: String?
    let showChoices: Bool
    let showAiNote: Bool
    let onReport: () -> Void
    let onChoice: (String) -> Void
    let onOpen: (URL) -> Void

    /// The avatar's width and the gap after it, so names and notes line up
    /// with the bubbles' text.
    private static let avatarSlot: CGFloat = 28 + 6
    private static let textInset = avatarSlot + BubbleShape.tailRoom + 12

    var body: some View {
        VStack(alignment: message.fromTeam ? .leading : .trailing, spacing: 3) {
            if message.fromTeam && run.first {
                author
            }
            if message.fromTeam {
                HStack(alignment: .bottom, spacing: 6) {
                    Group {
                        if run.last {
                            AvatarView(
                                name: authorName,
                                image: message.author?.image ?? (fromCompany ? config.logo : nil),
                                picture: fromCompany && message.author?.image == nil ? config.theme.logo : nil
                            )
                        } else {
                            Color.clear
                        }
                    }
                    .frame(width: 28, height: 28)
                    content
                    Spacer(minLength: 52)
                }
            } else {
                HStack(alignment: .bottom) {
                    Spacer(minLength: 64)
                    content
                }
            }
            if showChoices && !message.choices.isEmpty {
                choices
            }
            if let status {
                Text(status)
                    .font(.chat(.caption2).weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.trailing, 4)
                    .transition(.opacity)
            }
            if message.answer && (showAiNote || message.reported) {
                aiNote
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, run.first ? 10 : 2)
    }

    /// Sent as the company (the AI, or no teammate's name on it): its logo.
    private var fromCompany: Bool {
        message.bot || message.author == nil || message.author?.name == config.company
    }

    private var authorName: String {
        message.bot ? store.s("aiAssistant") : (message.author?.name ?? config.company)
    }

    private var author: some View {
        HStack(spacing: 6) {
            Text(authorName)
                .font(.chat(.caption).weight(.medium))
                .foregroundStyle(.secondary)
            if message.bot {
                Text(store.s("aiLabel"))
                    .font(.chat(.caption2).weight(.bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .foregroundStyle(config.brand)
                    .background(config.brand.opacity(0.13), in: Capsule())
            }
        }
        .padding(.leading, Self.textInset)
        .padding(.bottom, 1)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var content: some View {
        VStack(alignment: message.fromTeam ? .leading : .trailing, spacing: 3) {
            ForEach(message.files) { file in
                FileView(file: file, fromTeam: message.fromTeam, config: config, onOpen: onOpen)
            }
            if !message.text.isEmpty {
                BubbleText(
                    text: Format.linked(message.text),
                    fromTeam: message.fromTeam,
                    tail: run.last && config.tails,
                    fill: message.fromTeam ? config.received : config.brand,
                    foreground: message.fromTeam ? config.receivedText : config.onBrand,
                    linkTint: message.fromTeam ? config.brand : config.onBrand
                )
                .contextMenu {
                    Button {
                        UIPasteboard.general.string = message.text
                    } label: {
                        Label(store.s("copy"), systemImage: "doc.on.doc")
                    }
                    if message.answer && !message.reported {
                        Button(role: .destructive, action: onReport) {
                            Label(store.s("reportAnswer"), systemImage: "flag")
                        }
                    }
                }
            }
        }
    }

    private var choices: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(message.choices, id: \.self) { choice in
                    Button(choice) { onChoice(choice) }
                        .font(.chat(.subheadline).weight(.medium))
                        .tintedButton()
                }
            }
            .padding(.leading, Self.avatarSlot + BubbleShape.tailRoom)
            .padding(.vertical, 4)
            .padding(.trailing, 10)
        }
        .padding(.top, 4)
    }

    private var aiNote: some View {
        HStack(spacing: 4) {
            if message.reported {
                Image(systemName: "checkmark.circle.fill")
                Text(store.s("reported"))
            } else {
                Text(store.s("aiMayBeWrong"))
                Button(store.s("reportAnswer"), action: onReport)
                    .fontWeight(.semibold)
                    .foregroundStyle(config.brand)
            }
        }
        .font(.chat(.caption2))
        .foregroundStyle(.secondary)
        .padding(.leading, Self.textInset)
        .padding(.top, 2)
    }
}

/// A photo or file in a message.
struct FileView: View {
    let file: ChatFile
    let fromTeam: Bool
    let config: ChatConfig
    let onOpen: (URL) -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        if let link = file.url, let url = URL(string: link) {
            if file.isImage {
                Button { onOpen(url) } label: {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill()
                        } else {
                            ZStack {
                                config.received
                                ProgressView()
                            }
                        }
                    }
                    .frame(width: 224, height: 168)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .padding(fromTeam ? .leading : .trailing, BubbleShape.tailRoom)
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel(file.name)
            } else {
                Button { openURL(url) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "doc.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(config.brand)
                            .frame(width: 34, height: 34)
                            .background(config.brand.opacity(0.13), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        Text(file.name)
                            .font(.chat(.subheadline).weight(.medium))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Image(systemName: "arrow.down.circle")
                            .foregroundStyle(.secondary)
                    }
                    .padding(8)
                    .padding(.trailing, 4)
                    .foregroundStyle(config.receivedText)
                    .background(config.received, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .padding(fromTeam ? .leading : .trailing, BubbleShape.tailRoom)
                }
                .buttonStyle(PressableStyle())
            }
        }
    }
}
