import Foundation

nonisolated struct Page<T> {
    var items: [T]
    var next: URL?
}

nonisolated struct APIError: LocalizedError {
    let message: String
    var status: Int?
    var errorDescription: String? { message }
}

enum RequestBody {
    case json([String: Any])
    case multipart([MultipartPart])
}

struct MultipartPart {
    let name: String
    var filename: String?
    var mimeType: String?
    let data: Data

    static func text(_ name: String, _ value: String) -> MultipartPart {
        MultipartPart(name: name, filename: nil, mimeType: nil, data: Data(value.utf8))
    }

    static func file(_ name: String, filename: String, mimeType: String, data: Data) -> MultipartPart {
        MultipartPart(name: name, filename: filename, mimeType: mimeType, data: data)
    }
}

/// A thin client for the Mastodon REST API. Endpoint helpers live in `APIClient+Endpoints.swift`.
final class APIClient {
    let baseURL: URL
    let token: String?

    /// Shared session with a shorter timeout than the 60 s default, so failures surface quickly.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 20
        return URLSession(configuration: configuration)
    }()

    init(baseURL: URL, token: String? = nil) {
        self.baseURL = baseURL
        self.token = token
    }

    // MARK: Request plumbing

    func url(_ path: String, _ query: [URLQueryItem] = []) -> URL {
        var components = URLComponents(string: baseURL.absoluteString + path) ?? URLComponents()
        if !query.isEmpty { components.queryItems = query }
        return components.url ?? baseURL
    }

    func perform(
        _ method: String,
        url: URL,
        body: RequestBody? = nil,
        headers: [String: String] = [:]
    ) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        // Only ever send the token to the instance it belongs to.
        if let token, url.host() == baseURL.host() {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }

        switch body {
        case .json(let object):
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: object)
        case .multipart(let parts):
            let boundary = "Boundary-\(UUID().uuidString)"
            request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
            request.httpBody = Self.multipartBody(parts, boundary: boundary)
        case nil:
            break
        }

        let (data, response) = try await Self.session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw APIError(message: "Invalid server response.")
        }
        if http.statusCode == 429 {
            throw APIError(message: Self.rateLimitMessage(for: http), status: 429)
        }
        guard (200..<300).contains(http.statusCode) else {
            let message = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String
            throw APIError(message: message ?? "Request failed (HTTP \(http.statusCode)).", status: http.statusCode)
        }
        return (data, http)
    }

    /// Builds a friendly "try again in …" message from the server's rate-limit headers.
    private static func rateLimitMessage(for response: HTTPURLResponse) -> String {
        var wait: TimeInterval?
        if let retry = response.value(forHTTPHeaderField: "Retry-After"), let seconds = TimeInterval(retry) {
            wait = seconds
        } else if let reset = response.value(forHTTPHeaderField: "X-RateLimit-Reset"),
                  let date = try? Date(reset, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) {
            wait = date.timeIntervalSinceNow
        }
        guard let wait, wait > 0 else {
            return "The server is limiting requests (Too Many Requests). Please wait a few minutes and try again."
        }
        let minutes = Int((wait / 60).rounded(.up))
        return "The server is limiting requests (Too Many Requests). Please try again in about \(max(minutes, 1)) minute(s)."
    }

    private static func multipartBody(_ parts: [MultipartPart], boundary: String) -> Data {
        var body = Data()
        for part in parts {
            body.append(Data("--\(boundary)\r\n".utf8))
            var disposition = "Content-Disposition: form-data; name=\"\(part.name)\""
            if let filename = part.filename { disposition += "; filename=\"\(filename)\"" }
            body.append(Data((disposition + "\r\n").utf8))
            if let mime = part.mimeType { body.append(Data("Content-Type: \(mime)\r\n".utf8)) }
            body.append(Data("\r\n".utf8))
            body.append(part.data)
            body.append(Data("\r\n".utf8))
        }
        body.append(Data("--\(boundary)--\r\n".utf8))
        return body
    }

    // MARK: Typed helpers

    func get<T: Decodable>(_ path: String, _ query: [URLQueryItem] = []) async throws -> T {
        try await send("GET", path, query: query)
    }

    func send<T: Decodable>(
        _ method: String,
        _ path: String,
        query: [URLQueryItem] = [],
        body: RequestBody? = nil,
        headers: [String: String] = [:]
    ) async throws -> T {
        let (data, _) = try await perform(method, url: url(path, query), body: body, headers: headers)
        return try JSONDecoder.mastodon.decode(T.self, from: data)
    }

    func sendVoid(_ method: String, _ path: String, query: [URLQueryItem] = [], body: RequestBody? = nil) async throws {
        _ = try await perform(method, url: url(path, query), body: body)
    }

    func page<T: Decodable>(_ path: String, _ query: [URLQueryItem] = []) async throws -> Page<T> {
        try await page(url: url(path, query))
    }

    func page<T: Decodable>(url: URL) async throws -> Page<T> {
        let (data, response) = try await perform("GET", url: url)
        let items = try JSONDecoder.mastodon.decode([T].self, from: data)
        return Page(items: items, next: Self.nextLink(in: response))
    }

    /// Extracts the `rel="next"` URL from a `Link` header.
    private static func nextLink(in response: HTTPURLResponse) -> URL? {
        guard let header = response.value(forHTTPHeaderField: "Link") else { return nil }
        for part in header.split(separator: ",") where part.contains("rel=\"next\"") {
            if let start = part.firstIndex(of: "<"), let end = part.firstIndex(of: ">"), start < end {
                return URL(string: String(part[part.index(after: start)..<end]))
            }
        }
        return nil
    }
}

func queryItem(_ name: String, _ value: String?) -> URLQueryItem? {
    value.map { URLQueryItem(name: name, value: $0) }
}

func queryItem(_ name: String, _ value: Bool) -> URLQueryItem {
    URLQueryItem(name: name, value: value ? "true" : "false")
}
