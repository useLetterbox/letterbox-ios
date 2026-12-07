import UIKit
import XCTest
@testable import Letterbox

// A fake Letterbox server: each test says how to answer each action.
final class FakeServer: URLProtocol {
    nonisolated(unsafe) static var handler: ((String, [String: Any]) -> (Int, Any))?
    nonisolated(unsafe) static var calls: [(action: String, body: [String: Any])] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let action = request.url!.lastPathComponent
        var body: [String: Any] = [:]
        if let data = request.httpBody ?? request.httpBodyStream.map(Self.read) {
            body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        }
        Self.calls.append((action, body))
        let (status, json) = Self.handler?(action, body) ?? (404, ["error": "Not found"])
        let data = try! JSONSerialization.data(withJSONObject: json, options: [.fragmentsAllowed])
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    static func read(_ stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }

    static var session: URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FakeServer.self]
        return URLSession(configuration: config)
    }
}

let configJSON: [String: Any] = [
    "key": "acmewidgetkey123", "company": "Acme", "logo": NSNull(), "color": "#0f766e", "textColor": "#ffffff",
    "position": "right", "launcherText": NSNull(), "title": "Hi there", "tagline": "Ask us anything.",
    "greeting": "Hi! How can we help?", "replyTime": "minutes", "replyTimeText": "Typically replies in a few minutes",
    "locale": "en", "team": [["seed": "sam", "name": "Sam Lee", "image": NSNull()]],
    "officeHours": ["enabled": false, "timezone": "UTC", "days": []], "online": true,
    "awayMessage": "We're away.", "preChat": [
        "enabled": true, "message": "Tell us about you", "name": "optional", "email": "required", "phone": "off",
        "questions": [["id": "q1", "label": "Order number", "type": "number", "required": true]],
    ],
    "askEmail": true, "rating": true, "attachments": true, "captcha": false, "articles": false, "branded": true,
    "campaigns": [], "ai": true, "aiProvider": "Anthropic",
    "strings": ["sendUsAMessage": "Send us a message", "cantConnect": "Can't connect."],
]

func reply(_ status: Int, _ json: [String: Any]) -> (Int, Any) { (status, json) }

func syncJSON(conversations: [[String: Any]] = [], thread: Any = NSNull(), aiConsent: Any = NSNull()) -> [String: Any] {
    [
        "visitor": [
            "name": NSNull(), "displayName": "Visitor 1234", "email": NSNull(), "emailProblem": NSNull(),
            "phone": NSNull(), "verified": false, "answered": [], "aiConsent": aiConsent,
        ],
        "conversations": conversations,
        "thread": thread,
    ]
}

