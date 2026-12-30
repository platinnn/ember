import AppKit
import ServiceManagement

private let itemID = NSTouchBarItem.Identifier("local.ember.strip"), trayID = NSTouchBarItem.Identifier("local.ember.tray")

final class App: NSObject, NSApplicationDelegate, NSTouchBarDelegate, NSMenuDelegate {
    private let strip = StripView(frame: .zero), store = UsageStore(), meetings = NextMeeting(), limits = LimitsReader(), asks = Asks(), bar = NSTouchBar(), settings = SettingsWindow()
    private lazy var root = StripRoot(strip)
    private var menuIcon: NSStatusItem!
    private var tray: NSCustomTouchBarItem!
    private var shown = false

    private typealias Presence = @convention(c) (NSString, Bool) -> Void
    private typealias Flag = @convention(c) (Bool) -> Void
    private func dfr(_ name: String) -> UnsafeMutableRawPointer? {
        dlsym(dlopen("/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation", RTLD_NOW), name)
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        guard Strip.width != nil else {
            let a = NSAlert(); a.messageText = "This Mac has no Touch Bar"
            a.informativeText = "Ember needs a MacBook Pro with a Touch Bar."; a.runModal(); NSApp.terminate(nil); return
        }
        bar.delegate = self; bar.defaultItemIdentifiers = [itemID]
        root.esc.onBlocked = { [weak self] in self?.stepAside() }
        settings.model.onShow = { [weak self] in $0 ? self?.show() : self?.hide() }
        settings.model.onMeetings = { [weak self] in $0 ? self?.meetings.connect { self?.settings.model.refresh() } : self?.meetings.stop() }
        settings.model.calendars = { [weak self] in self?.meetings.calendars ?? 0 }
        settings.model.onPreview = { [weak self] in if self?.shown == false { self?.show() }; self?.strip.preview() }
        settings.model.onTips = { [weak self] in if self?.shown == false { self?.show() }; self?.strip.tips() }
        store.onChange = { [weak self] in self?.strip.update($0); self?.settings.model.seenSessions($0.sessions.count) }

        if let f = dfr("DFRSystemModalShowsCloseBoxWhenFrontMost") { unsafeBitCast(f, to: Flag.self)(false) }
        if Strip.pretend == nil {           // a copy in a window must leave the real strip alone
            tray = NSCustomTouchBarItem(identifier: trayID)
            tray.view = NSButton(image: NSImage(systemSymbolName: "flame.fill", accessibilityDescription: "Show Ember")!, target: self, action: #selector(show))
            NSTouchBarItem.addSystemTrayItem(tray)
            if let f = dfr("DFRElementSetControlStripPresenceForIdentifier") { unsafeBitCast(f, to: Presence.self)(trayID.rawValue as NSString, true) }
        }

        menuIcon = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        menuIcon.button?.image = NSImage(systemSymbolName: "flame.fill", accessibilityDescription: "Ember")
        menuIcon.menu = NSMenu(); menuIcon.menu!.delegate = self

        // macOS can take the strip back, across sleep for one, and still report it as showing. Asking
        // again brings it back, and changes nothing if it never left.
        for n in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.stay(after: 1) }
        }
        DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in self?.stay(after: 1) }
        Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in self?.stay() }
        limits.onChange = { [weak self] in self?.strip.update(limits: $0) }
        meetings.onChange = { [weak self] in self?.strip.update(meeting: $0) }
        asks.onChange = { [weak self] in self?.strip.update(asks: $0) }
        asks.onMissed = { [weak self] in self?.strip.missed($0) }
        strip.onAllow = { [weak self] in self?.asks.allow($0) }
        strip.onJoin = { [weak self] in self?.meetings.joined() }
        NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in self?.strip.newDay() }
        strip.newDay()
        asks.start(); UsageStore.tidy()
        _ = Feedback.shared             // load the sounds now, so the first tap is not late
        show(); store.start()
        if ProcessInfo.processInfo.environment["EMBER_SAMPLE"] != nil {   // layout check with made-up values
            let bad = ProcessInfo.processInfo.environment["EMBER_SAMPLE"] == "2"
            strip.update(meeting: .init(title: "Design review", when: bad ? "4m" : "12m", soon: bad, tint: .systemPurple, join: bad ? URL(string: "https://meet.google.com/") : nil))
            strip.update(limits: PlanLimits(fiveHour: .init(used: bad ? 93 : 42, resets: Date() + 3000, length: 18000), week: .init(used: bad ? 91 : 48, resets: Date() + (bad ? 40000 : 400000), length: 604800), seen: bad ? Date() - 7200 : Date()))
        } else { meetings.start(); limits.start() }
        if CommandLine.arguments.contains("--settings") { settings.open() }
        if CommandLine.arguments.contains("--preview") { DispatchQueue.main.asyncAfter(deadline: .now() + 6) { self.strip.preview() } }
    }

    func touchBar(_ t: NSTouchBar, makeItemForIdentifier id: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        guard id == itemID else { return nil }
        let item = NSCustomTouchBarItem(identifier: id); item.view = root; return item
    }

    @objc func show() {
        shown = true; settings.model.shown = true
        if Strip.pretend == nil { NSTouchBar.presentSystemModalTouchBar(bar, placement: 1, systemTrayItemIdentifier: trayID) }
        else { window.orderFrontRegardless() }
    }
    @objc func hide() {
        shown = false; settings.model.shown = false
        if Strip.pretend == nil { NSTouchBar.dismissSystemModalTouchBar(bar) } else { window.orderOut(nil) }
    }
    @objc private func openSettings() { settings.open() }
    /// Opening Ember again is what people try when something looks wrong, so it always comes back.
    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows: Bool) -> Bool { show(); settings.open(); return false }

    private func stay(after wait: Double = 0) {
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self, self.shown, Strip.pretend == nil, !self.strip.busy, !Self.promptUp else { return }
            NSTouchBar.presentSystemModalTouchBar(self.bar, placement: 1, systemTrayItemIdentifier: trayID)
        }
    }
    /// macOS's own password and Touch ID prompts use the strip too, and must not be covered.
    private static var promptUp: Bool {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return windows.contains { ["coreautha", "SecurityAgent", "LocalAuthenticationRemoteService"].contains($0[kCGWindowOwnerName as String] as? String ?? "") }
    }

    /// The strip in a window at its true size in points, for checking a Touch Bar you do not have.
    private lazy var window: NSWindow = {
        let w = NSWindow(contentRect: root.frame, styleMask: .borderless, backing: .buffered, defer: false)
        w.contentView = root; w.level = .floating; w.isMovableByWindowBackground = true; w.center(); return w
    }()

    /// Until macOS lets Ember press Esc, a tap on it brings back the system's own. Ember returns
    /// by itself once access is given.
    private func stepAside() {
        hide(); var left = 120
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] t in
            left -= 1
            if EscKey.allowed { t.invalidate(); self?.show() } else if left == 0 || self?.shown == true { t.invalidate() }
        }
    }

    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems()
        m.addItem(withTitle: shown ? "Show System Controls" : "Show Ember", action: shown ? #selector(hide) : #selector(show), keyEquivalent: "").target = self
        m.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        m.addItem(.separator())
        m.addItem(withTitle: "Quit Ember", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    func applicationWillTerminate(_ n: Notification) { hide() }
}

if CommandLine.arguments.contains("--status") {                                                             // for bug reports
    print("Ember \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] ?? "?"), macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
    print("Touch Bar: \(Strip.width.map { "\(Int($0)) points" } ?? "none")\nCalendar: \(UserDefaults.standard.string(forKey: "calendarAccess") ?? "not known yet")\nPlan limits: \(LimitsReader.connected ? "connected" : "not connected")\nTouch ID approvals: \(Approvals.on ? "on" : "off")")
    exit(0)
}
if CommandLine.arguments.contains("--not-at-login") { try? SMAppService.mainApp.unregister(); exit(0) }    // for uninstall.sh
// Two copies cannot share the strip: when one quits, macOS clears it for both.
if Strip.pretend == nil, let id = Bundle.main.bundleIdentifier, NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: { $0.processIdentifier != getpid() }) {
    print("Ember is already running. Quit it first."); exit(0)
}
let app = NSApplication.shared, delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
