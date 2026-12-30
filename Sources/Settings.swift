import ServiceManagement
import SwiftUI

// MARK: Design system

/// shadcn/ui's neutral theme, drawn natively: its greys, 1-point borders, corner radii and type
/// scale. Three things change throughout: Ember's orange is the primary colour, status colours
/// are the ones on the strip, and there is one row layout for every setting.
private enum UI {
    static func both(_ light: NSColor, _ dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light })
    }
    static func grey(_ v: CGFloat, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: v, green: v, blue: v, alpha: a) }
    static let background = both(grey(1), grey(0.04)), card = both(grey(1), grey(0.09))
    static let foreground = both(grey(0.04), grey(0.98)), mutedText = both(grey(0.42), grey(0.63))
    static let muted = both(grey(0.96), grey(0.15)), raised = both(grey(1), grey(0.27))
    static let border = both(grey(0.9), grey(1, 0.1)), input = both(grey(0.80), grey(1, 0.2))
    static let primary = both(Palette.p3(0.85, 0.38, 0.22), Palette.p3(0.95, 0.50, 0.32))
    static let good = both(Palette.p3(0.10, 0.48, 0.26), Palette.good), caution = both(Palette.p3(0.62, 0.36, 0.02), Palette.caution)
    /// The one filled button. Dark enough in light mode, and light enough in dark, to read its label.
    static let action = both(Palette.p3(0.72, 0.28, 0.13), Palette.p3(0.95, 0.50, 0.32)), onAction = both(grey(1), grey(0.06))
    static let danger = both(Palette.p3(0.78, 0.13, 0.13), Palette.p3(1, 0.47, 0.44))
    static let radius: CGFloat = 10, gap: CGFloat = 16
    static let label = Font.system(size: 13, weight: .medium), small = Font.system(size: 12)

    /// The strip's motion, for SwiftUI. nil with Reduce Motion on, which lands everything at once.
    static func ease(_ t: Double) -> Animation? { Motion.calm ? nil : .timingCurve(0.22, 1, 0.36, 1, duration: t) }
    static func settle(_ t: Double) -> Animation? { Motion.calm ? nil : .timingCurve(0.34, 1.35, 0.64, 1, duration: t) }     // a touch past, then back
}

private struct Card<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(UI.small.weight(.medium)).foregroundStyle(UI.mutedText).padding(.leading, 2).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) { content }
                .background(UI.card, in: RoundedRectangle(cornerRadius: UI.radius + 2))
                .overlay(RoundedRectangle(cornerRadius: UI.radius + 2).strokeBorder(UI.border))
                .shadow(color: .black.opacity(0.04), radius: 1, y: 1)
        }
    }
}

/// Every setting: an icon, a name, its status if it has one, a line on what it does, and its control
/// on the right. One that needs something else first is switched off, and says what it is waiting for.
private struct Row<Control: View>: View {
    let icon: String, name: String, detail: String
    var status: Badge? = nil, problem: String? = nil, waiting: String? = nil, last = false
    @ViewBuilder let control: Control
    private static var tile: CGFloat { 28 }
    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: icon).font(.system(size: 13, weight: .medium)).foregroundStyle(UI.foreground)
                .frame(width: Self.tile, height: Self.tile).background(UI.muted, in: RoundedRectangle(cornerRadius: 7)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(name).font(UI.label).foregroundStyle(UI.foreground).fixedSize()
                    if let status { status.id(status.text).transition(.scale(scale: 0.9).combined(with: .opacity)) }
                }
                .frame(height: 18).animation(UI.ease(Motion.open), value: status?.text)
                Text(problem ?? waiting ?? detail).font(UI.small).foregroundStyle(problem == nil ? UI.mutedText : UI.danger).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            control.disabled(waiting != nil)
        }
        .padding(.horizontal, UI.gap).padding(.vertical, 6)
        .animation(UI.ease(Motion.open), value: waiting)
        .overlay(alignment: .bottom) { if !last { UI.border.frame(height: 1).padding(.leading, UI.gap + Self.tile + 12) } }     // starts at the words, so a group reads as one
    }
}

