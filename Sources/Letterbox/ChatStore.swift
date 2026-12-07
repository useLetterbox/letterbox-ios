import Foundation
import SwiftUI
import UIKit
import UserNotifications

enum Route: Hashable {
    case newChat
    case conversation(String)
    /// All their chats (the earlier ones too).
    case chats
}

/// A message on its way, shown until the chat has it.
struct PendingMessage: Identifiable, Hashable {
    let id = UUID()
    let text: String
    let image: Data?
    var failed = false
}

/// The chat's state: the session, the person's chats and the open one,
/// kept fresh by polling while the chat is on screen.
@MainActor
final class ChatStore: ObservableObject {
    static let pollInterval: UInt64 = 3_000_000_000
    static let beatInterval: TimeInterval = 10

    let appKey: String
    let options: Letterbox.Options
    let api: APIClient
    private let defaults: UserDefaults

    @Published var config: ChatConfig?
    /// The app's own look, laid over the one from Settings.
    @Published var theme: LetterboxTheme {
        didSet {
            ChatFont.name = theme.fontName
            config?.theme = theme
        }
    }
    @Published var loadError: String?
    @Published var visitor: VisitorInfo?
    @Published var conversations: [ConversationSummary] = []
    @Published var thread: ThreadPayload?
    /// The chat's first screen: their latest chat, or a new one if they
    /// have none yet (nil until their chats have loaded).
    @Published var start: Route?
    @Published var path: [Route] = []
    @Published var pending: [PendingMessage] = []
    @Published var sendError: String?
    @Published var notificationStatus: UNAuthorizationStatus?
    @Published private(set) var unreadCount = 0
    /// The chat whose messages are on screen (nil: a new chat).
    @Published private(set) var openConversationId: String?

    /// Light or dark, if the app or Settings picked one (the app's choice
    /// counts before Settings has loaded).
    var colorScheme: ColorScheme? {
        config?.colorScheme ?? ChatConfig.scheme(theme.appearance)
    }

    /// The chat to open with, from `Letterbox.show(conversationId:)` or a tapped alert.
    var requestedConversation: String?
    /// Their chats have loaded at least once.
    private var synced = false

    var identity: [String: String]?
    var attributes: [String: Any] = [:]
    var labels: [String]?
    var onUnreadChange: ((Int) -> Void)?
    private var pushToken: (provider: String, token: String)?
    private var sessionChecked = false
    private var sessionTask: Task<String, Error>?
    private var pollTask: Task<Void, Never>?
    private var visible = false
    private var lastBeat = Date.distantPast
    private var lastTyping = Date.distantPast

    init(appKey: String, options: Letterbox.Options, defaults: UserDefaults = .standard, urlSession: URLSession? = nil) {
        self.appKey = appKey
        self.options = options
        self.api = APIClient(baseURL: options.baseURL, session: urlSession)
        self.defaults = defaults
        self.theme = options.theme
        ChatFont.name = options.theme.fontName
    }

    // MARK: Words

    var locale: String { options.locale ?? Device.language }

    /// One of the chat's words, in its language.
    func s(_ key: String) -> String { config?.strings[key] ?? Self.fallback[key] ?? key }

    private static let fallback: [String: String] = [
        "cantConnect": "Can't connect. Check your connection.",
        "tryAgain": "Try again",
        "closeChat": "Close",
        "error": "Something went wrong.",
    ]

    func message(for error: Error) -> String {
        switch error as? LetterboxError {
        case .network?: return s("cantConnect")
        case .unavailable(let text)?, .server(let text)?: return text
        default: return s("error")
        }
    }

    // MARK: Session

    private var tokenKey: String { "com.useletterbox.session.\(appKey)" }
    private var pushKey: String { "com.useletterbox.push.\(appKey)" }

    var token: String? {
        get { defaults.string(forKey: tokenKey) }
        set {
            if let newValue { defaults.set(newValue, forKey: tokenKey) } else { defaults.removeObject(forKey: tokenKey) }
        }
    }

    var hasSession: Bool { token != nil }

    /// The session, opened (or picked up, with this launch's app details,
    /// identity and attributes) once per launch.
    func session() async throws -> String {
        if sessionChecked, let token { return token }
        if let sessionTask { return try await sessionTask.value }
        let task = Task { try await self.openSession() }
        sessionTask = task
        defer { sessionTask = nil }
        return try await task.value
    }

    private func openSession() async throws -> String {
        var body: [String: Any] = [
            "key": appKey,
            "app": Device.appInfo(),
            "language": Device.language,
            "timezone": Device.timezone,
            "locale": locale,
        ]
        body["token"] = token
        body["identity"] = identity
        if !attributes.isEmpty { body["attributes"] = attributes }
        body["labels"] = labels
        let result: SessionResult = try await api.post("session", body)
        guard result.ok, let token = result.token else {
            throw LetterboxError.unavailable(s(result.reason == "limited" ? "busy" : "unavailable"))
        }
        self.token = token
        sessionChecked = true
        await registerPush()
        return token
    }

