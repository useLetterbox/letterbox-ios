import SwiftUI

/// The chat's home screen, what opens from the app's own Help button: the
/// company in its color with the team's faces and a hello, a card to start a
/// chat, and their recent chats. Rounded and layered like an iOS screen.
struct HomeView: View {
    @ObservedObject var store: ChatStore
    let config: ChatConfig
    let onClose: (() -> Void)?
    @Environment(\.colorScheme) private var scheme

    /// Recent chats shown here; the rest are behind "See all".
    private static let shown = 3

    private var recent: [ConversationSummary] {
        store.conversations.sorted { $0.lastActivityAt > $1.lastActivityAt }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                hero
                VStack(spacing: 24) {
                    NewChatCard(store: store, config: config)
                        .padding(.top, -44)
                    if !recent.isEmpty {
                        recentChats
                            .transition(.opacity)
                    } else if !store.synced {
                        ProgressView().padding(.top, 8)
                    }
                    poweredBy
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 28)
                .animation(.easeOut(duration: 0.25), value: recent.isEmpty)
            }
        }
        .background(config.background ?? Color(.systemGroupedBackground))
        .toolbar(.hidden, for: .navigationBar)
    }

    // MARK: The top

    private var hero: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                BrandMark(config: config, size: 44)
                Spacer(minLength: 8)
                if !config.team.isEmpty {
                    TeamAvatars(config: config, size: 34, ring: config.brand, limit: 3)
                }
                if let onClose {
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(config.onBrand)
                            .frame(width: 34, height: 34)
                            .background(config.onBrand.opacity(0.16), in: Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel(store.s("closeChat"))
                }
            }
            Text(title)
                .font(.system(size: 32, weight: .bold, design: .default))
                .foregroundStyle(config.onBrand)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 30)
            if !config.tagline.isEmpty {
                Text(config.tagline)
                    .font(.chat(.body))
                    .foregroundStyle(config.onBrand.opacity(0.82))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 30)
        .padding(.bottom, 72)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HeroBackground(color: config.brand))
    }

    private var title: String {
        let heading = config.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return heading.isEmpty ? store.s("howCanWeHelp") : heading
    }

    // MARK: Recent chats

    private var recentChats: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(store.s("yourConversations"))
                .font(.chat(.headline))
                .padding(.leading, 4)
            VStack(spacing: 0) {
                let rows = Array(recent.prefix(Self.shown))
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, conversation in
                    Button {
                        Haptics.select()
                        store.pick(conversation.id)
                    } label: {
                        HStack(spacing: 10) {
                            ConversationRow(conversation: conversation, config: config, store: store)
                            Chevron()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(RowButtonStyle())
                    if index < rows.count - 1 || recent.count > Self.shown {
                        Divider().padding(.leading, 68)
                    }
                }
                if recent.count > Self.shown {
                    Button {
                        Haptics.select()
                        store.path.append(.chats)
                    } label: {
                        HStack {
                            Text(store.s("seeAll").replacingOccurrences(of: "{count}", with: "\(recent.count)"))
                                .font(.chat(.body).weight(.medium))
                                .foregroundStyle(config.brand)
                            Spacer()
                            Chevron()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(RowButtonStyle())
                }
            }
            .background(Card.fill, in: Card.shape)
            .clipShape(Card.shape)
            .shadow(color: .black.opacity(scheme == .dark ? 0 : 0.05), radius: 12, y: 4)
        }
    }

    @ViewBuilder
    private var poweredBy: some View {
        if config.branded {
            Text("Powered by Letterbox")
                .font(.chat(.caption2))
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity)
        }
    }
}

