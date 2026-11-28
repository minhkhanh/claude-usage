import Foundation

/// One rate-limit window (5-hour session, weekly, ...).
struct LimitWindow: Codable, Equatable {
    var percent: Double          // 0...100
    var resetsAt: Date?
}

/// Token totals for one bucket (a day, a model, a project).
struct TokenTotals: Codable, Equatable {
    var input: Int = 0
    var output: Int = 0
    var cacheCreation: Int = 0
    var cacheRead: Int = 0

    var total: Int { input + output + cacheCreation + cacheRead }

    static func + (a: TokenTotals, b: TokenTotals) -> TokenTotals {
        TokenTotals(input: a.input + b.input, output: a.output + b.output,
                    cacheCreation: a.cacheCreation + b.cacheCreation,
                    cacheRead: a.cacheRead + b.cacheRead)
    }
}

struct NamedTotals: Codable, Equatable, Identifiable {
    var name: String
    var tokens: TokenTotals
    var id: String { name }
}

struct DayTotals: Codable, Equatable, Identifiable {
    var day: Date               // start of day, local time
    var tokens: TokenTotals
    var id: Date { day }
}

/// Local stats computed from ~/.claude/projects/**/*.jsonl
struct LocalStats: Codable, Equatable {
    var today = TokenTotals()
    var last7Days: [DayTotals] = []        // oldest → newest, always 7 entries
    var byModel7d: [NamedTotals] = []      // sorted desc
    var byProject7d: [NamedTotals] = []    // sorted desc
    var messagesToday = 0
}

/// Everything the menu bar + widget need. Written by the app, read by the widget.
struct UsageSnapshot: Codable, Equatable {
    var session: LimitWindow?              // five_hour
    var weekly: LimitWindow?               // seven_day
    var weeklyOpus: LimitWindow?
    var weeklySonnet: LimitWindow?
    var plan: String?
    var apiUpdatedAt: Date?
    var apiError: String?
    var local: LocalStats?
    var localUpdatedAt: Date?
}

enum SharedStore {
    static var groupID: String? {
        Bundle.main.object(forInfoDictionaryKey: "AppGroupID") as? String
    }

    static var fileURL: URL? {
        guard let id = groupID,
              let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)
        else { return nil }
        return dir.appendingPathComponent("snapshot.json")
    }

    static let encoder: JSONEncoder = {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e
    }()
    static let decoder: JSONDecoder = {
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d
    }()

    static func save(_ s: UsageSnapshot) {
        guard let url = fileURL, let data = try? encoder.encode(s) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    static func load() -> UsageSnapshot? {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(UsageSnapshot.self, from: data)
    }
}