    /// The session is opened again on its next use (new identity or details).
    func sessionChanged() {
        sessionChecked = false
        if visible { Task { await refresh() } }
    }

    /// An action with the session, opening a new one if it ended.
    func call<T: Decodable & Sendable>(_ action: String, _ body: [String: Any] = [:], as type: T.Type = T.self) async throws -> T {
        var payload = body
        payload["locale"] = locale
        payload["token"] = try await session()
        do {
            return try await api.post(action, payload)
        } catch LetterboxError.sessionEnded {
            token = nil
            sessionChecked = false
            payload["token"] = try await session()
            return try await api.post(action, payload)
        }
    }

    // MARK: Loading and polling

    /// The chat's look and words (fetched each time the chat opens, so
    /// changes in Settings show), then their chats.
    func load() async {
        do {
            var fresh: ChatConfig = try await api.post("config", ["key": appKey, "locale": locale])
            fresh.theme = theme
            config = fresh
            loadError = nil
        } catch {
            // What was loaded before still works offline.
            if config == nil {
                loadError = message(for: error)
                return
            }
        }
        await refresh()
        // Offline with nothing loaded yet: a new chat rather than a spinner.
        if start == nil { start = latestRoute ?? .newChat }
    }

    func refresh() async {
        guard config != nil else { return }
        do {
            var body: [String: Any] = [:]
            body["conversationId"] = openConversationId
            let result: SyncResult = try await call("sync", body)
            apply(result)
        } catch {
            // Polling tries again in a moment.
        }
    }

    private func apply(_ result: SyncResult) {
        visitor = result.visitor
        conversations = result.conversations
        synced = true
        if start == nil { start = latestRoute }
        if let next = result.thread, next.conversation.id == openConversationId {
            if next != thread { thread = next }
        } else if openConversationId == nil {
            thread = nil
        }
        updateUnread(result.conversations.reduce(0) { $0 + $1.unread })
        // Replies on screen are read.
        if visible, let id = openConversationId, (result.conversations.first { $0.id == id }?.unread ?? 0) > 0 {
            Task { let _: Empty? = try? await call("read", ["conversationId": id]) }
        }
    }

    func appeared() {
        visible = true
        startPolling()
        Task { notificationStatus = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus }
    }

