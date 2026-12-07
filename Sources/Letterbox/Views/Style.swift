import SwiftUI
import UIKit

// The chat's look: Liquid Glass and the system's own button styles on
// iOS 26 and later, the closest match before that, so it feels like part of
// iOS on every version the SDK supports.

// MARK: - Haptics

@MainActor
enum Haptics {
    static func send() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func select() { UISelectionFeedbackGenerator().selectionChanged() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
}

// MARK: - Colors

enum ChatColors {
    /// The team's bubbles, like received messages in Messages.
    static let received = Color(.systemGray5)
    static let card = Color(.secondarySystemBackground)
    static let online = Color(.systemGreen)
}

// MARK: - Glass

extension View {
    /// Liquid Glass on iOS 26 and later; a soft fill before that.
    @ViewBuilder
    func glassBackground<S: Shape>(_ shape: S, interactive: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            self.background(ChatColors.card, in: shape)
        }
        #else
        self.background(ChatColors.card, in: shape)
        #endif
    }

    /// The box they write in: glass on iOS 26 and later, a white field with
    /// a hairline edge before that.
    @ViewBuilder
    func composerField<S: Shape>(_ shape: S) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular.interactive(), in: shape)
                .overlay(shape.stroke(Color.primary.opacity(0.1), lineWidth: 0.5))
        } else {
            self.background(Color(.systemBackground), in: shape)
                .overlay(shape.stroke(Color(.separator), lineWidth: 0.5))
        }
        #else
        self.background(Color(.systemBackground), in: shape)
            .overlay(shape.stroke(Color(.separator), lineWidth: 0.5))
        #endif
    }

    /// Text in the bar over the messages: on a glass pill on iOS 26 and
    /// later, so what scrolls beneath never runs into it.
    @ViewBuilder
    func barPill() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.padding(.leading, 4)
                .padding(.trailing, 14)
                .padding(.vertical, 4)
                .glassEffect(.regular, in: Capsule())
        } else {
            self
        }
        #else
        self
        #endif
    }

    /// The main button of a card.
    @ViewBuilder
    func prominentButton() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.buttonStyle(.glassProminent)
        } else {
            self.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
        }
        #else
        self.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
        #endif
    }

    /// The main button in the content (a card, the first screen): the
    /// system's filled capsule. Glass is kept for what floats over content.
    func filledButton() -> some View {
        self.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
    }

    /// A quieter button in the content: the system's tinted capsule.
    func tintedButton() -> some View {
        self.buttonStyle(.bordered).buttonBorderShape(.capsule)
    }

    /// A second, quieter button.
    @ViewBuilder
    func secondaryButton() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.buttonStyle(.glass)
        } else {
            self.buttonStyle(.bordered).buttonBorderShape(.capsule)
        }
        #else
        self.buttonStyle(.bordered).buttonBorderShape(.capsule)
        #endif
    }

    /// Puts the composer at the bottom: on iOS 26 and later the messages
    /// scroll under it and soften at the edge, like Messages.
    @ViewBuilder
    func bottomBar<Bar: View>(@ViewBuilder _ bar: () -> Bar) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.safeAreaBar(edge: .bottom, spacing: 0, content: bar)
        } else {
            self.safeAreaInset(edge: .bottom, spacing: 0) {
                bar().background(.bar).overlay(alignment: .top) { Divider() }
            }
        }
        #else
        self.safeAreaInset(edge: .bottom, spacing: 0) {
            bar().background(.bar).overlay(alignment: .top) { Divider() }
        }
        #endif
    }
}

/// iOS 26 puts toolbar buttons on glass by itself, so they're plain symbols
/// there; earlier versions get the circled ones.
enum ToolbarSymbol {
    static var more: String {
        if #available(iOS 26.0, *) { return "ellipsis" }
        return "ellipsis.circle"
    }
}

// MARK: - Buttons

/// Cards that shrink a little under the finger.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.75), value: configuration.isPressed)
    }
}

// MARK: - Bubbles

/// A message bubble. The last of a run of messages gets a tail at the
/// bottom corner, like Messages; the others are plain, so a run reads as one.
struct BubbleShape: Shape {
    enum Side { case leading, trailing }

    var side: Side
    var tail: Bool

