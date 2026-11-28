import SwiftUI
import Charts
import ServiceManagement

struct PopoverView: View {
    @EnvironmentObject var store: UsageStore
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        let s = store.snapshot
        VStack(alignment: .leading, spacing: 14) {
            header(s)
            limits(s)
            if let err = s.apiError {
                Label(err, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            if let local = s.local { localSection(local) }
            Divider()
            footer(s)
        }
        .padding(16)
        .frame(width: 340)
    }

    // MARK: sections

    private func header(_ s: UsageSnapshot) -> some View {
        HStack {
            Text("Claude Usage").font(.headline)
            if let plan = s.plan {
                Text(plan.capitalized)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.quaternary, in: Capsule())
            }
            Spacer()
            Button { Task { await store.refreshAll() } } label: {
                Image(systemName: "arrow.clockwise")
                    .rotationEffect(.degrees(store.isRefreshing ? 360 : 0))
                    .animation(store.isRefreshing ? .linear(duration: 1).repeatForever(autoreverses: false) : .default,
                               value: store.isRefreshing)
            }
            .buttonStyle(.borderless)
            .help("Làm mới")
        }
    }

    private func limits(_ s: UsageSnapshot) -> some View {
        VStack(spacing: 10) {
            LimitRow(title: "Session 5 giờ", window: s.session)
            LimitRow(title: "Tuần (tất cả model)", window: s.weekly)
            if let o = s.weeklyOpus { LimitRow(title: "Tuần — Opus", window: o) }
            if let so = s.weeklySonnet { LimitRow(title: "Tuần — Sonnet", window: so) }
        }
    }

    private func localSection(_ l: LocalStats) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Hôm nay").font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(Fmt.tokens(l.today.total)) tokens · \(l.messagesToday) lượt")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            Chart(l.last7Days) { d in
                BarMark(x: .value("Ngày", d.day, unit: .day),
                        y: .value("Tokens", d.tokens.total))
                .foregroundStyle(Calendar.current.isDateInToday(d.day) ? Color.accentColor : Color.accentColor.opacity(0.45))
                .cornerRadius(3)
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) { _ in
                    AxisValueLabel(format: .dateTime.weekday(.narrow))
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { v in
                    AxisGridLine()
                    AxisValueLabel { if let n = v.as(Int.self) { Text(Fmt.tokens(n)) } }
                }
            }
            .frame(height: 90)

            breakdown(title: "Model (7 ngày)", items: l.byModel7d.prefix(4), name: Fmt.shortModel)
            breakdown(title: "Project (7 ngày)", items: l.byProject7d.prefix(5), name: { $0 })
        }
    }

    private func breakdown(title: String, items: ArraySlice<NamedTotals>, name: @escaping (String) -> String) -> some View {
        let maxTotal = items.first?.tokens.total ?? 1
        return VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ForEach(Array(items)) { it in
                HStack(spacing: 8) {
                    Text(name(it.name)).font(.caption).lineLimit(1).frame(width: 120, alignment: .leading)
                    GeometryReader { g in
                        Capsule().fill(Color.accentColor.opacity(0.6))
                            .frame(width: max(2, g.size.width * Double(it.tokens.total) / Double(max(maxTotal, 1))))
                    }
                    .frame(height: 6)
                    Text(Fmt.tokens(it.tokens.total)).font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary).frame(width: 48, alignment: .trailing)
                }
            }
            if items.isEmpty { Text("Chưa có dữ liệu").font(.caption).foregroundStyle(.tertiary) }
        }
    }

    private func footer(_ s: UsageSnapshot) -> some View {
        HStack {
            Toggle("Mở khi đăng nhập", isOn: $launchAtLogin)
                .toggleStyle(.checkbox).font(.caption)
                .onChange(of: launchAtLogin) { _, on in
                    do { on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() }
                    catch { launchAtLogin = SMAppService.mainApp.status == .enabled }
                }
            Spacer()
            if let t = s.apiUpdatedAt {
                Text(t, style: .relative).font(.caption2).foregroundStyle(.tertiary)
            }
            Button("Thoát") { NSApp.terminate(nil) }
                .buttonStyle(.borderless).font(.caption)
        }
    }
}

struct LimitRow: View {
    var title: String
    var window: LimitWindow?

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RingView(percent: window?.percent, lineWidth: 5)
                Text(Fmt.percent(window?.percent))
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
            }
            .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.medium))
                ProgressView(value: min((window?.percent ?? 0) / 100, 1))
                    .tint(Severity(percent: window?.percent).color)
                Text(resetText).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var resetText: String {
        guard let r = window?.resetsAt else { return "—" }
        return "Reset sau \(Fmt.countdown(to: r)) · \(r.formatted(.dateTime.weekday(.abbreviated).hour().minute()))"
    }
}
