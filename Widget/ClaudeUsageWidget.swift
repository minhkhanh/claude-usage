import WidgetKit
import SwiftUI

struct UsageEntry: TimelineEntry {
    var date: Date
    var snapshot: UsageSnapshot?
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> UsageEntry {
        UsageEntry(date: .now, snapshot: .preview)
    }

    func getSnapshot(in context: Context, completion: @escaping (UsageEntry) -> Void) {
        completion(UsageEntry(date: .now, snapshot: context.isPreview ? .preview : SharedStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<UsageEntry>) -> Void) {
        // The app pushes reloads when data changes; this is only a fallback so countdowns stay fresh.
        let entry = UsageEntry(date: .now, snapshot: SharedStore.load())
        completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(15 * 60))))
    }
}

struct WidgetRing: View {
    var title: String
    var window: LimitWindow?

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                RingView(percent: window?.percent, lineWidth: 6)
                Text(Fmt.percent(window?.percent))
                    .font(.system(size: 14, weight: .bold).monospacedDigit())
                    .minimumScaleFactor(0.6)
            }
            .frame(width: 54, height: 54)
            Text(title).font(.caption2.weight(.semibold))
            if let r = window?.resetsAt {
                Text(r, style: .relative)
                    .font(.system(size: 9)).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
    }
}

struct ClaudeUsageWidgetView: View {
    @Environment(\.widgetFamily) var family
    var entry: UsageEntry

    var body: some View {
        if let s = entry.snapshot {
            switch family {
            case .systemSmall: small(s)
            default: medium(s)
            }
        } else {
            VStack(spacing: 6) {
                Image(systemName: "sparkles")
                Text("Mở Claude Usage để tải dữ liệu").font(.caption).multilineTextAlignment(.center)
            }
        }
    }

    private func small(_ s: UsageSnapshot) -> some View {
        HStack(spacing: 10) {
            WidgetRing(title: "5 giờ", window: s.session)
            WidgetRing(title: "Tuần", window: s.weekly)
        }
    }

    private func medium(_ s: UsageSnapshot) -> some View {
        HStack(spacing: 14) {
            small(s)
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                Text("Hôm nay").font(.caption.weight(.semibold))
                Text(Fmt.tokens(s.local?.today.total ?? 0))
                    .font(.title3.weight(.bold).monospacedDigit())
                miniBars(s.local?.last7Days ?? [])
                if let m = s.local?.byModel7d.first {
                    Text("Top: \(Fmt.shortModel(m.name))")
                        .font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func miniBars(_ days: [DayTotals]) -> some View {
        let mx = max(days.map(\.tokens.total).max() ?? 1, 1)
        return HStack(alignment: .bottom, spacing: 3) {
            ForEach(days) { d in
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Color.accentColor.opacity(Calendar.current.isDateInToday(d.day) ? 1 : 0.45))
                    .frame(width: 8, height: max(2, 30 * Double(d.tokens.total) / Double(mx)))
            }
        }
        .frame(height: 30, alignment: .bottom)
    }
}

@main
struct ClaudeUsageWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ClaudeUsageWidget", provider: Provider()) { entry in
            ClaudeUsageWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Claude Usage")
        .description("Quota session 5 giờ và theo tuần của gói Claude.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

extension UsageSnapshot {
    static var preview: UsageSnapshot {
        var s = UsageSnapshot()
        s.session = LimitWindow(percent: 42, resetsAt: .now.addingTimeInterval(7200))
        s.weekly = LimitWindow(percent: 18, resetsAt: .now.addingTimeInterval(86400 * 3))
        return s
    }
}
