import PhotosUI
import SwiftUI

/// One chat: its messages, and what they can do next (write, choose
/// whether the AI may answer, talk to a person, rate the chat).
struct ThreadView: View {
    @ObservedObject var store: ChatStore
    let config: ChatConfig
    let route: Route
    /// The chat's first screen (their chat opens straight here).
    var root = false
    var onClose: (() -> Void)? = nil

    @State private var startedId: String?
    @State private var text = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var photo: Data?
    @State private var form = PreChatValues()
    @State private var formError: String?
    @State private var reporting: ChatMessage?
    @State private var viewing: URL?
    @State private var confirmEnd = false
    /// Messages animate in only after the first load, not all at once.
    @State private var animate = false
    @FocusState private var composerFocused: Bool

    /// A new time stamp after this long without messages, like Messages.
    private static let stampGap: Double = 15 * 60 * 1000

    private var routeId: String? {
        if case .conversation(let id) = route { return id }
        return nil
    }

    private var conversationId: String? { routeId ?? startedId }
    private var thread: ThreadPayload? {
        guard let thread = store.thread, thread.conversation.id == conversationId else { return nil }
        return thread
    }
    private var messages: [ChatMessage] { thread?.messages ?? [] }
    private var closed: Bool { thread?.conversation.closed ?? false }

    /// Asked once, before the AI reads anything they write.
    private var needsConsent: Bool {
        config.ai && store.visitor != nil && store.visitor?.aiConsent == nil && conversationId == nil
    }

    /// Earlier chats to look back at, from the first screen.
    private var hasOtherChats: Bool {
        root && store.conversations.contains { $0.id != conversationId }
    }

