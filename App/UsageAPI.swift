import Foundation

/// Reads Claude Code's OAuth token from the login keychain.
///
/// We shell out to `/usr/bin/security` instead of using SecItem APIs: the item is
/// created by Claude Code through that tool, so its ACL already trusts it and
/// there is no "allow access" prompt (which would also come back after every rebuild).
/// We only ever READ the token — never refresh it, or Claude Code's refresh token
/// would be invalidated and it would get logged out.
enum Credentials {
    struct OAuth {
        var accessToken: String
        var expiresAt: Date?
        var plan: String?
    }

    enum Failure: LocalizedError {
        case notFound, malformed
        var errorDescription: String? {
            switch self {
            case .notFound:  return "Không tìm thấy đăng nhập Claude Code trong Keychain. Hãy chạy `claude` và đăng nhập."
            case .malformed: return "Không đọc được dữ liệu đăng nhập Claude Code."
            }
        }
    }

    static func load() throws -> OAuth {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        p.arguments = ["find-generic-password", "-s", "Claude Code-credentials", "-w"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()
        try p.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw Failure.notFound }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let o = json["claudeAiOauth"] as? [String: Any],
              let token = o["accessToken"] as? String
        else { throw Failure.malformed }

        let exp = (o["expiresAt"] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) }
        return OAuth(accessToken: token, expiresAt: exp, plan: o["subscriptionType"] as? String)
    }
}

/// Undocumented endpoint used by Claude Code's `/usage`. May change without notice.
enum UsageAPI {
    enum Failure: LocalizedError {
        case expired, unauthorized, rateLimited(retryAfter: TimeInterval?), http(Int), decode
        var errorDescription: String? {
            switch self {
            case .expired:       return "Token Claude Code đã hết hạn — mở Claude Code để làm mới."
            case .unauthorized:  return "Token bị từ chối (401) — mở Claude Code để đăng nhập lại."
            case .rateLimited:   return "Bị giới hạn tần suất (429), sẽ thử lại sau."
            case .http(let c):   return "Lỗi HTTP \(c)."
            case .decode:        return "Định dạng phản hồi đã thay đổi."
            }
        }
    }

    private struct Window: Decodable {
        var utilization: Double?
        var resets_at: String?
    }
    private struct Response: Decodable {
        var five_hour: Window?
        var seven_day: Window?
        var seven_day_opus: Window?
        var seven_day_sonnet: Window?
    }

    struct Result {
        var session, weekly, weeklyOpus, weeklySonnet: LimitWindow?
        var plan: String?
    }

    private static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let iso = ISO8601DateFormatter()

    private static func date(_ s: String?) -> Date? {
        guard let s else { return nil }
        return isoFrac.date(from: s) ?? iso.date(from: s)
    }

    private static func window(_ w: Window?) -> LimitWindow? {
        guard let w, let u = w.utilization else { return nil }
        return LimitWindow(percent: u, resetsAt: date(w.resets_at))
    }

    static func fetch() async throws -> Result {
        let cred = try Credentials.load()
        if let exp = cred.expiresAt, exp < .now { throw Failure.expired }

        var req = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage")!)
        req.setValue("Bearer \(cred.accessToken)", forHTTPHeaderField: "Authorization")
        req.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        req.setValue("claude-usage-menubar/0.1", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 20

        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        switch code {
        case 200: break
        case 401, 403: throw Failure.unauthorized
        case 429:
            let ra = (resp as? HTTPURLResponse)?.value(forHTTPHeaderField: "retry-after").flatMap(TimeInterval.init)
            throw Failure.rateLimited(retryAfter: ra)
        default: throw Failure.http(code)
        }

        guard let r = try? JSONDecoder().decode(Response.self, from: data) else { throw Failure.decode }
        return Result(session: window(r.five_hour), weekly: window(r.seven_day),
                      weeklyOpus: window(r.seven_day_opus), weeklySonnet: window(r.seven_day_sonnet),
                      plan: cred.plan)
    }
}
