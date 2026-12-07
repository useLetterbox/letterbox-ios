import Foundation

/// What went wrong talking to Letterbox.
public enum LetterboxError: Error, LocalizedError, Equatable {
    /// `Letterbox.configure(appKey:)` hasn't been called.
    case notConfigured
    /// The chat is off, or the app key is wrong.
    case unavailable(String)
    /// The chat session ended; the SDK opens a new one by itself.
    case sessionEnded
    /// Letterbox said no, in words to show the person.
    case server(String)
    /// No connection.
    case network

    public var errorDescription: String? {
        switch self {
        case .notConfigured: return "Letterbox isn't configured. Call Letterbox.configure(appKey:) first."
        case .unavailable(let message), .server(let message): return message
        case .sessionEnded: return "The chat session ended."
        case .network: return "Can't connect."
        }
    }
}

/// The in-app chat API: one action per path, always POST with JSON.
final class APIClient: @unchecked Sendable {
    let baseURL: URL
    private let session: URLSession
    private let decoder = JSONDecoder()

    init(baseURL: URL, session: URLSession? = nil) {
        self.baseURL = baseURL
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.default
            config.timeoutIntervalForRequest = 20
            config.waitsForConnectivity = false
            config.httpCookieStorage = nil
            config.urlCache = nil
            self.session = URLSession(configuration: config)
        }
    }

    func post<T: Decodable & Sendable>(_ action: String, _ body: [String: Any], as type: T.Type = T.self) async throws -> T {
        let url = baseURL.appendingPathComponent("api/sdk/v1/\(action)")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONSerialization.data(withJSONObject: body.compactMapValues { $0 })
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw LetterboxError.network
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if (200..<300).contains(status) {
            do {
                return try decoder.decode(T.self, from: data)
            } catch {
                throw LetterboxError.server("Unexpected response")
            }
        }
        let problem = try? decoder.decode(Problem.self, from: data)
        if status == 401 || problem?.code == "session" { throw LetterboxError.sessionEnded }
        if status == 404 || problem?.code == "unavailable" {
            throw LetterboxError.unavailable(problem?.error ?? "Chat isn't available right now.")
        }
        throw LetterboxError.server(problem?.error ?? "Something went wrong.")
    }

    /// Uploads a file to the address `upload-url` gave, returning its id.
    func upload(_ data: Data, contentType: String, to address: String) async throws -> String {
        guard let url = URL(string: address) else { throw LetterboxError.server("Something went wrong.") }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        do {
            let (body, response) = try await session.upload(for: request, from: data)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw LetterboxError.server("Upload failed") }
            return try decoder.decode(StoredFile.self, from: body).storageId
        } catch let error as LetterboxError {
            throw error
        } catch {
            throw LetterboxError.network
        }
    }

    private struct Problem: Decodable {
        let error: String?
        let code: String?
    }
}