    private var changeKey: String {
        "\(messages.count)-\(store.pending.count)-\(thread?.agentTyping != nil)-\(closed)"
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ThreadIntro(config: config, store: store)
                    if let greeting = config.greeting, !greeting.isEmpty {
                        GreetingRow(text: greeting, config: config)
                    }
                    ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                        if stamped(index) {
                            SystemNote(Format.stamp(message.createdAt, locale: config.locale, today: store.s("today"), yesterday: store.s("yesterday")))
                        }
                        MessageRow(
                            message: message,
                            config: config,
                            store: store,
                            run: run(index),
                            status: status(for: message),
                            showChoices: message.id == messages.last?.id && !closed,
                            showAiNote: message.id == lastAnswerId,
                            onReport: { reporting = message },
                            onChoice: { choice in
                                Haptics.send()
                                Task { await store.send(text: choice, image: nil) }
                            },
                            onOpen: { viewing = $0 }
                        )
                        .id(message.id)
                        .transition(message.fromTeam ? .move(edge: .bottom).combined(with: .opacity) : .identity)
                    }
                    ForEach(Array(store.pending.enumerated()), id: \.element.id) { index, item in
                        PendingRow(
                            item: item,
                            config: config,
                            store: store,
                            first: index == 0 && (messages.last?.fromTeam ?? true),
                            last: index == store.pending.count - 1
                        )
                        .id(item.id)
                        .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .identity))
                    }
                    if let typing = thread?.agentTyping {
                        HStack(alignment: .bottom, spacing: 6) {
                            AvatarView(name: typing.name, image: typing.image)
                            TypingBubble(
                                label: store.s("isTyping").replacingOccurrences(of: "{name}", with: typing.name),
                                fill: config.received,
                                dots: config.receivedText,
                                tail: config.tails
                            )
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .padding(.top, 10)
                        .id("typing")
                        .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .bottomLeading)))
                    }
                    inlineCards
                    Color.clear.frame(height: 12).id("bottom")
                }
                .padding(.top, 8)
                .animation(animate ? .spring(response: 0.38, dampingFraction: 0.86) : nil, value: changeKey)
            }
            .scrollDismissesKeyboard(.interactively)
            .bottomBar { bottom }
            .onChange(of: changeKey) { _ in
                withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .onChange(of: composerFocused) { focused in
                guard focused else { return }
                Task {
                    try? await Task.sleep(nanoseconds: 350_000_000)
                    withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("bottom", anchor: .bottom) }
                }
            }
            .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
            .onChange(of: thread?.conversation.id) { _ in
                proxy.scrollTo("bottom", anchor: .bottom)
                startAnimating()
            }
        }
        .background(config.background ?? Color(.systemBackground))
        .navigationTitle(config.company)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { header }
            if hasOtherChats {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        Haptics.select()
                        store.path.append(.chats)
                    } label: {
                        Image(systemName: "bubble.left.and.bubble.right")
                    }
                    .accessibilityLabel(store.s("yourConversations"))
                }
            }
            if thread != nil && !closed {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button(role: .destructive) { confirmEnd = true } label: {
                            Label(store.s("endChat"), systemImage: "xmark.circle")
                        }
                    } label: {
                        Image(systemName: ToolbarSymbol.more)
                    }
                }
            }
            if let onClose {
                ToolbarItem(placement: .primaryAction) {
                    CloseButton(label: store.s("closeChat"), action: onClose)
                }
            }
        }
        .confirmationDialog(store.s("endChatConfirm"), isPresented: $confirmEnd, titleVisibility: .visible) {
            Button(store.s("endChat"), role: .destructive) { Task { await store.end() } }
            Button(store.s("keepIt"), role: .cancel) {}
        }
        .sheet(item: $reporting) { message in
            ReportSheet(store: store, config: config) { reason in
                Task { await store.report(message.id, reason: reason) }
            }
        }
        .sheet(item: Binding(get: { viewing.map(ViewedImage.init) }, set: { viewing = $0?.url })) { image in
            ImageViewer(url: image.url, close: store.s("closeChat"))
        }
        .onAppear {
            store.openConversation(conversationId)
            if conversationId == nil { animate = true } else { startAnimating() }
        }
        .onChange(of: photoItem) { item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) { photo = Photo.jpeg(data) }
                photoItem = nil
            }
        }
    }

    private func startAnimating() {
        guard !animate else { return }
        Task {
            try? await Task.sleep(nanoseconds: 400_000_000)
            animate = true
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            TeamAvatars(config: config, size: 28, ring: Color(.systemBackground))
            VStack(alignment: .leading, spacing: 0) {
                Text(config.company)
                    .font(.chat(.subheadline).weight(.semibold))
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Circle()
                        .fill(config.teamIn() ? ChatColors.online : Color(.tertiaryLabel))
                        .frame(width: 6, height: 6)
                    Text(config.teamIn() ? config.replyTimeText : store.s("awayNow"))
                        .font(.chat(.caption2))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .barPill()
        .accessibilityElement(children: .combine)
    }

    // MARK: Cards in the chat

    @ViewBuilder
    private var inlineCards: some View {
        if conversationId == nil, !needsConsent, config.preChat.enabled, let visitor = store.visitor,
           !PreChatForm.fields(config.preChat, visitor: visitor).isEmpty {
            PreChatForm(preChat: config.preChat, visitor: visitor, store: store, values: $form)
                .padding(.horizontal, 16)
                .padding(.top, 16)
        }
        if let thread, closed {
            SystemNote(store.s("chatEnded"))
                .padding(.top, 6)
            if config.rating {
                if thread.conversation.rating == nil {
                    RatingCard(store: store, config: config)
                        .padding(.horizontal, 16)
                        .padding(.top, 10)
                        .transition(.opacity)
                } else {
                    SystemNote(store.s("thanksForRating"))
                }
            }
        }
        if showNotifyCard {
            NotifyCard(store: store, config: config)
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .transition(.opacity)
        }
    }

    private var showNotifyCard: Bool {
        store.options.askForNotifications && store.notificationStatus == .notDetermined
            && messages.contains { !$0.fromTeam } && !closed
    }

    // MARK: Bottom

    @ViewBuilder
    private var bottom: some View {
        if needsConsent {
            ConsentCard(store: store, config: config)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
        } else {
            VStack(spacing: 10) {
                if let thread, thread.conversation.botActive, !closed {
                    Button {
                        Haptics.select()
                        Task { await store.handoff() }
                    } label: {
                        Label(store.s("talkToPerson"), systemImage: "person.fill")
                            .font(.chat(.subheadline).weight(.semibold))
                    }
                    .secondaryButton()
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }
                if let error = formError ?? store.sendError {
                    Label(error, systemImage: "exclamationmark.circle.fill")
                        .font(.chat(.footnote))
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 6)
                }
                composer
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 8)
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: thread?.conversation.botActive)
        }
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if config.attachments {
                PhotosPicker(selection: $photoItem, matching: .images, photoLibrary: .shared()) {
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(.primary)
                        .frame(width: 40, height: 40)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassBackground(Circle(), interactive: true)
                .accessibilityLabel(store.s("addPhoto"))
            }
            VStack(alignment: .leading, spacing: 0) {
                if let photo, let image = UIImage(data: photo) {
                    ZStack(alignment: .topTrailing) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 72, height: 72)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        Button {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { self.photo = nil }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 20))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, .black.opacity(0.55))
                        }
                        .padding(4)
                        .accessibilityLabel(store.s("delete"))
                    }
                    .padding(.top, 8)
                    .padding(.leading, 8)
                    .transition(.scale(scale: 0.6, anchor: .bottomLeading).combined(with: .opacity))
                }
                HStack(alignment: .bottom, spacing: 4) {
                    TextField(placeholder, text: $text, axis: .vertical)
                        .font(.chat(.body))
                        .lineLimit(1...6)
                        .focused($composerFocused)
                        .padding(.leading, 16)
                        .padding(.trailing, canSend ? 0 : 16)
                        .padding(.vertical, 10)
                        .frame(minHeight: 40)
                        .onChange(of: text) { value in if !value.isEmpty { store.typing() } }
                    if canSend {
                        Button(action: send) {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(config.onBrand)
                                .frame(width: 30, height: 30)
                                .background(Circle().fill(config.brand))
                        }
                        .buttonStyle(PressableStyle())
                        .padding(5)
                        .accessibilityLabel(store.s("send"))
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                    }
                }
            }
            .composerField(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: canSend)
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: photo != nil)
        }
    }

    private var placeholder: String {
        if closed { return store.s("writeToReopen") }
        return conversationId == nil ? store.s("writeMessage") : store.s("writeReply")
    }

    private var canSend: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || photo != nil
    }

    private func send() {
        guard canSend else { return }
        var details: [String: Any]?
        if conversationId == nil, config.preChat.enabled, let visitor = store.visitor {
            switch form.details(config.preChat, visitor: visitor) {
            case .failure(let missing):
                formError = missing.message(store)
                return
            case .success(let value):
                details = value
            }
        }
        Haptics.send()
        formError = nil
        let message = text
        let image = photo
        text = ""
        photo = nil
        Task {
            if let id = await store.send(text: message, image: image, details: details), startedId == nil, routeId == nil {
                startedId = id
                // Next time the chat opens, this is the chat it opens at.
                if root { store.start = .conversation(id) }
            }
        }
    }

    // MARK: Helpers

    private var lastAnswerId: String? { messages.last { $0.answer }?.id }

    /// A time stamp above this message: the first, a new day, or after a pause.
    private func stamped(_ index: Int) -> Bool {
        guard index > 0 else { return true }
        let previous = messages[index - 1].createdAt, current = messages[index].createdAt
        return current - previous > Self.stampGap || !sameDay(previous, current)
    }

    private func sameAuthor(_ a: ChatMessage, _ b: ChatMessage) -> Bool {
        a.from == b.from && a.author == b.author && a.bot == b.bot
    }

    private func run(_ index: Int) -> RunPosition {
        let message = messages[index]
        let first = stamped(index) || !sameAuthor(messages[index - 1], message)
        let last: Bool
        if index + 1 < messages.count {
            last = stamped(index + 1) || !sameAuthor(message, messages[index + 1])
        } else {
            // Their messages still sending carry on the run.
            last = message.fromTeam || store.pending.isEmpty
        }
        return RunPosition(first: first, last: last)
    }

    private func status(for message: ChatMessage) -> String? {
        guard store.pending.isEmpty, !message.fromTeam, message.id == messages.last(where: { !$0.fromTeam })?.id else { return nil }
        return (thread?.teamReadAt ?? 0) >= message.createdAt ? store.s("seen") : store.s("sent")
    }

    private func sameDay(_ a: Double, _ b: Double) -> Bool {
        Calendar.current.isDate(Date(timeIntervalSince1970: a / 1000), inSameDayAs: Date(timeIntervalSince1970: b / 1000))
    }
}

