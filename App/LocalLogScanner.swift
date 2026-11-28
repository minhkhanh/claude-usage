import Foundation

/// Incrementally scans Claude Code transcripts (~/.claude/projects/**/*.jsonl) for
/// assistant messages with `usage`, de-duplicated by message id + request id
/// (streaming writes several lines per message).
///
/// Only files modified within the last `windowDays` are read; each file is
/// remembered by byte offset so later scans only parse appended lines.
actor LocalLogScanner {
    private struct Record {
        var day: Date
        var model: String
        var project: String
        var tokens: TokenTotals
    }

    private struct FileState {
        var offset: UInt64
        var records: [String: Record]   // dedupe key → record
    }

    private let windowDays = 8
    private var files: [String: FileState] = [:]

    private var roots: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        var r = [home.appendingPathComponent(".claude/projects"),
                 home.appendingPathComponent(".config/claude/projects")]
        if let env = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] {
            r.append(URL(fileURLWithPath: env).appendingPathComponent("projects"))
        }
        return r
    }

    func scan() -> LocalStats {
        let cal = Calendar.current
        let cutoff = cal.date(byAdding: .day, value: -windowDays, to: cal.startOfDay(for: .now))!
        var seen = Set<String>()

        for root in roots {
            guard let en = FileManager.default.enumerator(
                at: root, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
                options: [.skipsHiddenFiles]) else { continue }
            for case let url as URL in en where url.pathExtension == "jsonl" {
                let vals = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
                guard let mod = vals?.contentModificationDate, mod >= cutoff else { continue }
                let size = UInt64(vals?.fileSize ?? 0)
                seen.insert(url.path)
                ingest(url: url, size: size, cutoff: cutoff)
            }
        }
        files = files.filter { seen.contains($0.key) }
        return aggregate()
    }

    private func ingest(url: URL, size: UInt64, cutoff: Date) {
        var state = files[url.path] ?? FileState(offset: 0, records: [:])
        if size < state.offset { state = FileState(offset: 0, records: [:]) } // truncated/rewritten
        guard size > state.offset, let fh = try? FileHandle(forReadingFrom: url) else {
            files[url.path] = state; return
        }
        defer { try? fh.close() }
        try? fh.seek(toOffset: state.offset)
        guard let data = try? fh.readToEnd(), !data.isEmpty else { files[url.path] = state; return }

        // Only consume complete lines; a partial last line is re-read next time.
        guard let lastNL = data.lastIndex(of: UInt8(ascii: "\n")) else { files[url.path] = state; return }
        let complete = data[data.startIndex...lastNL]
        state.offset += UInt64(complete.count)

        let marker = Data("\"output_tokens\"".utf8)
        for line in complete.split(separator: UInt8(ascii: "\n")) where line.range(of: marker) != nil {
            guard let (key, rec) = Self.parse(Data(line)), rec.day >= cutoff else { continue }
            state.records[key] = rec
        }
        files[url.path] = state
    }

    private static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static func parse(_ line: Data) -> (String, Record)? {
        guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let msg = obj["message"] as? [String: Any],
              let usage = msg["usage"] as? [String: Any],
              let ts = (obj["timestamp"] as? String).flatMap(isoFrac.date(from:))
        else { return nil }
        let model = msg["model"] as? String ?? "unknown"
        if model == "<synthetic>" { return nil }

        func int(_ k: String) -> Int { (usage[k] as? NSNumber)?.intValue ?? 0 }
        let t = TokenTotals(input: int("input_tokens"), output: int("output_tokens"),
                            cacheCreation: int("cache_creation_input_tokens"),
                            cacheRead: int("cache_read_input_tokens"))
        let id = msg["id"] as? String ?? UUID().uuidString
        let key = id + ":" + (obj["requestId"] as? String ?? "")
        let project = (obj["cwd"] as? String).map { URL(fileURLWithPath: $0).lastPathComponent } ?? "unknown"
        return (key, Record(day: Calendar.current.startOfDay(for: ts), model: model,
                            project: project, tokens: t))
    }

    private func aggregate() -> LocalStats {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        let start7 = cal.date(byAdding: .day, value: -6, to: today)!

        // Global dedupe: the same message can appear in a parent and a resumed session file.
        var all: [String: Record] = [:]
        for f in files.values { all.merge(f.records) { a, _ in a } }

        var stats = LocalStats()
        var perDay: [Date: TokenTotals] = [:]
        var perModel: [String: TokenTotals] = [:]
        var perProject: [String: TokenTotals] = [:]

        for r in all.values where r.day >= start7 {
            perDay[r.day, default: .init()] = perDay[r.day, default: .init()] + r.tokens
            perModel[r.model, default: .init()] = perModel[r.model, default: .init()] + r.tokens
            perProject[r.project, default: .init()] = perProject[r.project, default: .init()] + r.tokens
            if r.day == today { stats.messagesToday += 1 }
        }
        stats.today = perDay[today] ?? .init()
        stats.last7Days = (0..<7).map { i in
            let d = cal.date(byAdding: .day, value: i, to: start7)!
            return DayTotals(day: d, tokens: perDay[d] ?? .init())
        }
        stats.byModel7d = perModel.map { NamedTotals(name: $0.key, tokens: $0.value) }
            .sorted { $0.tokens.total > $1.tokens.total }
        stats.byProject7d = perProject.map { NamedTotals(name: $0.key, tokens: $0.value) }
            .sorted { $0.tokens.total > $1.tokens.total }
        return stats
    }
}