private struct SwitchStyle: ToggleStyle {
    @Environment(\.isEnabled) private var ready
    func makeBody(configuration c: Configuration) -> some View {
        Button { c.isOn.toggle() } label: {
            Capsule().fill(c.isOn ? UI.primary : UI.input).frame(width: 34, height: 20)
                .overlay(alignment: c.isOn ? .trailing : .leading) {
                    Circle().fill(.white).shadow(color: .black.opacity(0.2), radius: 1, y: 0.5).frame(width: 16, height: 16).padding(2)
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain).opacity(ready ? 1 : 0.7).animation(UI.settle(Motion.open), value: c.isOn)
        .accessibilityRepresentation { Toggle(isOn: c.$isOn) { c.label } }
    }
}

/// shadcn's Tabs, as a choice between a few values.
private struct Choice<Value: Hashable>: View {
    let name: String, options: [(Value, String)]
    @Binding var value: Value
    @Namespace private var pill
    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { v, word in
                Button { value = v } label: {
                    Text(word).font(.system(size: 12, weight: .medium)).foregroundStyle(v == value ? UI.foreground : UI.mutedText)
                        .padding(.horizontal, 10).frame(height: 24)
                        .background { if v == value { RoundedRectangle(cornerRadius: 6).fill(UI.raised).shadow(color: .black.opacity(0.12), radius: 1, y: 0.5).matchedGeometryEffect(id: "pill", in: pill) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(v == value ? .isSelected : [])
            }
        }
        .animation(UI.ease(Motion.open), value: value)
        .padding(3).background(UI.muted, in: RoundedRectangle(cornerRadius: 9)).fixedSize()
        .accessibilityElement(children: .contain).accessibilityLabel(name)
    }
}

private struct OutlineButton: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 12, weight: .medium)).foregroundStyle(UI.foreground)
            .padding(.horizontal, 12).frame(height: 28)
            .background(c.isPressed ? UI.muted : UI.card, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(UI.border)).contentShape(Rectangle())
            .modifier(Press(down: c.isPressed))
    }
}

/// shadcn's default button, for the one thing a row wants you to do.
private struct FilledButton: ButtonStyle {
    @Environment(\.isEnabled) private var ready
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 12, weight: .semibold)).foregroundStyle(UI.onAction)
            .padding(.horizontal, 12).frame(height: 28).background(UI.action, in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
            .opacity(ready ? 1 : 0.6).modifier(Press(down: c.isPressed))
    }
}

/// Buttons give a little under the pointer: quick to go down, slower to come back.
private struct Press: ViewModifier {
    let down: Bool
    func body(content: Content) -> some View { content.scaleEffect(down ? 0.97 : 1).animation(UI.ease(down ? Motion.press : Motion.release), value: down) }
}

private struct Badge: View {
    let text: String, color: Color
    var body: some View {
        HStack(spacing: 6) { Circle().fill(color).frame(width: 6, height: 6); Text(text).font(.system(size: 11, weight: .medium)).foregroundStyle(UI.foreground) }
            .padding(.horizontal, 7).frame(height: 18).overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(UI.border)).fixedSize()
    }
}

private struct MascotView: NSViewRepresentable {
    let awake: Bool
    final class Box: NSView {
        let mascot = Mascot()
        override init(frame: NSRect) {
            super.init(frame: frame); wantsLayer = true
            mascot.setUp(px: 3); mascot.position = CGPoint(x: 24, y: 3); layer!.addSublayer(mascot)
        }
        required init?(coder: NSCoder) { fatalError() }
    }
    func makeNSView(context: Context) -> Box { Box(frame: NSRect(x: 0, y: 0, width: 48, height: 36)) }
    func updateNSView(_ v: Box, context: Context) { v.mascot.set(awake ? .awake : .asleep); if awake { v.mascot.hop(4) } }
}

// MARK: Settings

final class SettingsModel: ObservableObject {
    @Published var shown = true
    @Published var meetings = NextMeeting.on
    @Published var approvals = Approvals.on
    @Published var login = false
    @Published var banner = StripView.bannerSeconds
    @Published var esc = EscKey.allowed
    @Published var seen: Date?                  // when the plan limits last came in
    @Published var linked = LimitsReader.connected      // Claude Code has the plugin that saves them
    @Published var linking = false
    @Published var switching = false
    @Published var claude = false
    @Published var sessions = 0
    @Published var calendar = NextMeeting.access
    @Published var calendarCount = 0
    @Published var limitsProblem: String?
    @Published var approvalsProblem: String?
    @Published var loginProblem: String?
    var onShow: ((Bool) -> Void)?, onMeetings: ((Bool) -> Void)?, onPreview: (() -> Void)?, onTips: (() -> Void)?
    var calendars: () -> Int = { 0 }

