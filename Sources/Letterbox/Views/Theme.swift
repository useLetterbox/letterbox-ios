import SwiftUI
import UIKit

enum Format {
    static func time(_ ms: Double, locale: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: locale)
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        return formatter.string(from: Date(timeIntervalSince1970: ms / 1000))
    }

    static func day(_ ms: Double, locale: String, today: String, yesterday: String) -> String {
        let date = Date(timeIntervalSince1970: ms / 1000)
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return today }
        if calendar.isDateInYesterday(date) { return yesterday }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: locale)
        formatter.setLocalizedDateFormatFromTemplate(calendar.isDate(date, equalTo: Date(), toGranularity: .year) ? "EEEMMMd" : "yMMMd")
        return formatter.string(from: date)
    }

    /// Above a run of messages, like Messages: "**Today** 2:19 PM".
    static func stamp(_ ms: Double, locale: String, today: String, yesterday: String) -> AttributedString {
        var dayPart = AttributedString(day(ms, locale: locale, today: today, yesterday: yesterday))
        dayPart.font = Font.chat(.caption).weight(.semibold)
        return dayPart + AttributedString(" " + time(ms, locale: locale))
    }

    /// For the list of chats: the time today, else the day.
    static func short(_ ms: Double, locale: String, yesterday: String) -> String {
        let date = Date(timeIntervalSince1970: ms / 1000)
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return time(ms, locale: locale) }
        if calendar.isDateInYesterday(date) { return yesterday }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: locale)
        formatter.setLocalizedDateFormatFromTemplate("MMMd")
        return formatter.string(from: date)
    }

    /// Text with its web links tappable.
    static func linked(_ text: String) -> AttributedString {
        var result = AttributedString(text)
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return result }
        let whole = NSRange(text.startIndex..., in: text)
        for match in detector.matches(in: text, range: whole) {
            guard
                let url = match.url,
                url.scheme == "https" || url.scheme == "http" || url.scheme == "mailto",
                let range = Range(match.range, in: text),
                let attributed = Range(range, in: result)
            else { continue }
            result[attributed].link = url
            result[attributed].underlineStyle = .single
        }
        return result
    }
}

enum Photo {
    /// A picked photo as a JPEG at most 2048 px across. Drawing it again
    /// leaves out its metadata (location, camera).
    static func jpeg(_ data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let longest = max(image.size.width, image.size.height)
        guard longest > 0 else { return nil }
        let scale = min(1, 2048 / longest)
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let drawn = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return drawn.jpegData(compressionQuality: 0.8)
    }
}

/// A teammate's photo; without one, the same illustrated portrait the
/// website chat draws for them (from their seed) on its soft color; else
/// their initial.
struct AvatarView: View {
    let name: String
    let image: String?
    /// A picture from the app itself (its logo), before any web image.
    var picture: UIImage? = nil
    /// The teammate's seed, for their portrait when they have no photo.
    var seed: String? = nil
    var size: CGFloat = 28

    var body: some View {
        Group {
            if let picture {
                Image(uiImage: picture).resizable().scaledToFill()
            } else if let image, let url = URL(string: image) {
                AsyncImage(url: url) { phase in
                    if let picture = phase.image {
                        picture.resizable().scaledToFill()
                    } else {
                        fallback
                    }
                }
            } else {
                fallback
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var fallback: some View {
        if let seed, let url = Portrait.url(seed) {
            ZStack {
                Portrait.background(seed)
                AsyncImage(url: url) { phase in
                    if let picture = phase.image { picture.resizable().scaledToFill() }
                }
            }
        } else {
            initial
        }
    }

    private var initial: some View {
        ZStack {
            Circle().fill(Color(.tertiarySystemFill))
            Text(String(name.first ?? "?").uppercased())
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(.secondary)
        }
    }
}

/// Teammates' illustrated portraits, as the website chat shows them
/// (lib/avatars.ts): the same soft colors, picked the same way.
@MainActor
enum Portrait {
    private static let colors: [UInt32] = [0xDCD0F7, 0xCDE5F9, 0xFBD6DE, 0xFCDFC6, 0xCDEEDB, 0xEFE4C6]

    static func background(_ seed: String) -> Color {
        var value: Int32 = 0
        for unit in seed.utf16 { value = value &* 31 &+ Int32(unit) }
        let rgb = colors[Int(value.magnitude % UInt32(colors.count))]
        return Color(
            red: Double((rgb >> 16) & 0xFF) / 255,
            green: Double((rgb >> 8) & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255
        )
    }

    static func url(_ seed: String) -> URL? {
        guard
            let base = Letterbox.store?.api.baseURL,
            !seed.isEmpty, seed.count <= 64,
            seed.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") })
        else { return nil }
        var parts = URLComponents(url: base.appendingPathComponent("avatars/\(seed)/png"), resolvingAgainstBaseURL: false)
        parts?.queryItems = [URLQueryItem(name: "v", value: "1")]
        return parts?.url
    }
}
