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

/// A teammate's photo, or their initial on a soft circle.
struct AvatarView: View {
    let name: String
    let image: String?
    /// A picture from the app itself (its logo), before any web image.
    var picture: UIImage? = nil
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
                        initial
                    }
                }
            } else {
                initial
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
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