    /// Room kept beside every bubble for the tail, so a run lines up.
    static let tailRoom: CGFloat = 6

    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        let x0 = Self.tailRoom
        let r = max(0, min(17, h / 2, (w - x0) / 2))
        var p = Path()
        p.move(to: CGPoint(x: x0 + r, y: 0))
        p.addLine(to: CGPoint(x: w - r, y: 0))
        p.addArc(tangent1End: CGPoint(x: w, y: 0), tangent2End: CGPoint(x: w, y: r), radius: r)
        p.addLine(to: CGPoint(x: w, y: h - r))
        p.addArc(tangent1End: CGPoint(x: w, y: h), tangent2End: CGPoint(x: w - r, y: h), radius: r)
        if tail {
            // Along the bottom, out to a point past the bubble's edge, and
            // back up its side.
            p.addLine(to: CGPoint(x: x0 + r, y: h))
            p.addCurve(to: CGPoint(x: x0 + 7, y: h - 4), control1: CGPoint(x: x0 + r, y: h), control2: CGPoint(x: x0 + r - 5, y: h))
            p.addCurve(to: CGPoint(x: 0, y: h), control1: CGPoint(x: x0 + 3, y: h - 1), control2: CGPoint(x: x0 - 1, y: h + 1))
            p.addLine(to: CGPoint(x: 1, y: h))
            p.addCurve(to: CGPoint(x: x0, y: max(r, h - 10)), control1: CGPoint(x: 1, y: h), control2: CGPoint(x: x0, y: h - 1))
        } else {
            p.addLine(to: CGPoint(x: x0 + r, y: h))
            p.addArc(tangent1End: CGPoint(x: x0, y: h), tangent2End: CGPoint(x: x0, y: h - r), radius: r)
        }
        p.addLine(to: CGPoint(x: x0, y: r))
        p.addArc(tangent1End: CGPoint(x: x0, y: 0), tangent2End: CGPoint(x: x0 + r, y: 0), radius: r)
        p.closeSubpath()

        var transform = CGAffineTransform(translationX: rect.minX, y: rect.minY)
        if side == .trailing {
            transform = transform.translatedBy(x: w, y: 0).scaledBy(x: -1, y: 1)
        }
        return p.applying(transform)
    }
}

/// Text in a bubble, with the tail's room kept on its side.
struct BubbleText: View {
    let text: AttributedString
    let fromTeam: Bool
    let tail: Bool
    let fill: Color
    let foreground: Color
    let linkTint: Color

    var body: some View {
        let shape = BubbleShape(side: fromTeam ? .leading : .trailing, tail: tail)
        Text(text)
            .font(.chat(.body))
            .foregroundStyle(foreground)
            .tint(linkTint)
            .padding(.vertical, 8)
            .padding(.leading, 12 + (fromTeam ? BubbleShape.tailRoom : 0))
            .padding(.trailing, 12 + (fromTeam ? 0 : BubbleShape.tailRoom))
            .background(shape.fill(fill))
            .contentShape(.contextMenuPreview, shape)
    }
}

// MARK: - Typing

/// Three dots in a bubble while someone on the team writes.
struct TypingBubble: View {
    let label: String
    var fill: Color = ChatColors.received
    var dots: Color = .secondary
    var tail = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { index in
                    let wave = reduceMotion ? 0.5 : (sin((time * 1.4 - Double(index) * 0.2) * 2 * .pi) + 1) / 2
                    Circle()
                        .fill(dots.opacity(0.6))
                        .frame(width: 8, height: 8)
                        .opacity(0.35 + 0.65 * wave)
                        .scaleEffect(0.85 + 0.15 * wave)
                }
            }
        }
        .padding(.vertical, 14)
        .padding(.leading, 14 + BubbleShape.tailRoom)
        .padding(.trailing, 14)
        .background(BubbleShape(side: .leading, tail: tail).fill(fill))
        .accessibilityElement()
        .accessibilityLabel(label)
    }
}

// MARK: - Avatars

/// The team's faces, overlapping; the logo when there are none.
struct TeamAvatars: View {
    let config: ChatConfig
    var size: CGFloat = 28
    var ring: Color = Color(.systemBackground)
    var limit = 3

    var body: some View {
        if config.team.isEmpty {
            AvatarView(name: config.company, image: config.logo, picture: config.theme.logo, size: size)
        } else {
            HStack(spacing: -size * 0.3) {
                ForEach(config.team.prefix(limit), id: \.seed) { member in
                    AvatarView(name: member.name, image: member.image, size: size)
                        .overlay(Circle().stroke(ring, lineWidth: 2))
                }
            }
        }
    }
}

/// A short line in the middle of the chat: "Today 2:19 PM", "Chat ended".
struct SystemNote: View {
    let text: AttributedString

    init(_ text: AttributedString) { self.text = text }
    init(_ text: String) { self.text = AttributedString(text) }

    var body: some View {
        Text(text)
            .font(.chat(.caption))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 32)
            .padding(.top, 14)
            .padding(.bottom, 4)
            .frame(maxWidth: .infinity)
    }
}

extension View {
    /// The app's background behind a list, if it set one.
    @ViewBuilder
    func themedBackground(_ color: Color?) -> some View {
        if let color {
            self.scrollContentBackground(.hidden).background(color)
        } else {
            self
        }
    }
}
