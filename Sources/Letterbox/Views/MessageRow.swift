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
                                picture: fromCompany && message.author?.image == nil ? config.theme.logo : nil,
                                seed: fromCompany ? nil : message.author?.seed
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
            if let review = message.review, let url = review.storeURL {
                ReviewCard(message: message, review: review, url: url, config: config, store: store)
            } else if !message.text.isEmpty {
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

/// The team asking them to review the app: the app's icon and name, the
/// team's words and a button to the app's page in the store. Tapping it only
/// opens the store page; whether to review is up to them.
struct ReviewCard: View {
    let message: ChatMessage
    let review: ReviewRequest
    let url: URL
    let config: ChatConfig
    let store: ChatStore
    @Environment(\.openURL) private var openURL

    private var onApple: Bool { review.platform == "ios" }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                icon
                    .frame(width: 46, height: 46)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
                VStack(alignment: .leading, spacing: 2) {
                    Text(HostApp.name ?? config.company)
                        .font(.chat(.subheadline).weight(.semibold))
                        .lineLimit(1)
                    Text(onApple ? "App Store" : "Google Play")
                        .font(.chat(.caption))
                        .foregroundStyle(.secondary)
                }
            }
            if !message.text.isEmpty {
                Text(Format.linked(message.text))
                    .font(.chat(.body))
                    .tint(config.brand)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button {
                Haptics.select()
                Task { await store.reviewOpened(message.id) }
                openURL(url)
            } label: {
                Label(store.s(onApple ? "rateOnAppStore" : "rateOnGooglePlay"), systemImage: "star.fill")
                    .font(.chat(.subheadline).weight(.semibold))
                    .foregroundStyle(config.onBrand)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(config.brand, in: Capsule())
            }
            .buttonStyle(PressableStyle())
        }
        .foregroundStyle(config.receivedText)
        .padding(14)
        .frame(maxWidth: 280, alignment: .leading)
        .background(config.received, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.leading, BubbleShape.tailRoom)
        .contextMenu {
            if !message.text.isEmpty {
                Button {
                    UIPasteboard.general.string = message.text
                } label: {
                    Label(store.s("copy"), systemImage: "doc.on.doc")
                }
            }
        }
    }

    @ViewBuilder
    private var icon: some View {
        if let image = HostApp.icon {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            AvatarView(name: config.company, image: config.logo, picture: config.theme.logo, size: 46)
        }
    }
}

/// The app the chat is in: its name and icon, for the review card.
@MainActor
enum HostApp {
    static let name: String? = {
        let info = Bundle.main.infoDictionary
        let name = (info?["CFBundleDisplayName"] as? String) ?? (info?["CFBundleName"] as? String)
        return name?.isEmpty == false ? name : nil
    }()

    static let icon: UIImage? = {
        guard let icons = Bundle.main.infoDictionary?["CFBundleIcons"] as? [String: Any],
              let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
              let files = primary["CFBundleIconFiles"] as? [String],
              let file = files.last else { return nil }
        return UIImage(named: file)
    }()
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
