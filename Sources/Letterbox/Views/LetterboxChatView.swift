import SwiftUI

/// The chat, for SwiftUI apps that present it themselves:
///
/// ```swift
/// .sheet(isPresented: $showHelp) { LetterboxChatView(onClose: { showHelp = false }) }
/// ```
public struct LetterboxChatView: View {
    private let onClose: (() -> Void)?

    public init(onClose: (() -> Void)? = nil) {
        self.onClose = onClose
    }

    public var body: some View {
        if let store = Letterbox.store {
            ChatRoot(store: store, onClose: onClose)
        } else {
            Text("Letterbox isn't configured. Call Letterbox.configure(appKey:) first.")
                .multilineTextAlignment(.center)
                .padding()
        }
    }
}

struct ChatRoot: View {
    @ObservedObject var store: ChatStore
    let onClose: (() -> Void)?
    @Environment(\.scenePhase) private var scenePhase
    @State private var opened = false

    var body: some View {
        NavigationStack(path: $store.path) {
            Group {
                // The home screen: who they're writing to, a button to start a
                // chat, and their chats; each opens over it.
                if let config = store.config {
                    HomeView(store: store, config: config, onClose: onClose)
                } else if let error = store.loadError {
                    LoadErrorView(store: store, message: error, onClose: onClose)
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .toolbar { closeButton }
                }
            }
            .navigationDestination(for: Route.self) { route in
                if let config = store.config {
                    if route == .chats {
                        ChatsListView(store: store, config: config, onClose: onClose)
                    } else {
                        ThreadView(store: store, config: config, route: route, onClose: onClose)
                    }
                }
            }
        }
        // The app's own accent counts before Settings has loaded (and offline).
        .tint(store.config?.brand ?? store.theme.accentColor.map(Color.init) ?? .accentColor)
        .font(.chat(.body))
        .preferredColorScheme(store.colorScheme)
        .task { await store.load() }
        .onAppear {
            // Once each time the chat opens (not when a sheet over it closes).
            if !opened {
                opened = true
                store.chatOpened()
            }
            store.appeared()
        }
        .onDisappear { store.disappeared() }
        .onChange(of: scenePhase) { phase in
            if phase == .active { store.appeared() } else if phase == .background { store.disappeared() }
        }
    }

    @ToolbarContentBuilder
    private var closeButton: some ToolbarContent {
        if let onClose {
            ToolbarItem(placement: .primaryAction) {
                CloseButton(label: store.s("closeChat"), action: onClose)
            }
        }
    }
}

struct LoadErrorView: View {
    @ObservedObject var store: ChatStore
    let message: String
    let onClose: (() -> Void)?

    private var retry: some View {
        Button(store.s("tryAgain")) {
            store.loadError = nil
            Task { await store.load() }
        }
        .tintedButton()
    }

    var body: some View {
        Group {
            if #available(iOS 17.0, *) {
                ContentUnavailableView {
                    Label(message, systemImage: "wifi.exclamationmark")
                } actions: {
                    retry
                }
            } else {
                VStack(spacing: 14) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                    Text(message)
                        .font(.chat(.headline))
                        .multilineTextAlignment(.center)
                    retry
                }
                .padding(32)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .toolbar {
            if let onClose {
                ToolbarItem(placement: .primaryAction) {
                    CloseButton(label: store.s("closeChat"), action: onClose)
                }
            }
        }
    }
}