private struct ViewedImage: Identifiable {
    let url: URL
    var id: URL { url }
}

/// The chat's welcome, as the team's first bubble.
/// Who they're writing to, at the top of the chat: the company's face, its
/// name and line, and how soon it replies.
struct ThreadIntro: View {
    let config: ChatConfig
    @ObservedObject var store: ChatStore

    var body: some View {
        VStack(spacing: 12) {
            Identity(config: config, size: 64, ring: config.background ?? Color(.systemBackground))
            VStack(spacing: 3) {
                Text(config.company)
                    .font(.chat(.title3).weight(.bold))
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
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 32)
        .padding(.top, 16)
        .padding(.bottom, 14)
    }
}

struct GreetingRow: View {
    let text: String
    let config: ChatConfig

    var body: some View {
        HStack(alignment: .bottom, spacing: 6) {
            AvatarView(name: config.company, image: config.logo, picture: config.theme.logo)
            BubbleText(
                text: Format.linked(text),
                fromTeam: true,
                tail: config.tails,
                fill: config.received,
                foreground: config.receivedText,
                linkTint: config.brand
            )
            Spacer(minLength: 52)
        }
        .padding(.horizontal, 10)
        .padding(.top, 10)
    }
}

/// Their message on its way, or one that didn't go.
struct PendingRow: View {
    let item: PendingMessage
    let config: ChatConfig
    @ObservedObject var store: ChatStore
    let first: Bool
    let last: Bool

