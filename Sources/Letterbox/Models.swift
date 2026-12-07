import Foundation

// What the Letterbox API sends back (https://www.useletterbox.com/api/sdk/v1).

struct TeamMember: Decodable, Hashable {
    let seed: String
    let name: String
    let image: String?
}

struct DayHours: Decodable, Hashable {
    let open: Bool
    let start: String
    let end: String
}

struct OfficeHours: Decodable, Hashable {
    let enabled: Bool
    let timezone: String
    let days: [DayHours]

    /// Whether the team is in at `date`, by the business's hours.
    func isOpen(at date: Date = Date()) -> Bool {
        guard enabled, days.count == 7 else { return true }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timezone) ?? TimeZone(identifier: "UTC")!
        let parts = calendar.dateComponents([.weekday, .hour, .minute], from: date)
        let day = days[(parts.weekday ?? 1) - 1]
        guard day.open, let start = Self.minutes(day.start), let end = Self.minutes(day.end) else { return false }
        let now = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        // Hours past midnight ("22:00" to "02:00") wrap around.
        return end > start ? (now >= start && now < end) : (now >= start || now < end)
    }

    static func minutes(_ text: String) -> Int? {
        let bits = text.split(separator: ":").compactMap { Int($0) }
        guard bits.count == 2, (0...24).contains(bits[0]), (0..<60).contains(bits[1]) else { return nil }
        return bits[0] * 60 + bits[1]
    }
}

struct PreChatQuestion: Decodable, Hashable, Identifiable {
    let id: String
    let label: String
    /// "text", "textarea", "number", "select" or "checkbox".
    let type: String
    let options: [String]?
    let required: Bool
}

struct PreChat: Decodable, Hashable {
    let enabled: Bool
    let message: String
    /// "off", "optional" or "required".
    let name: String
    let email: String
    let phone: String
    let questions: [PreChatQuestion]?
}

struct ChatConfig: Decodable {
    let key: String
    let company: String
    let logo: String?
    let color: String
    let textColor: String
    let title: String
    let tagline: String
    let greeting: String?
    let replyTimeText: String
    let locale: String
    let team: [TeamMember]
    let officeHours: OfficeHours
    let online: Bool
    let awayMessage: String
    let preChat: PreChat
    let rating: Bool
    let attachments: Bool
    let branded: Bool
    let ai: Bool
    let strings: [String: String]
    /// The look picked in Settings for apps (dark mode color, bubbles,
    /// light or dark). Missing from older servers.
    let look: AppLook?
    /// The app's own look, set in code; it wins over Settings.
    var theme = LetterboxTheme()

    private enum CodingKeys: String, CodingKey {
        case key, company, logo, color, textColor, title, tagline, greeting, replyTimeText, locale
        case team, officeHours, online, awayMessage, preChat, rating, attachments, branded, ai, strings, look
    }

    /// The team is in now (someone's online, within office hours).
    func teamIn(at date: Date = Date()) -> Bool { online && officeHours.isOpen(at: date) }
}

struct AppLook: Decodable {
    let darkColor: String?
    let darkTextColor: String?
    let bubbles: String?
    let appearance: String?
}

struct SessionResult: Decodable {
    let ok: Bool
    let token: String?
    let reason: String?
}

struct Author: Decodable, Hashable {
    let name: String
    let seed: String
    let image: String?
}

struct VisitorInfo: Decodable, Hashable {
    let name: String?
    let displayName: String
    let email: String?
    let phone: String?
    let answered: [String]
    /// Whether they said the AI may read their messages (nil: not asked yet).
    let aiConsent: Bool?
}

struct ConversationPreview: Decodable, Hashable {
    let text: String
    let fromTeam: Bool
    let author: Author?
}

struct ConversationSummary: Decodable, Hashable, Identifiable {
    let id: String
    let status: String
    let lastActivityAt: Double
    let preview: ConversationPreview?
    let unread: Int

    enum CodingKeys: String, CodingKey {
        case id = "_id", status, lastActivityAt, preview, unread
    }
}

struct ChatFile: Decodable, Hashable, Identifiable {
    let id: String
    let name: String
    let type: String
    let size: Double
    let url: String?

    var isImage: Bool { type.hasPrefix("image/") }

    enum CodingKeys: String, CodingKey {
        case id = "_id", name, type, size, url
    }
}

struct ChatMessage: Decodable, Hashable, Identifiable {
    let id: String
    /// "visitor" or "team".
    let from: String
    let author: Author?
    let text: String
    let choices: [String]
    /// Written by the AI.
    let bot: Bool
    /// An answer the AI wrote (not its note handing the chat to the team),
    /// which they can report.
    let answer: Bool
    /// They reported this AI answer.
    let reported: Bool
    let createdAt: Double
    let files: [ChatFile]
    /// The team asked them to review the app: a button to its store page.
    let review: ReviewRequest?

    var fromTeam: Bool { from == "team" }

    enum CodingKeys: String, CodingKey {
        case id = "_id", from, author, text, choices, bot, answer, reported, createdAt, files, review
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        from = try c.decode(String.self, forKey: .from)
        author = try c.decodeIfPresent(Author.self, forKey: .author)
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        choices = try c.decodeIfPresent([String].self, forKey: .choices) ?? []
        bot = try c.decodeIfPresent(Bool.self, forKey: .bot) ?? false
        answer = try c.decodeIfPresent(Bool.self, forKey: .answer) ?? bot
        reported = try c.decodeIfPresent(Bool.self, forKey: .reported) ?? false
        createdAt = try c.decode(Double.self, forKey: .createdAt)
        files = try c.decodeIfPresent([ChatFile].self, forKey: .files) ?? []
        review = try? c.decodeIfPresent(ReviewRequest.self, forKey: .review)
    }
}

/// A store review request: "ios" opens the App Store, "android" Google Play.
struct ReviewRequest: Decodable, Hashable {
    let platform: String
    let url: URL

    /// Only the stores' own pages, so a card can never open anything else.
    var storeURL: URL? {
        guard url.scheme == "https", let host = url.host else { return nil }
        return host == "apps.apple.com" || host == "itunes.apple.com" || host == "play.google.com" ? url : nil
    }
}

struct ConversationRating: Decodable, Hashable {
    let score: Int
}

struct ConversationInfo: Decodable, Hashable {
    let id: String
    let status: String
    let rating: ConversationRating?
    let botActive: Bool

    var closed: Bool { status == "closed" }

    enum CodingKeys: String, CodingKey {
        case id = "_id", status, rating, botActive
    }
}

struct TypingAuthor: Decodable, Hashable {
    let name: String
    let image: String?
    let seed: String?
}

struct ThreadPayload: Decodable, Hashable {
    let conversation: ConversationInfo
    let messages: [ChatMessage]
    let teamReadAt: Double
    let agentTyping: TypingAuthor?
}

struct SyncResult: Decodable {
    let visitor: VisitorInfo
    let conversations: [ConversationSummary]
    let thread: ThreadPayload?
}

struct UnreadResult: Decodable {
    let count: Int
}

struct StartResult: Decodable {
    let conversationId: String
}

struct UploadURL: Decodable {
    let url: String
}

struct StoredFile: Decodable {
    let storageId: String
}

struct Empty: Decodable {}