/// "Send us a message", with how soon the team replies: the home screen's
/// main card, over the bottom of the colored top.
struct NewChatCard: View {
    @ObservedObject var store: ChatStore
    let config: ChatConfig
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let teamIn = config.teamIn()
        Button {
            Haptics.select()
            store.path.append(.newChat)
        } label: {
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(store.s("sendUsAMessage"))
                        .font(.chat(.headline))
                        .foregroundStyle(.primary)
                    HStack(spacing: 6) {
                        Circle()
                            .fill(teamIn ? ChatColors.online : Color(.tertiaryLabel))
                            .frame(width: 7, height: 7)
                        Text(teamIn ? config.replyTimeText : store.s("awayNow"))
                            .font(.chat(.subheadline))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    if !teamIn, !config.awayMessage.isEmpty {
                        Text(config.awayMessage)
                            .font(.chat(.footnote))
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: "paperplane.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(config.onBrand)
                    .frame(width: 46, height: 46)
                    .background(config.brand, in: Circle())
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Card.fill, in: Card.shape)
            .shadow(color: .black.opacity(scheme == .dark ? 0 : 0.10), radius: 22, y: 10)
        }
        .buttonStyle(PressableStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// The home screen's top: the brand's color, lit softly from one corner,
/// with rounded bottom corners. It stretches when pulled down.
struct HeroBackground: View {
    let color: Color

    var body: some View {
        GeometryReader { geo in
            let pull = max(0, geo.frame(in: .global).minY)
            ZStack {
                color
                LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0)], startPoint: .topLeading, endPoint: .center)
                LinearGradient(colors: [.black.opacity(0), .black.opacity(0.10)], startPoint: .center, endPoint: .bottom)
            }
            .clipShape(BottomRounded(radius: 30))
            .frame(height: geo.size.height + pull)
            .offset(y: -pull)
        }
        .ignoresSafeArea(edges: .top)
    }
}

/// A rectangle with its bottom corners rounded.
struct BottomRounded: Shape {
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let r = min(radius, rect.height / 2, rect.width / 2)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        p.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.maxX - r, y: rect.maxY), radius: r)
        p.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        p.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.maxY - r), radius: r)
        p.closeSubpath()
        return p
    }
}

/// The white (or dark grey) rounded cards on the home screen.
enum Card {
    static let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
    static let fill = Color(.secondarySystemGroupedBackground)
}

/// A row that darkens under the finger, like a list row.
struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.primary)
            .background(configuration.isPressed ? Color(.systemFill) : Color.clear)
    }
}

struct Chevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.tertiary)
    }
}

/// The company's mark on its color: the logo shaped like an app icon, else
/// its initial on a lighter rounded square.
struct BrandMark: View {
    let config: ChatConfig
    var size: CGFloat = 44

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: size * 0.27, style: .continuous) }

    var body: some View {
        Group {
            if let picture = config.theme.logo {
                Image(uiImage: picture).resizable().scaledToFill()
            } else if let logo = config.logo, let url = URL(string: logo) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        config.onBrand.opacity(0.16)
                    }
                }
            } else {
                Text(String(config.company.first ?? "?").uppercased())
                    .font(.system(size: size * 0.44, weight: .bold, design: .rounded))
                    .foregroundStyle(config.onBrand)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(config.onBrand.opacity(0.16))
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay(shape.stroke(config.onBrand.opacity(0.18), lineWidth: 0.5))
        .accessibilityHidden(true)
    }
}

/// All their chats, from "See all" on the home screen: a plain grouped list
/// with a button to start a new one.
struct ChatsListView: View {
    @ObservedObject var store: ChatStore
    let config: ChatConfig
    let onClose: (() -> Void)?

    var body: some View {
        List {
            Section {
                ForEach(store.conversations.sorted { $0.lastActivityAt > $1.lastActivityAt }) { conversation in
                    Button {
                        store.pick(conversation.id)
                    } label: {
                        HStack(spacing: 8) {
                            ConversationRow(conversation: conversation, config: config, store: store)
                            Chevron()
                        }
                    }
                    .foregroundStyle(.primary)
                }
            }
        }
        .listStyle(.insetGrouped)
        .themedBackground(config.background)
        .navigationTitle(store.s("yourConversations"))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await store.refresh() }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Haptics.select()
                    store.path.append(.newChat)
                } label: {
                    Image(systemName: "square.and.pencil")
                }
                .accessibilityLabel(store.s("newConversation"))
            }
            if let onClose {
                ToolbarItem(placement: .primaryAction) {
                    CloseButton(label: store.s("closeChat"), action: onClose)
                }
            }
        }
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
                seed: fromCompany ? nil : author?.seed,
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
                        .multilineTextAlignment(.leading)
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