    var body: some View {
        VStack(alignment: .trailing, spacing: 3) {
            HStack(alignment: .center, spacing: 8) {
                Spacer(minLength: 64)
                if item.failed {
                    Menu {
                        Button { Task { await store.retry(item) } } label: {
                            Label(store.s("tryAgain"), systemImage: "arrow.clockwise")
                        }
                        Button(role: .destructive) { store.discard(item) } label: {
                            Label(store.s("delete"), systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(.system(size: 22))
                            .foregroundStyle(.red)
                    }
                    .accessibilityLabel(store.s("notDelivered"))
                }
                VStack(alignment: .trailing, spacing: 3) {
                    if let data = item.image, let image = UIImage(data: data) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 224, height: 168)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .padding(.trailing, BubbleShape.tailRoom)
                    }
                    if !item.text.isEmpty {
                        BubbleText(
                            text: AttributedString(item.text),
                            fromTeam: false,
                            tail: last && config.tails,
                            fill: config.brand,
                            foreground: config.onBrand,
                            linkTint: config.onBrand
                        )
                    }
                }
                .opacity(item.failed ? 0.6 : 1)
            }
            if item.failed {
                Text(store.s("notDelivered"))
                    .font(.chat(.caption2).weight(.medium))
                    .foregroundStyle(.red)
                    .padding(.trailing, 4)
            } else if last {
                Text(store.s("sending"))
                    .font(.chat(.caption2).weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.trailing, 4)
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, first ? 10 : 2)
    }
}

/// A photo in the chat, full screen.
struct ImageViewer: View {
    let url: URL
    let close: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFit()
                } else {
                    ProgressView().tint(.white)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel(close)
                }
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: url)
                }
            }
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
    }
}
