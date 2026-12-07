import Foundation
import SwiftUI
import UIKit
import UserNotifications

/// Letterbox in-app chat: your customers chat with your team from inside
/// your app, on native screens, and the chats land in your Letterbox inbox.
///
/// ```swift
/// Letterbox.configure(appKey: "YOUR_APP_KEY")
/// Letterbox.show()
/// ```
@MainActor
public enum Letterbox {
    public struct Options {
        /// Where Letterbox is (only change this for testing).
        public var baseURL: URL
        /// The chat's language ("de", "fr", ...). Default: the phone's.
        public var locale: String?
        /// Offer to turn on notifications in the chat, after they write
        /// (never at launch).
        public var askForNotifications: Bool
        /// Keep the app icon's badge at the number of unread replies.
        /// Turn off if your app sets the badge itself.
        public var manageBadge: Bool
        /// "sandbox" or "production". Default: read from the build.
        public var apnsEnvironment: String?
        /// Your app's colors, font and logo for the chat. What you leave out
        /// follows Settings > In-app chat.
        public var theme: LetterboxTheme

        public init(
            baseURL: URL = URL(string: "https://www.useletterbox.com")!,
            locale: String? = nil,
            askForNotifications: Bool = true,
            manageBadge: Bool = true,
            apnsEnvironment: String? = nil,
            theme: LetterboxTheme = LetterboxTheme()
        ) {
            self.baseURL = baseURL
            self.locale = locale
            self.askForNotifications = askForNotifications
            self.manageBadge = manageBadge
            self.apnsEnvironment = apnsEnvironment
            self.theme = theme
        }
    }

    static var store: ChatStore?
    private static weak var presented: UIViewController?
    private static var observer: NSObjectProtocol?

    /// Sets Letterbox up. Call once, when your app starts. Nothing is sent
    /// until the chat is opened (or a session exists from before).
    public static func configure(appKey: String, options: Options = Options()) {
        let key = appKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if let store, store.appKey == key { return }
        store = ChatStore(appKey: key, options: options)
        if observer == nil {
            observer = NotificationCenter.default.addObserver(
                forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
            ) { _ in
                Task { @MainActor in _ = await Letterbox.store?.refreshUnread() }
            }
        }
        Task { _ = await store?.refreshUnread() }
    }

    public static var isConfigured: Bool { store != nil }

    // MARK: Who they are

    /// Your signed-in user, so your team knows who they're talking to.
    /// `hash` is the HMAC-SHA256 of `id` with your identity secret
    /// (Settings > In-app chat > Identity verification), made on your server.
    public static func identify(id: String, hash: String? = nil, name: String? = nil, email: String? = nil) {
        guard let store else { return }
        var identity = ["id": id]
        identity["hash"] = hash
        identity["name"] = name
        identity["email"] = email
        guard store.identity != identity else { return }
        store.identity = identity
        store.sessionChanged()
    }

    /// Details your team sees next to the chat (plan, account id, ...).
    /// Values are text, numbers or true/false.
    public static func setAttributes(_ attributes: [String: Any]) {
        guard let store else { return }
        store.attributes = attributes.filter { $0.value is String || $0.value is NSNumber || $0.value is Bool }
        store.removedAttributes.subtract(store.attributes.keys)
        store.sessionChanged()
    }

    /// Removes details set with `setAttributes` that no longer apply, such
    /// as a plan they've left.
    public static func removeAttributes(_ keys: [String]) {
        guard let store, !keys.isEmpty else { return }
        for key in keys { store.attributes[key] = nil }
        store.removedAttributes.formUnion(keys)
        store.sessionChanged()
    }

    /// Labels on this person's chats (if "Let your website label chats" is on).
    public static func setLabels(_ labels: [String]) {
        guard let store else { return }
        store.labels = labels
        store.sessionChanged()
    }

    // MARK: The chat