    func disappeared() {
        visible = false
        pollTask?.cancel()
        pollTask = nil
    }

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.tick()
                try? await Task.sleep(nanoseconds: Self.pollInterval)
            }
        }
    }

    private func tick() async {
        guard config != nil, hasSession else { return }
        await refresh()
        // The team sees them in the app; replies aren't pushed meanwhile.
        if Date().timeIntervalSince(lastBeat) >= Self.beatInterval {
            lastBeat = Date()
            let _: Empty? = try? await call("beat")
        }
    }

    // MARK: Screens

    /// The chat is opening: at the chat asked for, else straight into their
    /// latest one, with everything said before.
    func chatOpened() {
        start = requestedConversation.map(Route.conversation) ?? latestRoute
        requestedConversation = nil
        path = []
    }

    /// Their latest chat (the last one either side wrote in), or a new one
    /// if they have none yet; nil until their chats have loaded.
    private var latestRoute: Route? {
        if let latest = conversations.max(by: { $0.lastActivityAt < $1.lastActivityAt }) {
            return .conversation(latest.id)
        }
        return synced ? .newChat : nil
    }

    /// Straight to a chat while the chat is open (an alert was tapped).
    func showConversation(_ id: String) {
        path = start == .conversation(id) ? [] : [.conversation(id)]
    }

    /// A chat picked from the list: the one on the first screen goes back to
    /// it, rather than opening it twice.
    func pick(_ id: String) {
        if start == .conversation(id) { path = [] } else { path.append(.conversation(id)) }
    }

    // MARK: Chats

    func openConversation(_ id: String?) {
        guard id != openConversationId || (id != nil && thread?.conversation.id != id) else { return }
        openConversationId = id
        if thread?.conversation.id != id { thread = nil }
        sendError = nil
        Task { await refresh() }
    }

    /// Sends a message (and a photo), starting a chat if none is open.
    /// Returns the chat it went to, or nil if it didn't send.
    @discardableResult
    func send(text: String, image: Data?, details: [String: Any]? = nil) async -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || image != nil else { return nil }
        let item = PendingMessage(text: trimmed, image: image)
        pending.append(item)
        sendError = nil
        do {
            var uploads: [[String: Any]] = []
            if let image {
                let address: UploadURL = try await call("upload-url")
                let storageId = try await api.upload(image, contentType: "image/jpeg", to: address.url)
                uploads = [["storageId": storageId, "filename": "photo.jpg"]]
            }
            let conversationId: String
            if let id = openConversationId {
                let _: Empty = try await call("send", ["conversationId": id, "text": trimmed, "uploads": uploads])
                conversationId = id
            } else {
                var body: [String: Any] = ["text": trimmed, "uploads": uploads]
                body["details"] = details
                let started: StartResult = try await call("start", body)
                conversationId = started.conversationId
                openConversationId = conversationId
            }
            lastTyping = .distantPast
            await refresh()
            pending.removeAll { $0.id == item.id }
            return conversationId
        } catch {
            if let index = pending.firstIndex(where: { $0.id == item.id }) { pending[index].failed = true }
            sendError = message(for: error)
            return nil
        }
    }

    func retry(_ item: PendingMessage) async {
        pending.removeAll { $0.id == item.id }
        await send(text: item.text, image: item.image)
    }

    func discard(_ item: PendingMessage) {
        pending.removeAll { $0.id == item.id }
    }

    /// They're writing: the team sees "typing" (at most every few seconds).
    func typing() {
        guard let id = openConversationId, Date().timeIntervalSince(lastTyping) > 3 else { return }
        lastTyping = Date()
        Task { let _: Empty? = try? await call("typing", ["conversationId": id, "typing": true]) }
    }

    private func act(_ action: String, _ body: [String: Any]) async {
        do {
            let _: Empty = try await call(action, body)
            sendError = nil
        } catch {
            sendError = message(for: error)
        }
        await refresh()
    }

    /// Their answer to "Answers from AI" (asked before the AI reads anything).
    func consent(_ granted: Bool) async { await act("consent", ["granted": granted]) }

    func handoff() async {
        guard let id = openConversationId else { return }
        await act("handoff", ["conversationId": id])
    }

    func end() async {
        guard let id = openConversationId else { return }
        await act("end", ["conversationId": id])
    }

    func rate(_ score: Int, comment: String?) async {
        guard let id = openConversationId else { return }
        var body: [String: Any] = ["conversationId": id, "score": score]
        if let comment, !comment.isEmpty { body["comment"] = comment }
        await act("rate", body)
    }

    func report(_ messageId: String, reason: String?) async {
        var body: [String: Any] = ["messageId": messageId]
        if let reason, !reason.isEmpty { body["reason"] = reason }
        await act("report", body)
    }

    // MARK: Unread

    func refreshUnread() async -> Int {
        guard hasSession else { return 0 }
        do {
            let result: UnreadResult = try await call("unread")
            updateUnread(result.count)
        } catch {}
        return unreadCount
    }

    private func updateUnread(_ count: Int) {
        guard count != unreadCount else { return }
        unreadCount = count
        onUnreadChange?(count)
        if options.manageBadge {
            UNUserNotificationCenter.current().setBadgeCount(count) { _ in }
        }
    }

    // MARK: Push alerts

    func setPushToken(provider: String, token: String) {
        pushToken = (provider, token)
        Task { await registerPush() }
    }

    /// Tells Letterbox where this phone's alerts go, once there's a session
    /// (and again only when something changed).
    func registerPush() async {
        guard let push = pushToken, let session = token else { return }
        let environment = push.provider == "apns" ? (options.apnsEnvironment ?? Device.apnsEnvironment()) : nil
        let signature = [push.provider, push.token, environment ?? "", session].joined(separator: ":")
        guard defaults.string(forKey: pushKey) != signature else { return }
        var body: [String: Any] = ["provider": push.provider, "pushToken": push.token]
        body["environment"] = environment
        do {
            let _: Empty = try await call("device", body)
            defaults.set(signature, forKey: pushKey)
        } catch {}
    }

    /// From the card in the chat, never at launch: asks for notifications.
    func turnOnNotifications() async {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        notificationStatus = await center.notificationSettings().authorizationStatus
        if granted { UIApplication.shared.registerForRemoteNotifications() }
    }

    func isShowing(conversationId: String) -> Bool {
        visible && openConversationId == conversationId
    }

    // MARK: Signing out

    func logout() async {
        if let token { let _: Empty? = try? await api.post("logout", ["token": token]) }
        reset()
    }

    func deleteData() async throws {
        if let token { let _: Empty = try await api.post("delete", ["token": token, "locale": locale]) }
        reset()
    }

    private func reset() {
        token = nil
        sessionChecked = false
        defaults.removeObject(forKey: pushKey)
        identity = nil
        attributes = [:]
        labels = nil
        visitor = nil
        conversations = []
        thread = nil
        pending = []
        synced = false
        // A new person: nothing written yet (an open chat shows a new one).
        start = .newChat
        path = []
        openConversationId = nil
        updateUnread(0)
    }
}
