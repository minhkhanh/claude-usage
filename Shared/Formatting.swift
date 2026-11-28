import SwiftUI

enum Fmt {
    static func tokens(_ n: Int) -> String {
        let d = Double(n)
        switch d {
        case 1_000_000_000...: return String(format: "%.1fB", d / 1e9)
        case 1_000_000...:     return String(format: "%.1fM", d / 1e6)
        case 1_000...:         return String(format: "%.1fK", d / 1e3)
        default:               return "\(n)"
        }
    }

    static func percent(_ p: Double?) -> String {
        guard let p else { return "–" }
        return "\(Int(p.rounded()))%"
    }

    /// "2h 13m", "3d 4h", "12m"
    static func countdown(to date: Date?, now: Date = .now) -> String {
        guard let date else { return "–" }
        let s = max(0, Int(date.timeIntervalSince(now)))
        let d = s / 86400, h = (s % 86400) / 3600, m = (s % 3600) / 60
        if d > 0 { return "\(d)d \(h)h" }
        if h > 0 { return "\(h)h \(m)m" }
        return "\(m)m"
    }

    static func shortModel(_ m: String) -> String {
        m.replacingOccurrences(of: "claude-", with: "")
    }
}

enum Severity {
    case normal, warning, critical

    init(percent: Double?) {
        let p = percent ?? 0
        self = p >= 90 ? .critical : (p >= 75 ? .warning : .normal)
    }

    var color: Color {
        switch self {
        case .normal:   return Color(red: 0.20, green: 0.70, blue: 0.45)
        case .warning:  return Color(red: 0.95, green: 0.60, blue: 0.10)
        case .critical: return Color(red: 0.90, green: 0.25, blue: 0.25)
        }
    }
}

/// Progress ring used in popover + widget.
struct RingView: View {
    var percent: Double?
    var lineWidth: CGFloat = 6

    var body: some View {
        let p = min(max((percent ?? 0) / 100, 0), 1)
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.25), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: p)
                .stroke(Severity(percent: percent).color,
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}
