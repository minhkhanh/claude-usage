import AppKit
import SwiftUI
import Combine

/// Menu bar item: [ring] 16%  [ring] 12%  — 5h session, then weekly.
@MainActor
final class StatusItemController: NSObject, NSPopoverDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let store: UsageStore
    private var cancellables = Set<AnyCancellable>()
    private var eventMonitor: Any?

    init(store: UsageStore) {
        self.store = store
        super.init()

        popover.behavior = .transient
        popover.animates = false
        popover.delegate = self
        popover.contentViewController = NSHostingController(
            rootView: PopoverView().environmentObject(store))

        if let button = item.button {
            button.target = self
            button.action = #selector(toggle)
            button.imagePosition = .noImage
        }
        store.$snapshot
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.render($0) }
            .store(in: &cancellables)
    }

    @objc private func toggle() {
        guard let button = item.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            store.refreshIfStale()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    private func render(_ s: UsageSnapshot) {
        guard let button = item.button else { return }
        let text: String
        if s.session == nil && s.weekly == nil {
            text = s.apiError == nil ? "…" : "⚠︎"
        } else {
            text = Fmt.percent(s.session?.percent)   // one number only: the 5h session
        }
        button.image = Self.nestedRings(outer: s.session?.percent, inner: s.weekly?.percent)
        button.imagePosition = .imageLeading
        button.imageHugsTitle = true
        button.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        button.title = text
        button.toolTip = """
        Vòng ngoài · Session 5h: \(Fmt.percent(s.session?.percent)) — reset sau \(Fmt.countdown(to: s.session?.resetsAt))
        Vòng trong · Tuần: \(Fmt.percent(s.weekly?.percent)) — reset sau \(Fmt.countdown(to: s.weekly?.resetsAt))
        """
    }

    /// Two concentric rings: outer = 5h session, inner = weekly.
    ///
    /// Follows the HIG for menu bar extras: monochrome by default using the label color
    /// of the menu bar's current appearance (the drawing handler runs per appearance,
    /// so it's right on light/dark/tinted menu bars). Color is only used as a signal:
    /// system orange ≥75%, system red ≥90%.
    private static func nestedRings(outer: Double?, inner: Double?) -> NSImage {
        let side: CGFloat = 18
        let img = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            let lw: CGFloat = 2.2
            let gap: CGFloat = 1.0
            let c = NSPoint(x: rect.midX, y: rect.midY)
            let rOuter = side / 2 - lw / 2
            let rInner = rOuter - lw - gap

            func color(_ p: Double?) -> NSColor {
                switch Severity(percent: p) {
                case .normal:   return .labelColor
                case .warning:  return .systemOrange
                case .critical: return .systemRed
                }
            }

            func draw(radius: CGFloat, percent: Double?) {
                let track = NSBezierPath()
                track.appendArc(withCenter: c, radius: radius, startAngle: 0, endAngle: 360)
                track.lineWidth = lw
                NSColor.labelColor.withAlphaComponent(0.22).setStroke()
                track.stroke()

                let p = min(max((percent ?? 0) / 100, 0), 1)
                guard p > 0 else { return }
                let arc = NSBezierPath()
                arc.appendArc(withCenter: c, radius: radius,
                              startAngle: 90, endAngle: 90 - 360 * p, clockwise: true)
                arc.lineWidth = lw
                arc.lineCapStyle = .round
                color(percent).setStroke()
                arc.stroke()
            }
            draw(radius: rOuter, percent: outer)
            draw(radius: rInner, percent: inner)
            return true
        }
        img.isTemplate = false
        return img
    }
}