@MainActor
final class LetterboxTests: XCTestCase {
    var defaults: UserDefaults!

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: "letterbox-tests-\(UUID().uuidString)")
        FakeServer.calls = []
        FakeServer.handler = nil
    }

    func store() -> ChatStore {
        ChatStore(
            appKey: "acmewidgetkey123",
            options: Letterbox.Options(baseURL: URL(string: "https://example.test")!, locale: "en", manageBadge: false),
            defaults: defaults,
            urlSession: FakeServer.session
        )
    }

    // MARK: Models

    func testDecodesWhatTheServerSends() throws {
        let config = try JSONDecoder().decode(ChatConfig.self, from: JSONSerialization.data(withJSONObject: configJSON))
        XCTAssertEqual(config.company, "Acme")
        XCTAssertTrue(config.ai)
        XCTAssertEqual(config.preChat.questions?.first?.type, "number")

        let thread: [String: Any] = [
            "conversation": ["_id": "c1", "status": "open", "rating": NSNull(), "createdAt": 1, "botActive": true],
            "messages": [
                ["_id": "m1", "from": "visitor", "author": NSNull(), "text": "Hi", "choices": [], "bot": false, "reported": false,
                 "reactions": [], "quote": NSNull(), "viaEmail": false, "createdAt": 1_700_000_000_000, "files": []],
                ["_id": "m2", "from": "team", "author": ["name": "Sam", "seed": "sam", "image": NSNull()], "text": "Hello",
                 "choices": ["Yes", "No"], "bot": true, "reported": false, "reactions": [], "quote": NSNull(), "viaEmail": false,
                 "createdAt": 1_700_000_001_000,
                 "files": [["_id": "f1", "name": "a.png", "type": "image/png", "size": 10, "url": "https://x.test/a.png"]]],
            ],
            "teamReadAt": 1_700_000_000_500, "agentTyping": NSNull(),
        ]
        let sync = try JSONDecoder().decode(SyncResult.self, from: JSONSerialization.data(withJSONObject: syncJSON(thread: thread)))
        XCTAssertNil(sync.visitor.aiConsent)
        XCTAssertEqual(sync.thread?.messages.map(\.fromTeam), [false, true])
        XCTAssertEqual(sync.thread?.messages.last?.files.first?.isImage, true)
        XCTAssertTrue(sync.thread?.conversation.botActive ?? false)
    }

    func testOfficeHours() {
        let weekdays = OfficeHours(
            enabled: true, timezone: "UTC",
            days: (0..<7).map { DayHours(open: $0 != 0 && $0 != 6, start: "09:00", end: "17:00") }
        )
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        // Tuesday 2026-12-08.
        let tuesdayNoon = calendar.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: 12))!
        let tuesdayNight = calendar.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: 20))!
        let sunday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 12))!
        XCTAssertTrue(weekdays.isOpen(at: tuesdayNoon))
        XCTAssertFalse(weekdays.isOpen(at: tuesdayNight))
        XCTAssertFalse(weekdays.isOpen(at: sunday))
        let night = OfficeHours(enabled: true, timezone: "UTC", days: (0..<7).map { _ in DayHours(open: true, start: "22:00", end: "02:00") })
        XCTAssertTrue(night.isOpen(at: tuesdayNight.addingTimeInterval(3 * 3600)))
        XCTAssertTrue(OfficeHours(enabled: false, timezone: "UTC", days: []).isOpen())
    }

    // MARK: Push

    func testPushTokensAndAlerts() {
        XCTAssertEqual(Device.hex(Data([0x0a, 0xff, 0x01])), "0aff01")
        let dev = Data("<plist><dict><key>Entitlements</key><dict><key>aps-environment</key>\n\t<string>development</string>".utf8)
        let prod = Data("<key>aps-environment</key><string>production</string>".utf8)
        XCTAssertEqual(Device.apnsEnvironment(profile: dev), "sandbox")
        XCTAssertEqual(Device.apnsEnvironment(profile: prod), "production")
        XCTAssertEqual(Device.apnsEnvironment(profile: Data()), "production")

        XCTAssertEqual(Letterbox.conversationId(from: ["aps": [:], "letterbox": ["conversationId": "c1"]]), "c1")
        XCTAssertEqual(Letterbox.conversationId(from: ["letterbox": "1", "conversationId": "c2"]), "c2")
        XCTAssertNil(Letterbox.conversationId(from: ["aps": [:], "orderId": "9"]))
    }

    func testAppDetails() {
        let info = Device.appInfo()
        XCTAssertEqual(info["platform"] as? String, "ios")
        XCTAssertEqual(info["sdk"] as? String, "ios/\(letterboxSDKVersion)")
        XCTAssertFalse((info["device"] as? String ?? "").isEmpty)
    }

    // MARK: Look

    func testLookFollowsSettingsThenTheApp() throws {
        var json = configJSON
        json["look"] = ["darkColor": "#7dd3fc", "darkTextColor": "#17181a", "bubbles": "rounded", "appearance": "dark"]
        var config = try JSONDecoder().decode(ChatConfig.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertFalse(config.tails)
        XCTAssertEqual(config.colorScheme, .dark)
        let dark = UITraitCollection(userInterfaceStyle: .dark)
        let light = UITraitCollection(userInterfaceStyle: .light)
        let brand = UIColor.pair(light: config.color, dark: config.look?.darkColor)!
        XCTAssertEqual(hex(brand.resolvedColor(with: dark)), "7dd3fc")
        XCTAssertEqual(hex(brand.resolvedColor(with: light)), config.color.lowercased().replacingOccurrences(of: "#", with: ""))

        // What the app sets in code wins.
        config.theme = LetterboxTheme(bubbles: .tails, appearance: .light)
        XCTAssertTrue(config.tails)
        XCTAssertEqual(config.colorScheme, .light)
        config.theme = LetterboxTheme(appearance: .system)
        XCTAssertEqual(config.colorScheme, .dark, "system leaves it to Settings")

        // Older servers send no look: tails, the phone's light or dark.
        let plain = try JSONDecoder().decode(ChatConfig.self, from: JSONSerialization.data(withJSONObject: configJSON))
        XCTAssertTrue(plain.tails)
        XCTAssertNil(plain.colorScheme)
    }

    func testTextOnTheAppColorReads() {
        XCTAssertEqual(hex(UIColor(hex: "#2231dd")!.readableText().resolvedColor(with: .current)), "ffffff")
        XCTAssertEqual(hex(UIColor(hex: "#fde047")!.readableText().resolvedColor(with: .current)), "17181a")
        XCTAssertNil(UIColor(hex: "blue"))
    }

    private func hex(_ color: UIColor) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "%02x%02x%02x", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
    }

    // MARK: Pre-chat form

    func testPreChatAsksOnlyWhatIsMissing() throws {
        let config = try JSONDecoder().decode(ChatConfig.self, from: JSONSerialization.data(withJSONObject: configJSON))
        let visitor = VisitorInfo(name: nil, displayName: "Visitor", email: nil, phone: nil, answered: [], aiConsent: nil)
        XCTAssertEqual(PreChatForm.fields(config.preChat, visitor: visitor).map(\.id), ["name", "email", "q:q1"])
        let known = VisitorInfo(name: "Jo", displayName: "Jo", email: "jo@example.com", phone: nil, answered: ["q1"], aiConsent: nil)
        XCTAssertEqual(PreChatForm.fields(config.preChat, visitor: known).map(\.id), [])

        var values = PreChatValues()
        guard case .failure(.field("fieldEmail")) = values.details(config.preChat, visitor: visitor) else {
            return XCTFail("email is required")
        }
        values.email = " jo@example.com "
        guard case .failure(.question("Order number")) = values.details(config.preChat, visitor: visitor) else {
            return XCTFail("the order number is required")
        }
        values.answers["q1"] = "4521"
        guard case .success(let details) = values.details(config.preChat, visitor: visitor) else { return XCTFail() }
        XCTAssertEqual(details["email"] as? String, "jo@example.com")
        XCTAssertNil(details["name"])
        XCTAssertEqual((details["answers"] as? [String: Any])?["q1"] as? Double, 4521)
    }

    // MARK: Text and photos

    func testLinksAreTappable() {
        let text = Format.linked("See https://acme.com/help or write to help@acme.com.")
        let links = text.runs.compactMap(\.link)
        XCTAssertEqual(links.map(\.absoluteString), ["https://acme.com/help", "mailto:help@acme.com"])
        XCTAssertTrue(Format.linked("javascript:alert(1)").runs.allSatisfy { $0.link == nil })
    }

    func testPhotosAreShrunk() {
        let big = UIGraphicsImageRenderer(size: CGSize(width: 4000, height: 3000), format: {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return format
        }()).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 4000, height: 3000))
        }
        let jpeg = Photo.jpeg(big.pngData()!)!
        let back = UIImage(data: jpeg)!
        XCTAssertEqual(back.size.width, 2048)
        XCTAssertEqual(back.size.height, 1536)
        XCTAssertNil(Photo.jpeg(Data("not an image".utf8)))
    }

    // MARK: Talking to Letterbox

    func testErrorsComeBackInTheChatsWords() async {
        FakeServer.handler = { action, _ in
            switch action {
            case "config": return (404, ["error": "Chat isn't available right now.", "code": "unavailable"])
            default: return (400, ["error": "Messages can be up to 10 000 characters."])
            }
        }
        let api = APIClient(baseURL: URL(string: "https://example.test")!, session: FakeServer.session)
        do {
            let _: ChatConfig = try await api.post("config", ["key": "x"])
            XCTFail()
        } catch {
            XCTAssertEqual(error as? LetterboxError, .unavailable("Chat isn't available right now."))
        }
        do {
            let _: Empty = try await api.post("send", [:])
            XCTFail()
        } catch {
            XCTAssertEqual(error as? LetterboxError, .server("Messages can be up to 10 000 characters."))
        }
    }

    func testOpensASessionStartsAChatAndKeepsTheSession() async throws {
        var sent: [String: Any] = [:]
        FakeServer.handler = { action, body in
            switch action {
            case "config": return (200, configJSON)
            case "session": return (200, ["ok": true, "token": "tok1", "identity": "none"])
            case "start":
                sent = body
                return (200, ["conversationId": "c1"])
            case "sync": return (200, syncJSON(conversations: [["_id": "c1", "status": "open", "lastActivityAt": 1, "preview": NSNull(), "unread": 2]]))
            default: return (200, ["ok": true])
            }
        }
        let store = store()
        Letterbox.store = store
        store.identity = ["id": "user_1", "name": "Jo"]
        await store.load()
        XCTAssertEqual(store.config?.company, "Acme")
        XCTAssertEqual(store.token, "tok1")
        XCTAssertEqual(store.unreadCount, 2)

        let session = FakeServer.calls.first { $0.action == "session" }!.body
        XCTAssertEqual(session["key"] as? String, "acmewidgetkey123")
        XCTAssertEqual((session["app"] as? [String: Any])?["platform"] as? String, "ios")
        XCTAssertEqual((session["identity"] as? [String: Any])?["id"] as? String, "user_1")
        XCTAssertNil(session["token"])

        let id = await store.send(text: "  Where's my order? ", image: nil, details: ["email": "jo@example.com"])
        XCTAssertEqual(id, "c1")
        XCTAssertEqual(sent["text"] as? String, "Where's my order?")
        XCTAssertEqual(sent["token"] as? String, "tok1")
        XCTAssertEqual((sent["details"] as? [String: Any])?["email"] as? String, "jo@example.com")
        XCTAssertEqual(store.openConversationId, "c1")
        XCTAssertTrue(store.pending.isEmpty)
        // One session for all of it.
        XCTAssertEqual(FakeServer.calls.filter { $0.action == "session" }.count, 1)
    }

    func testOpensANewSessionWhenTheOldOneEnded() async {
        var tokens = ["tok2", "tok1"]
        FakeServer.handler = { action, body in
            switch action {
            case "config": return (200, configJSON)
            case "session": return (200, ["ok": true, "token": tokens.removeLast()])
            case "sync":
                if body["token"] as? String == "tok1" { return reply(401, ["error": "session", "code": "session"]) }
                return reply(200, syncJSON())
            default: return (200, ["ok": true])
            }
        }
        let store = store()
        await store.load()
        XCTAssertEqual(store.token, "tok2")
        XCTAssertNotNil(store.visitor)
    }

    func testSendingFailsVisiblyAndCanBeRetried() async {
        var fail = true
        FakeServer.handler = { action, _ in
            switch action {
            case "config": return (200, configJSON)
            case "session": return (200, ["ok": true, "token": "tok1"])
            case "start":
                if fail { return reply(400, ["error": "Add your email address to start the chat."]) }
                return reply(200, ["conversationId": "c9"])
            case "sync": return (200, syncJSON())
            default: return (200, ["ok": true])
            }
        }
        let store = store()
        await store.load()
        let none = await store.send(text: "Hello", image: nil)
        XCTAssertNil(none)
        XCTAssertEqual(store.sendError, "Add your email address to start the chat.")
        XCTAssertEqual(store.pending.map(\.failed), [true])
        fail = false
        await store.retry(store.pending[0])
        XCTAssertTrue(store.pending.isEmpty)
        XCTAssertEqual(store.openConversationId, "c9")
    }

    func testRegistersThePhoneOnceThereIsASessionAndForgetsItOnLogout() async {
        FakeServer.handler = { action, _ in
            switch action {
            case "session": return (200, ["ok": true, "token": "tok1"])
            default: return (200, ["ok": true])
            }
        }
        let store = store()
        store.setPushToken(provider: "apns", token: "ab")
        try? await Task.sleep(nanoseconds: 100_000_000)
        // No session yet: nothing sent (the app may never open the chat).
        XCTAssertTrue(FakeServer.calls.isEmpty)
        _ = try? await store.session()
        let device = FakeServer.calls.first { $0.action == "device" }?.body
        XCTAssertEqual(device?["provider"] as? String, "apns")
        XCTAssertEqual(device?["environment"] as? String, "sandbox")
        // The same again: not sent twice.
        await store.registerPush()
        XCTAssertEqual(FakeServer.calls.filter { $0.action == "device" }.count, 1)

        await store.logout()
        XCTAssertEqual(FakeServer.calls.last?.action, "logout")
        XCTAssertNil(store.token)
        XCTAssertNil(store.identity)
    }

    func testDeletesTheirDataForGood() async throws {
        FakeServer.handler = { action, _ in
            action == "session" ? reply(200, ["ok": true, "token": "tok1"]) : reply(200, ["ok": true])
        }
        let store = store()
        _ = try await store.session()
        try await store.deleteData()
        XCTAssertEqual(FakeServer.calls.last?.action, "delete")
        XCTAssertEqual(FakeServer.calls.last?.body["token"] as? String, "tok1")
        XCTAssertNil(store.token)
    }

    func testWordsFallBackBeforeTheChatLoads() {
        let store = store()
        XCTAssertEqual(store.s("tryAgain"), "Try again")
        XCTAssertEqual(store.message(for: LetterboxError.network), "Can't connect. Check your connection.")
    }
}