    /// Read again each time the window comes forward: other things can change these too.
    func refresh() {
        meetings = NextMeeting.on; approvals = switching ? approvals : Approvals.on; login = SMAppService.mainApp.status == .enabled
        banner = StripView.bannerSeconds; esc = EscKey.allowed
        linked = LimitsReader.connected; calendar = NextMeeting.access; calendarCount = calendars()
        claude = FileManager.default.fileExists(atPath: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects").path)
        seen = (try? FileManager.default.attributesOfItem(atPath: LimitsReader.file.path)[.modificationDate]) as? Date
    }
    func seenSessions(_ n: Int) { if n != sessions { sessions = n } }
    func connectLimits() {
        linking = true; limitsProblem = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let problem = LimitsReader.connect()
            DispatchQueue.main.async { self.linking = false; self.limitsProblem = problem; self.refresh() }
        }
    }
    func setApprovals(_ on: Bool) {
        approvals = on; approvalsProblem = nil; switching = true
        DispatchQueue.global(qos: .userInitiated).async {
            let problem = Approvals.set(on)
            DispatchQueue.main.async { self.switching = false; self.approvalsProblem = problem; self.approvals = Approvals.on }
        }
    }
    func setLogin(_ on: Bool) {
        do { try on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister(); loginProblem = nil } catch { loginProblem = error.localizedDescription }
        login = SMAppService.mainApp.status == .enabled
    }
}

private struct SettingsView: View {
    @ObservedObject var m: SettingsModel

    var tallest: CGFloat? = nil         // scrolls on a screen too short for it

    private static func on(_ s: String) -> Badge { Badge(text: s, color: UI.good) }
    private static let off = Badge(text: "Not connected", color: UI.mutedText)
    private static let needsClaude = "Needs Claude Code first."
    private static func visit(_ s: String) { if let u = URL(string: s) { NSWorkspace.shared.open(u) } }

    private var claude: some View {
        let open = m.sessions == 0 ? "No sessions open" : m.sessions == 1 ? "1 session open" : "\(m.sessions) sessions open"
        return Row(icon: "terminal", name: "Claude Code", detail: m.claude ? "\(open) on this Mac. No sign-in needed." : "Use it once, and Ember finds it.",
                   status: m.claude ? Self.on("Connected") : Badge(text: "Not found", color: UI.mutedText)) {
            if !m.claude { Button("Get it…") { Self.visit("https://code.claude.com/docs/en/setup") }.buttonStyle(FilledButton()) }
        }
    }
    private var limits: some View {
        let min = m.seen.map { Int(-$0.timeIntervalSinceNow / 60) }, live = min.map { $0 < 30 } ?? false
        let age = min.map { $0 < 120 ? "\($0)m old" : $0 < 2880 ? "\($0 / 60)h old" : "\($0 / 1440)d old" }
        let asks = !m.linked && !live
        return Row(icon: "gauge", name: "Plan limits", detail: asks ? "Adds a small plugin to Claude Code." : live ? "How much is used, and whether it will last."
                    : age == nil ? "Shows up after Claude's next reply in a new session." : "Updates when you use Claude Code on this Mac.",
                   status: asks ? Self.off : live ? Self.on("Live") : Badge(text: age ?? "Waiting", color: UI.caution), problem: m.limitsProblem, waiting: asks && !m.claude ? Self.needsClaude : nil) {
            if asks { Button(m.linking ? "Connecting…" : "Connect") { m.connectLimits() }.buttonStyle(FilledButton()).disabled(m.linking) }
        }
    }
    private var calendar: some View {
        let count = m.calendarCount == 1 ? "1 calendar" : "\(m.calendarCount) calendars"
        return Row(icon: "calendar", name: "Calendar", detail: m.calendar == .given ? "\(count). Missing Google or Outlook?" : m.calendar == .never ? "For a countdown and a Join button." : "Turn on Ember under Calendars.",
                   status: m.calendar == .given ? Self.on("Connected") : m.calendar == .never ? Self.off : Badge(text: "Blocked", color: UI.caution)) {
            switch m.calendar {
            case .given: Button("Add account…") { Self.visit("x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension") }
            case .never: Button("Connect") { m.meetings = true; NextMeeting.on = true; m.onMeetings?(true) }.buttonStyle(FilledButton())
            case .refused: Button("Open Settings…") { Self.visit("x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") }.buttonStyle(FilledButton())
            }
        }
    }