    /// Opens the chat over your app, from your own Help button (any look you
    /// like). It opens straight into their latest chat, with everything said
    /// before, or a new one if they haven't written yet; at a chat if you
    /// pass one.
    public static func show(conversationId: String? = nil) {
        guard let store else {
            assertionFailure("Call Letterbox.configure(appKey:) before Letterbox.show()")
            return
        }
        if presented != nil {
            if let conversationId { store.showConversation(conversationId) } else { store.path = [] }
            return
        }
        guard let top = topViewController() else { return }
        store.requestedConversation = conversationId
        let controller = UIHostingController(rootView: LetterboxChatView(onClose: { Letterbox.dismiss() }))
        controller.modalPresentationStyle = .pageSheet
        controller.sheetPresentationController?.prefersGrabberVisible = true
        switch store.colorScheme {
        case .light: controller.overrideUserInterfaceStyle = .light
        case .dark: controller.overrideUserInterfaceStyle = .dark
        default: break
        }
        presented = controller
        top.present(controller, animated: true)
    }

    /// Closes the chat, if it's open.
    public static func dismiss() {
        presented?.dismiss(animated: true)
        presented = nil
    }

    /// Your app's look for the chat. Change it any time (when your app's own
    /// theme changes, say); an open chat follows.
    public static var theme: LetterboxTheme {
        get { store?.theme ?? LetterboxTheme() }
        set { store?.theme = newValue }
    }

    /// Unread replies, for a badge on your Help button.
    public static var unreadCount: Int { store?.unreadCount ?? 0 }

    /// Called when the number of unread replies changes.
    public static var onUnreadChange: ((Int) -> Void)? {
        get { store?.onUnreadChange }
        set { store?.onUnreadChange = newValue }
    }

    /// Checks for unread replies now.
    @discardableResult
    public static func refreshUnread() async -> Int { await store?.refreshUnread() ?? 0 }

    // MARK: Push alerts

    /// The device token from `didRegisterForRemoteNotificationsWithDeviceToken`.
    public static func setPushToken(_ deviceToken: Data) {
        store?.setPushToken(provider: "apns", token: Device.hex(deviceToken))
    }

    /// A push token as text: an APNs token in hex, or an Expo push token.
    public static func setPushToken(_ token: String) {
        let provider = token.hasPrefix("ExponentPushToken[") || token.hasPrefix("ExpoPushToken[") ? "expo" : "apns"
        store?.setPushToken(provider: provider, token: token)
    }

    /// The chat a Letterbox alert is about, or nil if it isn't one.
    public static func conversationId(from userInfo: [AnyHashable: Any]) -> String? {
        if let letterbox = userInfo["letterbox"] as? [String: Any], let id = letterbox["conversationId"] as? String {
            return id
        }
        if userInfo["letterbox"] != nil, let id = userInfo["conversationId"] as? String { return id }
        return nil
    }

    public static func isLetterboxNotification(_ userInfo: [AnyHashable: Any]) -> Bool {
        conversationId(from: userInfo) != nil
    }

    /// Opens the chat when someone taps a Letterbox alert. Call from
    /// `userNotificationCenter(_:didReceive:)`; returns false for your own alerts.
    @discardableResult
    public static func handleNotification(_ response: UNNotificationResponse) -> Bool {
        guard let id = conversationId(from: response.notification.request.content.userInfo) else { return false }
        show(conversationId: id)
        return true
    }

    /// How to show a Letterbox alert while your app is open (nothing when
    /// that chat is already on screen). Call from
    /// `userNotificationCenter(_:willPresent:)`; nil for your own alerts.
    public static func presentationOptions(for notification: UNNotification) -> UNNotificationPresentationOptions? {
        guard let id = conversationId(from: notification.request.content.userInfo) else { return nil }
        if store?.isShowing(conversationId: id) == true { return [] }
        return [.banner, .list, .sound, .badge]
    }

    // MARK: Signing out

    /// When they sign out of your app: this phone stops getting their
    /// alerts, and the next person starts fresh. Their chats stay.
    public static func logout() {
        dismiss()
        Task { await store?.logout() }
    }

    /// When they delete their account: their chats, files, sessions and
    /// phones are deleted from Letterbox for good.
    public static func deleteData() async throws {
        guard let store else { throw LetterboxError.notConfigured }
        dismiss()
        try await store.deleteData()
    }

    /// For the React Native module: says which SDK the sessions come from ("expo/1.0.0").
    public static func setWrapper(name: String, version: String) {
        Device.sdkTag = "\(name)/\(version)"
    }

    // MARK: -

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first { $0.isKeyWindow } ?? scenes.first?.windows.first
        var top = window?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }
}
