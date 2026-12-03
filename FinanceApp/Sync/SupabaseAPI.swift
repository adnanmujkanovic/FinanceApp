import Foundation
import Security
import CryptoKit

/// Supabase project settings come from Config/Local.xcconfig through Info.plist.
enum SupabaseConfig {
    static var host: String {
        (Bundle.main.object(forInfoDictionaryKey: "SupabaseHost") as? String)?
            .trimmingCharacters(in: .whitespaces) ?? ""
    }
    static var anonKey: String {
        (Bundle.main.object(forInfoDictionaryKey: "SupabaseAnonKey") as? String)?
            .trimmingCharacters(in: .whitespaces) ?? ""
    }
    static var isConfigured: Bool { !host.isEmpty && !host.hasPrefix("$(") && !anonKey.isEmpty && !anonKey.hasPrefix("$(") }
    static var baseURL: URL? { isConfigured ? URL(string: "https://\(host)") : nil }
}

struct APIError: LocalizedError {
    let status: Int
    let message: String
    var errorDescription: String? { status == 0 ? message : "\(message) (\(status))" }
}

enum SupabaseAPI {
    /// Sends one request. Throws APIError for non-2xx and for a missing configuration.
    static func send(
        _ method: String,
        path: String,
        query: [URLQueryItem] = [],
        body: Data? = nil,
        token: String? = nil,
        headers: [String: String] = [:]
    ) async throws -> Data {
        guard let base = SupabaseConfig.baseURL,
              var comps = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)
        else { throw APIError(status: 0, message: "Supabase is not configured") }
        if !query.isEmpty { comps.queryItems = query }
        guard let url = comps.url else { throw APIError(status: 0, message: "Bad URL") }

        var req = URLRequest(url: url, timeoutInterval: 30)
        req.httpMethod = method
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        // sb_publishable_ keys are not JWTs, so they go in `apikey` only; a legacy anon JWT may also be the bearer.
        if let bearer = token ?? (SupabaseConfig.anonKey.hasPrefix("eyJ") ? SupabaseConfig.anonKey : nil) {
            req.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
        }
        if body != nil { req.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        req.httpBody = body

        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw APIError(status: 0, message: "No response") }
        guard (200..<300).contains(http.statusCode) else {
            throw APIError(status: http.statusCode, message: errorMessage(from: data))
        }
        return data
    }

    private static func errorMessage(from data: Data) -> String {
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            for key in ["message", "msg", "error_description", "error"] {
                if let m = obj[key] as? String, !m.isEmpty { return m }
            }
        }
        return String(data: data, encoding: .utf8).map { String($0.prefix(200)) } ?? "Request failed"
    }
}

// MARK: - Dates and JSON

enum SyncCoding {
    private static let withFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let plain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    /// Always "Z" and millisecond precision, so it is safe in a query string (no "+").
    static func string(from date: Date) -> String { withFraction.string(from: date) }

    /// Postgres returns microseconds and "+00:00"; trim to milliseconds before parsing.
    static func date(from string: String) -> Date? {
        let trimmed = string.replacingOccurrences(of: #"(\.\d{3})\d+"#, with: "$1", options: .regularExpression)
        return withFraction.date(from: trimmed) ?? plain.date(from: trimmed)
    }

    static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.keyEncodingStrategy = .convertToSnakeCase
        e.dateEncodingStrategy = .custom { date, enc in
            var c = enc.singleValueContainer()
            try c.encode(string(from: date))
        }
        return e
    }

    static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        d.dateDecodingStrategy = .custom { dec in
            let c = try dec.singleValueContainer()
            let s = try c.decode(String.self)
            guard let date = date(from: s) else {
                throw DecodingError.dataCorruptedError(in: c, debugDescription: "Bad date \(s)")
            }
            return date
        }
        return d
    }
}

// MARK: - Keychain and nonce

enum Keychain {
    private static let service = Bundle.main.bundleIdentifier ?? "financeapp"

    static func set(_ value: String, for key: String) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    static func get(_ key: String) -> String? {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func remove(_ key: String) {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(q as CFDictionary)
    }
}

enum Nonce {
    static func random(length: Int = 32) -> String {
        let chars = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-._")
        var out = ""
        while out.count < length {
            var byte: UInt8 = 0
            guard SecRandomCopyBytes(kSecRandomDefault, 1, &byte) == errSecSuccess else { continue }
            if byte < UInt8(chars.count * (256 / chars.count)) { out.append(chars[Int(byte) % chars.count]) }
        }
        return out
    }

    static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
