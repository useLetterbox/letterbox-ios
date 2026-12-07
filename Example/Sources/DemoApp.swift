import Letterbox
import SwiftUI
import UserNotifications

// A tiny app with its own Help button, set up the way the install guide says.

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        let defaults = UserDefaults.standard
        let info = Bundle.main.infoDictionary ?? [:]
        let key = defaults.string(forKey: "LetterboxAppKey") ?? info["LetterboxAppKey"] as? String ?? ""
        let base = defaults.string(forKey: "LetterboxBaseURL") ?? info["LetterboxBaseURL"] as? String ?? "https://www.useletterbox.com"
        let theme = defaults.bool(forKey: "DemoAppTheme") ? DemoTheme.app : LetterboxTheme()
        Letterbox.configure(appKey: key, options: .init(baseURL: URL(string: base)!, theme: theme))
        UNUserNotificationCenter.current().delegate = self
        // Only registers for a token if notifications were allowed in the chat.
        Task { @MainActor in
            if await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .authorized {
                application.registerForRemoteNotifications()
            }
        }
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Letterbox.setPushToken(deviceToken)
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        await MainActor.run { Letterbox.presentationOptions(for: notification) } ?? [.banner, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        await MainActor.run { _ = Letterbox.handleNotification(response) }
    }
}

@main
struct DemoApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

struct ContentView: View {
    @State private var unread = Letterbox.unreadCount
    @State private var signedIn = false
    @State private var showSheet = false
    @AppStorage("DemoAppTheme") private var appTheme = false

    var body: some View {
        NavigationStack {
            List {
                // The app's own Help button, in any look: here a row in its Settings.
                Section {
                    Button {
                        Letterbox.show()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "bubble.left.and.text.bubble.right.fill")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 30, height: 30)
                                .background(Color(red: 0.83, green: 0.31, blue: 0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Chat with support")
                                    .foregroundStyle(.primary)
                                Text("Message the Acme team in the app")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if unread > 0 {
                                Text("\(unread)")
                                    .font(.caption.bold())
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(.red, in: Capsule())
                            }
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    Button("Open in a SwiftUI sheet") { showSheet = true }
                } header: {
                    Text("Legal & support")
                }
                Section {
                    Toggle("Use the app's own look", isOn: $appTheme)
                        .onChange(of: appTheme) { on in Letterbox.theme = on ? DemoTheme.app : LetterboxTheme() }
                } header: {
                    Text("Look")
                } footer: {
                    Text("Off: the colors and logo from Settings. On: this app's color, font and logo, set in code.")
                }
                Section("Account") {
                    if signedIn {
                        Button("Sign out") {
                            Letterbox.logout()
                            signedIn = false
                        }
                        Button("Delete my account", role: .destructive) {
                            Task {
                                try? await Letterbox.deleteData()
                                signedIn = false
                            }
                        }
                    } else {
                        Button("Sign in as Jo Park") {
                            Letterbox.identify(id: "demo-jo", name: "Jo Park", email: "jo@example.com")
                            Letterbox.setAttributes(["plan": "Pro", "seats": 5])
                            signedIn = true
                        }
                    }
                }
            }
            .navigationTitle("Acme")
        }
        .sheet(isPresented: $showSheet) { LetterboxChatView(onClose: { showSheet = false }) }
        .onAppear { Letterbox.onUnreadChange = { unread = $0 } }
    }
}

/// How an app passes its own look to the chat.
enum DemoTheme {
    static var app: LetterboxTheme {
        var theme = LetterboxTheme()
        // An asset catalog color does this by itself.
        theme.accentColor = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 1.0, green: 0.58, blue: 0.42, alpha: 1)
                : UIColor(red: 0.83, green: 0.31, blue: 0.14, alpha: 1)
        }
        theme.fontName = "Avenir Next"
        theme.logo = logo
        theme.bubbles = .rounded
        return theme
    }

    /// Stands in for the app's own logo image.
    private static var logo: UIImage {
        let size = CGSize(width: 180, height: 180)
        return UIGraphicsImageRenderer(size: size).image { context in
            UIColor(red: 0.83, green: 0.31, blue: 0.14, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let symbol = UIImage(systemName: "leaf.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 84, weight: .semibold))!
                .withTintColor(.white, renderingMode: .alwaysOriginal)
            symbol.draw(at: CGPoint(x: (size.width - symbol.size.width) / 2, y: (size.height - symbol.size.height) / 2))
        }
    }
}