    var body: some View {
        if let tallest { ScrollView { content }.frame(width: 480, height: tallest).background(UI.background) } else { content.fixedSize() }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                MascotView(awake: m.shown).frame(width: 48, height: 36).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ember").font(.system(size: 17, weight: .semibold)).foregroundStyle(UI.foreground)
                    Text(m.shown ? "On your Touch Bar" : "Hidden. Your usual controls are back.").font(UI.small).foregroundStyle(UI.mutedText)
                }
                Spacer()
                Toggle("Show Ember on the Touch Bar", isOn: .init(get: { m.shown }, set: { m.shown = $0; m.onShow?($0) }))
            }
            Card(title: "Claude") {
                claude
                limits
                Row(icon: "bell", name: "“Claude needs you” stays for", detail: "After that, tap the mascot to see it.") {
                    Choice(name: "Message stays for", options: [(10, "10s"), (20, "20s"), (60, "1m")], value: .init(get: { m.banner }, set: { m.banner = $0; StripView.bannerSeconds = $0 }))
                }
                Row(icon: "touchid", name: "Approve with Touch ID", detail: "For short commands. Adds a hook to Claude Code.", problem: m.approvalsProblem,
                    waiting: m.claude || m.approvals ? nil : Self.needsClaude, last: true) {
                    Toggle("Approve with Touch ID", isOn: .init(get: { m.approvals }, set: { m.setApprovals($0) })).disabled(m.switching)
                }
            }
            Card(title: "Meetings") {
                calendar
                Row(icon: "video", name: "Next meeting", detail: "From an hour before, until you join.", waiting: m.calendar == .given ? nil : "Needs your calendar first.", last: true) {
                    Toggle("Next meeting", isOn: .init(get: { m.meetings && m.calendar == .given }, set: { m.meetings = $0; NextMeeting.on = $0; m.onMeetings?($0) }))
                }
            }
            Card(title: "General") {
                if Strip.needsEsc {
                    Row(icon: "escape", name: "Esc key", detail: m.esc ? "Ember presses Esc for you." : "Needs Accessibility access to press Esc.", status: m.esc ? Self.on("Allowed") : Badge(text: "Not allowed", color: UI.caution)) {
                        if !m.esc { Button("Allow…") { CGRequestPostEventAccess() }.buttonStyle(FilledButton()) }
                    }
                }
                Row(icon: "power", name: "Open at login", detail: "Start Ember when you log in to this Mac.", problem: m.loginProblem, last: true) {
                    Toggle("Open at login", isOn: .init(get: { m.login }, set: { m.setLogin($0) }))
                }
            }
            HStack(spacing: 8) {
                Button("Preview reactions") { m.onPreview?() }
                Button("Show tips") { m.onTips?() }
                Spacer()
                Text("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")").font(.system(size: 11)).foregroundStyle(UI.mutedText)
            }
        }
        .toggleStyle(SwitchStyle()).buttonStyle(OutlineButton())
        .padding(.horizontal, 24).padding(.top, 38).padding(.bottom, 16).frame(width: 480)
        .background(UI.background)
    }
}

final class SettingsWindow: NSObject, NSWindowDelegate {
    let model = SettingsModel()
    private var window: NSWindow?

    func open() {
        model.refresh()
        if window == nil {
            var host = NSHostingView(rootView: SettingsView(m: model)); let room = (NSScreen.main?.visibleFrame.height ?? 800) - 24
            if host.fittingSize.height > room { host = NSHostingView(rootView: SettingsView(m: model, tallest: room)) }
            if #available(macOS 13.3, *) { host.safeAreaRegions = [] }       // the title bar is part of the design
            let w = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = "Ember Settings"; w.titleVisibility = .hidden; w.titlebarAppearsTransparent = true; w.isMovableByWindowBackground = true
            w.backgroundColor = NSColor(UI.background)
            w.contentView = host; w.isReleasedWhenClosed = false; w.delegate = self; w.center(); window = w
        }
        NSApp.activate(ignoringOtherApps: true); window!.makeKeyAndOrderFront(nil)
    }
    func windowDidBecomeKey(_ n: Notification) { model.refresh() }
}
