import SwiftUI

/// A symbol on a soft circle of the brand's color, heading a card.
struct CardIcon: View {
    let systemName: String
    let config: ChatConfig
    var size: CGFloat = 36

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.44, weight: .semibold))
            .foregroundStyle(config.brand)
            .frame(width: size, height: size)
            .background(config.brand.opacity(0.14), in: Circle())
            .accessibilityHidden(true)
    }
}

/// "Answers from AI": asked before the first message, so nothing they
/// write reaches the AI until they agree (App Store rule 5.1.2). They can
/// always choose a person instead.
struct ConsentCard: View {
    @ObservedObject var store: ChatStore
    let config: ChatConfig
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                CardIcon(systemName: "sparkles", config: config)
                Text(store.s("aiConsentTitle"))
                    .font(.chat(.headline))
            }
            Text(store.s("aiConsentBody"))
                .font(.chat(.subheadline))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let error = store.sendError {
                Label(error, systemImage: "exclamationmark.circle.fill")
                    .font(.chat(.footnote))
                    .foregroundStyle(.red)
            }
            VStack(spacing: 8) {
                Button {
                    answer(true)
                } label: {
                    Text(store.s("aiConsentAccept"))
                        .fontWeight(.semibold)
                        .foregroundStyle(config.onBrand)
                        .frame(maxWidth: .infinity)
                }
                .prominentButton()
                .controlSize(.large)
                Button {
                    answer(false)
                } label: {
                    Label(store.s("talkToPerson"), systemImage: "person.fill")
                        .fontWeight(.medium)
                        .frame(maxWidth: .infinity)
                }
                .secondaryButton()
                .controlSize(.large)
            }
            .padding(.top, 2)
        }
        .disabled(busy)
        .padding(20)
        .glassBackground(RoundedRectangle(cornerRadius: 30, style: .continuous))
    }

    private func answer(_ granted: Bool) {
        busy = true
        Haptics.select()
        Task {
            await store.consent(granted)
            busy = false
        }
    }
}

/// "Report this answer" on an AI message.
struct ReportSheet: View {
    @ObservedObject var store: ChatStore
    let config: ChatConfig
    let onSend: (String?) -> Void
    @State private var reason = ""
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                TextField(store.s("reportPlaceholder"), text: $reason, axis: .vertical)
                    .lineLimit(4...8)
                    .focused($focused)
                    .padding(14)
                    .background(ChatColors.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                Spacer(minLength: 0)
                Button {
                    let text = reason.trimmingCharacters(in: .whitespacesAndNewlines)
                    Haptics.success()
                    onSend(text.isEmpty ? nil : text)
                    dismiss()
                } label: {
                    Text(store.s("reportSend"))
                        .fontWeight(.semibold)
                        .foregroundStyle(config.onBrand)
                        .frame(maxWidth: .infinity)
                }
                .filledButton()
                .controlSize(.large)
            }
            .padding(20)
            .navigationTitle(store.s("reportAnswer"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel(store.s("keepIt"))
                }
            }
            .onAppear { focused = true }
        }
        .tint(config.brand)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }
}

/// "How was this chat?", once the chat has ended.
struct RatingCard: View {
    @ObservedObject var store: ChatStore
    let config: ChatConfig
    @State private var score: Int?
    @State private var comment = ""
    @State private var busy = false

    private static let faces = ["😞", "🙁", "😐", "🙂", "😄"]

    var body: some View {
        VStack(spacing: 14) {
            Text(store.s("howWasChat"))
                .font(.chat(.headline))
            HStack(spacing: 6) {
                ForEach(1...5, id: \.self) { value in
                    Button {
                        Haptics.select()
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { score = value }
                    } label: {
                        Text(Self.faces[value - 1])
                            .font(.system(size: 30))
                            .frame(width: 50, height: 50)
                            .background(Circle().fill(score == value ? config.brand.opacity(0.16) : .clear))
                            .opacity(score == nil || score == value ? 1 : 0.4)
                            .scaleEffect(score == value ? 1.12 : 1)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(store.s("face\(value)"))
                    .accessibilityAddTraits(score == value ? .isSelected : [])
                }
            }
            if let score {
                VStack(spacing: 10) {
                    TextField(store.s("addComment"), text: $comment, axis: .vertical)
                        .lineLimit(1...4)
                        .padding(12)
                        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    Button {
                        busy = true
                        Task {
                            await store.rate(score, comment: comment.trimmingCharacters(in: .whitespacesAndNewlines))
                            Haptics.success()
                            busy = false
                        }
                    } label: {
                        Text(store.s("sendFeedback"))
                            .fontWeight(.semibold)
                            .foregroundStyle(config.onBrand)
                            .frame(maxWidth: .infinity)
                    }
                    .filledButton()
                    .controlSize(.large)
                    .disabled(busy)
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(ChatColors.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

/// Offers notifications after they've written, never at launch.
struct NotifyCard: View {
    @ObservedObject var store: ChatStore
    let config: ChatConfig

    var body: some View {
        HStack(spacing: 12) {
            CardIcon(systemName: "bell.badge.fill", config: config)
            Text(store.s("notifyCard"))
                .font(.chat(.subheadline))
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                Haptics.select()
                Task { await store.turnOnNotifications() }
            } label: {
                Text(store.s("notifyTurnOn"))
                    .font(.chat(.subheadline).weight(.semibold))
                    .multilineTextAlignment(.center)
            }
            .tintedButton()
            .controlSize(.small)
        }
        .padding(14)
        .background(ChatColors.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}
