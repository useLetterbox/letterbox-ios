import SwiftUI

/// "Powered by Letterbox" with the small Letterbox mark, at the foot of the
/// chat while the business is on its free trial. Letterbox hides it once
/// they subscribe (config.branded).
struct PoweredBy: View {
    var body: some View {
        Link(destination: URL(string: "https://www.useletterbox.com/?ref=app-chat")!) {
            HStack(spacing: 5) {
                LetterboxMark()
                Text("Powered by **Letterbox**")
            }
            .font(.chat(.caption2))
            .foregroundStyle(.secondary)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Powered by Letterbox")
        .accessibilityAddTraits(.isLink)
    }
}

/// The Letterbox app icon, drawn small: a white L holding an envelope, on
/// the brand blue square.
struct LetterboxMark: View {
    var size: CGFloat = 12

    var body: some View {
        Canvas { context, canvas in
            let s = canvas.width / 24
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * s, y: y * s) }
            context.fill(Path(CGRect(origin: .zero, size: canvas)), with: .color(Color(red: 0x22 / 255, green: 0x31 / 255, blue: 0xDD / 255)))
            var envelope = Path()
            envelope.move(to: p(7.7, 6.85))
            envelope.addLine(to: p(17.55, 6.85))
            envelope.addLine(to: p(12.6, 11.1))
            envelope.closeSubpath()
            context.fill(envelope, with: .color(.white.opacity(0.55)))
            var side = Path()
            side.move(to: p(17.55, 6.85))
            side.addLine(to: p(17.55, 16.65))
            context.stroke(side, with: .color(.white.opacity(0.55)), lineWidth: 1.3 * s)
            var letter = Path()
            letter.move(to: p(6.4, 6))
            letter.addLine(to: p(6.4, 17.6))
            letter.addLine(to: p(18, 17.6))
            context.stroke(letter, with: .color(.white), style: StrokeStyle(lineWidth: 2.8 * s, lineJoin: .miter))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
