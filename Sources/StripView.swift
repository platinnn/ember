import AppKit

/// The whole strip. One readout explains whatever the ribbon is showing.
///
///   mascot + session pips | readout | token ribbon | next meeting | plan limits | brightness  volume
///
/// The ribbon takes whatever width the optional pieces leave, always ending at "now".
final class StripView: NSView {
    enum Control { case brightness, volume }
    enum Mode: Equatable { case ribbon, sessions, waiting, slider(Control) }
    /// Everything that acts like a button. The chart and sliders are not targets: they track the finger.
    enum Target: Equatable { case mascot, readout, banner, allow, session(Int), back, next, meeting, fiveHour, week, brightness, volume, minus, plus, mute }

    static let size = NSSize(width: 1004, height: 30)   // the same on every Mac; see Strip
    /// How long "Claude needs you" stays before only the mascot waves. 0 keeps it up.
    static var bannerSeconds: Double {
        get { UserDefaults.standard.object(forKey: "bannerSeconds") as? Double ?? 20 }
        set { UserDefaults.standard.set(newValue, forKey: "bannerSeconds") }
    }
    private let slots = UsageStore.slots, readoutX: CGFloat = 104, stageX: CGFloat = 330
    private let homeSpot = CGPoint(x: 22, y: 4)

    private let sparks = CALayer(), cursor = CALayer()
    private let home = Mascot(), walker = Mascot(), pips = CALayer()
    private let number = Roller(roundedFont(20, .semibold)), caption = Label(roundedFont(13, .medium))
    private let ribbon = CALayer(), bars = CALayer(), sweep = CAGradientLayer(), sweepMask = CAShapeLayer()
    private let banner = CALayer(), knock = CAGradientLayer()
    private let list = CALayer(), slider = CALayer(), track = CALayer()
    private var rungs: [CALayer] = []
    private let handle = Handle()
    private let meetingBox = CALayer(), meetingMark = CALayer(), meetingTitle = Label(roundedFont(13, .medium)), meetingWhen = Label(roundedFont(13, .semibold))
    private var joinKey: CALayer?, allowKey: CALayer?, openKey: CALayer?      // the keys with words on them
    private let hint = Label(roundedFont(13, .semibold))
    private let limitsBox = CALayer(), gauges = [Gauge("5h", parts: 5), Gauge("7d", parts: 7)]
    private let pills = [LevelPill(at: StripView.levelKey(0)), LevelPill(at: StripView.levelKey(1))]
    private let keys: [(target: Target, cap: CALayer, icon: CALayer)] = [(.minus, CALayer(), CALayer()), (.plus, CALayer(), CALayer()), (.mute, CALayer(), CALayer())]
    private var squeezed: CALayer?
    private let lit = CALayer()
    private var columns: [CALayer] = [], hours: [Label] = []
    private var xs = [CGFloat](repeating: 0, count: UsageStore.slots), step: CGFloat = 5, firstCol = UsageStore.slots - 24
    private var barW: CGFloat { step >= 7 ? step - 3 : step - 2 }

    private var snap = UsageStore.Snapshot()
    private var mode = Mode.ribbon { didSet { if mode != oldValue { modeChanged(from: oldValue) } } }
    private var meeting: NextMeeting.Info?
    private var limits: PlanLimits?
    private var peek: (text: String, note: String)?
    private var scrub: Int?
    private var showTokens = false, ticker: Timer?, said = ("", "")
    private var withCache = false, introduced = false, drawnSlot = 0
    private var revert: DispatchWorkItem?
    private var level = 0.0, grip: (x: CGFloat, level: Double)?, onPill: (again: Bool, moved: Bool)?     // level in percent
    private var onTrack = false { didSet { if onTrack != oldValue { animated(onTrack ? Motion.press : Motion.release) { handle.hold(onTrack) } } } }
    private var keyAt: CGFloat?, steady: (level: Double, at: Double)?, changed = 0.0      // a finger on minus or plus; the level before the last small move
    private var holdRepeat: Timer?, beyond = 0
    private var pressing = false, target: Target?       // what lifting the finger now would do
    private var shown: [UsageStore.Session] = [], cells: [(x: CGFloat, w: CGFloat)] = [], listW: CGFloat = 0    // the list as drawn, so a tap opens what you saw
    private let row = CALayer(), fade = CAGradientLayer(), arrows = [CALayer(), CALayer()], chevrons = [CALayer(), CALayer()]
    private var scroll: CGFloat = 0, swipe: (x: CGFloat, from: CGFloat, moving: Bool)?, trail: [(x: CGFloat, at: Double)] = []
    /// The one to show: first someone you can answer right here, then whoever has waited longest.
    private var front: UsageStore.Session? { waiting.first { s in asks.contains { $0.session == s.id } } ?? waiting.first }
    private var named: UsageStore.Session?, stale = false       // who the banner names, as drawn; something changed under a finger
    private var asks: [Ask] = [], allowBox: CGRect?, asked: Ask?, armed: Ask?, touchID: String?   // the request on the banner, under the finger, and at the sensor
    private var tour: Timer?
    var onAllow: ((Ask) -> Void)?, onJoin: (() -> Void)?
    private var wasBusy: Set<String> = [], lastBusy = Date.distantPast
    private var waiting: [UsageStore.Session] = [], alerted: Set<String> = [], alarm: DispatchWorkItem?, tuck: DispatchWorkItem?, bannerUp = false
    private var rest: Mode { bannerUp ? .waiting : .ribbon }        // where the ribbon returns to
    private var nap: TimeInterval { UsageStore.only == nil ? 90 : 10 }       // how long after work he dozes off; between two takes, soon
    private var stepper: Timer?, strolls: Timer?, strollAt: Int?
    private var previewing = false
    private var calm: Bool { Motion.calm }
    /// In use, or waiting for a fingerprint: not a moment to touch the strip.
    var busy: Bool { pressing || open != nil || touchID != nil || lastTouch.timeIntervalSinceNow > -5 }
    private var lastTouch = Date.distantPast
    /// A finger is moving something: whatever follows it must not lag behind.
    private var dragging: Bool { scrub != nil || grip != nil || onTrack }

    override var intrinsicContentSize: NSSize { Self.size }

    override init(frame: NSRect) {
        super.init(frame: NSRect(origin: .zero, size: Self.size))
        wantsLayer = true; allowedTouchTypes = .direct
        layer!.backgroundColor = .black; layer!.masksToBounds = true
        quietly { build(); arrange() }
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: Building

    private func build() {
        let root = layer!
        cursor.cornerRadius = Cap.radius; cursor.opacity = 0; cursor.backgroundColor = Self.held
        for k in keys { k.cap.cornerRadius = Cap.radius; k.cap.opacity = 0; k.icon.opacity = 0; root.addSublayer(k.cap) }
        knock.type = .radial; knock.startPoint = CGPoint(x: 0.5, y: 0.5); knock.endPoint = CGPoint(x: 1, y: 1)
        knock.colors = [Palette.signal.withAlphaComponent(0.85).cgColor, Palette.signal.withAlphaComponent(0).cgColor]
        knock.bounds = CGRect(x: 0, y: 0, width: 150, height: 74); knock.position = CGPoint(x: homeSpot.x, y: 13); knock.opacity = 0

        home.setUp(px: 2); home.position = homeSpot
        walker.setUp(px: 1.5); walker.position = CGPoint(x: 0, y: -24)
        number.frame = CGRect(x: readoutX, y: 0, width: 130, height: 30)

        ribbon.masksToBounds = true
        for _ in 0..<slots {
            let c = CALayer(); c.anchorPoint = CGPoint(x: 0.5, y: 0); c.cornerRadius = 1.5
            c.position = CGPoint(x: -20, y: 3); c.bounds = CGRect(x: 0, y: 0, width: 3, height: 2)
            c.backgroundColor = Palette.faint.cgColor
            bars.addSublayer(c); columns.append(c)
        }
        sweep.colors = [NSColor.clear.cgColor, Palette.p3(1, 0.95, 0.85, 0.85).cgColor, NSColor.clear.cgColor]
        sweep.startPoint = CGPoint(x: 0, y: 0.5); sweep.endPoint = CGPoint(x: 1, y: 0.5)
        sweep.frame = CGRect(x: -200, y: 0, width: 110, height: 30)
        for _ in 0..<12 { let h = Label(roundedFont(10, .semibold)); h.isHidden = true; bars.addSublayer(h); hours.append(h) }
        lit.mask = sweepMask; lit.addSublayer(sweep); bars.addSublayer(lit)
        slider.addSublayer(track)
        for _ in 0...50 { let r = CALayer(); r.anchorPoint = CGPoint(x: 0.5, y: 0); r.cornerRadius = 1.25; track.addSublayer(r); rungs.append(r) }
        track.addSublayer(handle)
        list.opacity = 0; slider.opacity = 0; banner.opacity = 0
        let clip = CALayer(); clip.addSublayer(row); clip.mask = fade; row.anchorPoint = .zero; list.addSublayer(clip)
        fade.startPoint = CGPoint(x: 0, y: 0.5); fade.endPoint = CGPoint(x: 1, y: 0.5)
        for (a, c) in zip(arrows, chevrons) { a.cornerRadius = Cap.radius; a.backgroundColor = Palette.key.cgColor; list.addSublayer(a); list.addSublayer(c) }
        ribbon.addSublayer(bars)

        meetingMark.frame = CGRect(x: 0, y: 9, width: 4, height: 12); meetingMark.cornerRadius = 2; hint.opacity = 0
        for l in [meetingMark, meetingTitle, meetingWhen] as [CALayer] { meetingBox.addSublayer(l) }
        for (i, g) in gauges.enumerated() { g.frame = CGRect(x: CGFloat(i) * (Gauge.width + 14), y: 0, width: Gauge.width, height: 30); limitsBox.addSublayer(g) }

        drawKeys()
        for l in [sparks, knock, cursor, pips, number, caption, hint, ribbon, list, banner, meetingBox, limitsBox, slider] + pills + keys.map(\.icon) + [home, walker] as [CALayer] { root.addSublayer(l) }
        readout(animate: false)
    }

    /// Lays the right-hand pieces from the edge inwards and gives the ribbon the rest.
    private func arrange() {
        var x: CGFloat = Self.keysX - 16
        showBoxes()
        if limits != nil { let w = Gauge.width * 2 + 14; x -= w; limitsBox.frame = CGRect(x: x, y: 0, width: w, height: 30); x -= 18 }
        stage = CGRect(x: readoutX, y: 0, width: x - readoutX, height: 30)
        list.frame = stage; banner.frame = stage
        if let m = meeting {
            let chip: CGFloat = m.join == nil ? 0 : 52
            meetingMark.backgroundColor = m.tint.cgColor
            meetingWhen.set(m.when, m.soon ? m.tint : Palette.text, x: 0)
            meetingTitle.set(m.title, m.soon ? Palette.text : Palette.dim, x: 10, maxWidth: x - stageX - meetingWhen.textWidth - 145 - chip)
            meetingWhen.frame.origin.x = 10 + meetingTitle.textWidth + 6
            let w = 16 + meetingTitle.textWidth + meetingWhen.textWidth
            joinKey?.removeFromSuperlayer(); joinKey = m.join == nil ? nil : wordKey("Join", x: w + 8, width: 44, m.tint)
            if let j = joinKey { quietly { meetingBox.addSublayer(j) } }
            x -= w + chip; meetingBox.frame = CGRect(x: x, y: 0, width: w + chip, height: 30); x -= 18
        }
        ribbon.frame = CGRect(x: stageX, y: 0, width: x - stageX, height: 30)
        for l in [bars, lit] { l.frame = ribbon.bounds }
        sweep.removeAnimation(forKey: "sweep")
        if introduced { drawRibbon() }
        if bannerUp { drawBanner() }
        if mode == .sessions { if pressing { stale = true } else { drawList() } }
    }
    private var stage = CGRect.zero         // where the list and banner go: everything between mascot and limits

    private func icon(_ l: CALayer, _ name: String, x: CGFloat, color: NSColor = Palette.text, size: CGFloat = 16) {
        let cfg = NSImage.SymbolConfiguration(pointSize: size, weight: .medium).applying(.init(paletteColors: [color]))
        guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(cfg) else { return }
        l.contentsScale = 2; l.contents = img.layerContents(forContentsScale: 2)
        l.bounds = CGRect(origin: .zero, size: img.size); l.position = CGPoint(x: x, y: 15)
    }
    /// A key with a word on it: Join, Allow, Open, +3.
    private func wordKey(_ title: String, x: CGFloat, width: CGFloat, _ color: NSColor, ink: NSColor = .black, symbol: String? = nil) -> CALayer {
        let k = CALayer(), t = Label(roundedFont(13, .semibold)); k.frame = CGRect(x: x, y: Cap.y, width: width, height: Cap.height)
        k.cornerRadius = Cap.radius; k.backgroundColor = color.cgColor; t.set(title, ink, x: 0); k.addSublayer(t)
        t.frame.origin = CGPoint(x: symbol == nil ? (width - t.textWidth) / 2 : 29, y: t.frame.origin.y - Cap.y)
        if let symbol { let i = CALayer(); icon(i, symbol, x: 17, color: ink, size: 13); i.position.y = Cap.height / 2; k.addSublayer(i) }
        return k
    }
    /// Two keys show the levels and never move. An open slider sits beside them, between minus and plus.
    private func drawKeys() {
        let v = Hardware.volume, muted = Hardware.muted, dead = open == .volume && v == nil
        for (i, c) in [Control.brightness, .volume].enumerated() { pills[i].lit = open == c }
        pills[0].set(Double(Hardware.brightness ?? 0), "sun.max.fill")
        let quiet = v == nil || muted
        pills[1].set(v.map(Double.init), quiet ? "speaker.slash.fill" : "speaker.wave.3.fill", waves: quiet ? nil : v! < 0.01 ? 0 : v! < 0.34 ? 0.3 : v! < 0.67 ? 0.6 : 1, off: muted)
        for k in keys {
            let on = k.target == .mute && muted                                     // on is a lit key
            if open != nil { k.cap.frame = frame(of: k.target).insetBy(dx: 2, dy: 0) }
            k.cap.backgroundColor = (on ? Palette.text : Palette.key).cgColor
            icon(k.icon, k.target == .minus ? "minus" : k.target == .plus ? "plus" : "speaker.slash.fill", x: frame(of: k.target).midX, color: on ? .black : dead ? Palette.faint : Palette.text, size: 14)
        }
    }
    private func showKeys() {
        for k in keys { let on: Float = open != nil && (k.target != .mute || canMute) ? 1 : 0; k.cap.opacity = on; k.icon.opacity = on }
    }
    private func pill(_ c: Control) -> LevelPill { pills[c == .brightness ? 0 : 1] }
    private var open: Control? { if case .slider(let c) = mode { return c }; return nil }
    /// An open slider gets the strip to itself; the meeting and limits step aside.
    private func showBoxes() {
        limitsBox.opacity = limits == nil || open != nil ? 0 : 1
        meetingBox.opacity = meeting == nil || mode != .ribbon ? 0 : 1
        number.opacity = mode == .sessions || mode == .waiting || tour != nil ? 0 : 1
        caption.opacity = number.opacity; hint.opacity = tour == nil ? 0 : 1
    }

    // MARK: Data

    func update(_ s: UsageStore.Snapshot) {
        snap = s
        quietly { drawPips(); if open == nil { drawKeys() } }
        if mode == .sessions { if pressing { stale = true } else { quietly(drawList) } }

        let busy = Set(s.sessions.filter(\.busy).map(\.id)), idle = Set(s.sessions.filter { $0.state == .idle }.map(\.id))
        if !wasBusy.isDisjoint(with: idle), !previewing { finished() }
        wasBusy = busy
        if !busy.isEmpty {
            // Work after a quiet spell: he wakes up, and soon stretches his legs.
            if Date().timeIntervalSince(lastBusy) > nap, introduced { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in if self?.wasBusy.isEmpty == false, self?.previewing == false { self?.stroll() } } }
            lastBusy = Date()
        }
        if UsageStore.only != nil, meeting != nil { update(meeting: nil) }
        if busy.isEmpty { ticker?.invalidate(); ticker = nil; if introduced { readout(animate: true) } }
        else if ticker == nil { ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.readout(animate: true) } }
        if !previewing { needs(s.sessions.filter { $0.state == .waiting }); setMood(busy.count); setHeat(burn()) }

        guard s.ready else { return }
        if !introduced, !UserDefaults.standard.bool(forKey: "tipsShown") { DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.tips() } }
        drawRibbon(); readout(animate: true)
        if strolls == nil {
            strolls = Timer.scheduledTimer(withTimeInterval: 45, repeats: true) { [weak self] _ in
                if self?.wasBusy.isEmpty == false, self?.previewing == false { self?.stroll() }
            }
        }
    }

    func update(meeting new: NextMeeting.Info?) {
        let m = UsageStore.only == nil ? new : nil
        guard m != meeting else { return }
        endStroll(); meeting = m; animated(Motion.resize, arrange); readout(animate: false)
    }

    func update(limits l: PlanLimits?) {
        let moved = (l == nil) != (limits == nil)
        limits = l
        if let l { gauges[0].set(l.fiveHour, old: l.old); gauges[1].set(l.week, old: l.old) }    // each draws only what changed
        if moved { endStroll(); animated(Motion.resize, arrange) }
    }

    /// Another prompt was still up: offer Allow again.
    func missed(_ id: String) { if touchID == id { touchID = nil; if bannerUp { quietly(drawBanner) } } }

    func update(asks a: [Ask]) {
        asks = a
        if !a.contains(where: { $0.id == touchID }) { touchID = nil }
        guard bannerUp else { return }
        guard let was = asked, !a.contains(was) else { return quietly(drawBanner) }
        // Answered. Claude moves on within a moment, so the banner waits for that before it asks for more.
        asked = nil; animated(Motion.release) { allowKey?.opacity = 0.4 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in if self?.bannerUp == true { quietly { self?.drawBanner() } } }
    }

    private func value(_ t: UsageStore.Tokens) -> Int { t.fresh + (withCache ? t.cached : 0) }

    /// How fast tokens are going now, against this ribbon's typical five minutes.
    private func burn() -> Mascot.Heat {
        let past = snap.columns.dropLast(2).map(\.fresh).filter { $0 > 0 }.sorted()
        guard past.count >= 6 else { return .cool }
        let now = Double(max(snap.columns[slots - 1].fresh, snap.columns[slots - 2].fresh)), usual = Double(past[past.count / 2])
        return now > usual * 4 ? .hot : now > usual * 2 ? .warm : .cool
    }

    // MARK: Ribbon

    private func trueHeight(_ i: Int, _ peak: CGFloat) -> CGFloat {
        let v = value(snap.columns[i])
        return v == 0 ? 2 : 3 + sqrt(CGFloat(v) / peak) * 21   // square root keeps quiet spells visible beside spikes
    }
    private var peak: CGFloat { CGFloat(max(snap.columns.map(value).max() ?? 0, 1)) }
    /// Bars squash under the mascot's feet, which also leaves it headroom on a 30-point strip.
    private func height(_ i: Int, _ peak: CGFloat) -> CGFloat {
        let h = trueHeight(i, peak)
        if let s = strollAt, abs(i - s) <= Int(ceil(11 / step)) { return min(h, 8) }
        return h
    }

    private func slotTime(_ i: Int) -> Date { Date(timeIntervalSince1970: Double(snap.lastSlot - slots + 1 + i) * UsageStore.slotSeconds) }
    private func startsHour(_ i: Int) -> Bool {
        let t = slotTime(i); return (Int(t.timeIntervalSince1970) + TimeZone.current.secondsFromGMT(for: t)) % 3600 == 0
    }

    /// Starts the chart at your first activity and spreads it over the room there is, leaving a
    /// gap before each hour for its number. Bars get slimmer as the day goes on; once they are at
    /// their slimmest, the earliest drop off.
    private func plan() {
        let room = ribbon.bounds.width, tag: CGFloat = 16
        let began = snap.columns.firstIndex { $0.fresh > 0 } ?? slots
        firstCol = max(0, min(began - 1, slots - 24))
        func width(_ s: CGFloat) -> CGFloat { CGFloat(slots - firstCol) * s + CGFloat((firstCol..<slots).filter(startsHour).count) * tag }
        step = stride(from: 14, through: 4, by: -0.5).first { width($0) <= room } ?? 4
        while width(step) > room, firstCol < slots - 6 { firstCol += 1 }
        var x = room - width(step) + (step - barW), used = 0
        for i in firstCol..<slots {
            if startsHour(i), used < hours.count {
                let h = hours[used]; used += 1
                h.set("\(Self.hour(slotTime(i)))", Palette.dim, x: x); h.drop(to: 3)
                h.frame.origin.x = x + (tag - (step - barW) - h.textWidth) / 2; h.isHidden = false; x += tag
            }
            xs[i] = x; x += step
        }
        for h in hours[used...] { h.isHidden = true }
    }

    private func drawRibbon() {
        quietly(plan)
        let peak = self.peak, path = CGMutablePath(), first = !introduced, w = barW, r = min(w / 2, 2)
        let slid = introduced && snap.lastSlot != drawnSlot
        for (i, c) in columns.enumerated() {
            guard i >= firstCol else { quietly { c.isHidden = true }; continue }
            let v = value(snap.columns[i]), h = height(i, peak)
            let color = (v > 0 ? Palette.heat(sqrt(CGFloat(v) / peak)) : Palette.faint.cgColor)
            func place() {
                c.bounds = CGRect(x: 0, y: 0, width: w, height: h); c.position.x = xs[i] + w / 2
                c.cornerRadius = min(r, h / 2); c.backgroundColor = color
            }
            if first, !calm, v > 0 {                    // first reveal: the hours ignite left to right
                let a = CASpringAnimation(keyPath: "bounds.size.height")
                a.fromValue = 2; a.toValue = h; a.stiffness = 210; a.damping = 17
                a.duration = a.settlingDuration; a.beginTime = CACurrentMediaTime() + Double(i - firstCol) * 0.014; a.fillMode = .backwards
                c.add(a, forKey: "ignite")
            }
            if first || slid || c.isHidden { quietly { c.isHidden = false; place() } } else { animated(Motion.resize, place) }
            if v > 0 { path.addRoundedRect(in: CGRect(x: xs[i], y: 3, width: w, height: h), cornerWidth: min(r, h / 2), cornerHeight: min(r, h / 2)) }
        }
        if slid, !calm {                                // a new five minutes: the ribbon steps left
            let a = CABasicAnimation(keyPath: "transform.translation.x"); a.fromValue = step; a.toValue = 0
            a.duration = 0.5; a.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1)
            bars.add(a, forKey: "step")
        }
        introduced = true; drawnSlot = snap.lastSlot
        quietly { sweepMask.path = path }
        motion()
    }

    /// The ribbon only moves while Claude is working.
    private func motion() {
        let run = !wasBusy.isEmpty && snap.ready && !calm && mode == .ribbon && scrub == nil && strollAt == nil
        if run, sweep.animation(forKey: "sweep") == nil {
            let a = CABasicAnimation(keyPath: "position.x"); a.fromValue = xs[firstCol] - 60
            a.toValue = bars.bounds.width + 60; a.duration = 1.7
            a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            let g = CAAnimationGroup(); g.animations = [a]; g.duration = 3.2; g.repeatCount = .infinity
            sweep.add(g, forKey: "sweep")
            let b = CABasicAnimation(keyPath: "opacity"); b.fromValue = 1; b.toValue = 0.35; b.duration = 0.8
            b.autoreverses = true; b.repeatCount = .infinity
            columns.last?.add(b, forKey: "beat")        // the live five minutes breathes
        } else if !run { sweep.removeAllAnimations(); columns.last?.removeAnimation(forKey: "beat") }
    }

    private func pip(_ state: UsageStore.Session.State, x: CGFloat) -> CALayer {
        let p = CALayer(); p.frame = CGRect(x: x, y: 9, width: 4, height: 12); p.cornerRadius = 2
        p.backgroundColor = (state == .waiting ? Palette.signal : state == .busy ? Palette.ember : Palette.faint).cgColor; return p
    }
    private func drawPips() {
        pips.sublayers?.forEach { $0.removeFromSuperlayer() }
        // Room for seven. With more, the ones that wait or work go first.
        let all = snap.sessions, busiest = [UsageStore.Session.State.waiting, .busy, .idle].flatMap { st in all.filter { $0.state == st } }
        for (i, s) in (all.count > 7 ? busiest : all).prefix(7).enumerated() { pips.addSublayer(pip(s.state, x: 47 + CGFloat(i) * 7)) }
    }
    /// Waiting sessions first, then working, then idle. Under each name is how full its memory is:
    /// green, amber from 70%, red from 90%, when Claude is about to summarise and drop detail.
    private func drawList() {
        row.sublayers?.forEach { $0.removeFromSuperlayer() }
        let order: [UsageStore.Session.State] = [.waiting, .busy, .idle], gap: CGFloat = 26
        shown = order.flatMap { st in snap.sessions.filter { $0.state == st } }; cells = []; listW = 0
        // A few share the room there is. More than that keep a readable length, and the list slides.
        let crowded = shown.count > max(1, Int((stage.width + gap) / 190))
        let rows = shown.map { s -> (name: String, label: Label, full: Label?) in
            let twin = snap.sessions.filter { $0.name == s.name }.count > 1
            let name = twin ? s.name + " · " + Self.clock.string(from: Date(timeIntervalSince1970: s.started / 1000)) : s.name
            let l = Label(roundedFont(13, .medium)); l.set(name, .white, x: 0, maxWidth: 1000)
            guard let f = s.fill else { return (name, l, nil) }
            let p = Label(roundedFont(13, .semibold)); p.set("\(Int(f.rounded()))%", f >= 70 ? Self.fullness(f) : Palette.dim, x: 0)
            return (name, l, p)
        }
        // Short names keep their full length; the long ones share what is left.
        var left = stage.width - gap * CGFloat(shown.count - 1) - rows.reduce(0) { $0 + 10 + ($1.full.map { $0.textWidth + 6 } ?? 0) }
        var cap = CGFloat.infinity, k = CGFloat(rows.count)
        if crowded { cap = 150 } else { for w in rows.map(\.label.textWidth).sorted() { if w * k <= left { left -= w; k -= 1 } else { cap = left / k; break } } }
        var x: CGFloat = 0
        for (s, r) in zip(shown, rows) {
            r.label.set(r.name, s.state == .idle ? Palette.dim : Palette.text, x: x + 10, maxWidth: min(cap, 1000), middle: true)
            var w = 10 + r.label.textWidth
            row.addSublayer(pip(s.state, x: x)); row.addSublayer(r.label)
            if let p = r.full, let f = s.fill {
                p.frame.origin.x = x + w + 6; w += 6 + p.textWidth; row.addSublayer(p)
                let m = Meter(); m.frame = CGRect(x: x + 10, y: 3, width: w - 11, height: 3); m.set(f / 100, Self.fullness(f)); row.addSublayer(m)
            }
            cells.append((x, w)); x += w + gap
        }
        if shown.isEmpty { let none = Label(roundedFont(13, .medium)); none.set("No sessions open", Palette.dim, x: 1); row.addSublayer(none) }
        listW = crowded && x - gap > stage.width ? x - gap : 0          // 0 when all of it fits
        for (i, c) in chevrons.enumerated() { for l in [arrows[i], c] { l.isHidden = listW == 0 }; arrows[i].frame = arrow(i) }
        slide(to: scroll)
    }
    /// The arrows sit at the end of the list and never move.
    private func arrow(_ i: Int) -> CGRect { CGRect(x: stage.width - (i == 0 ? 80 : 36), y: Cap.y, width: 36, height: Cap.height) }
    /// How much of the stage the list itself gets, and how far it can go.
    private var listRoom: CGFloat { listW > 0 ? stage.width - 80 - 14 : stage.width }
    private var listEnd: CGFloat { max(0, listW - listRoom) }
    private func slide(to at: CGFloat) {
        scroll = max(0, min(listEnd, at))
        let w = listRoom, seen = scroll + (at - scroll) * 0.3           // past the end it drags, and springs back
        row.superlayer?.frame = CGRect(x: -7, y: 0, width: w + 7, height: 30); fade.frame = CGRect(x: 0, y: 0, width: w + 7, height: 30)
        row.position = CGPoint(x: 7 - seen, y: 0)
        let ink = CGColor(gray: 0, alpha: 1), none = CGColor(gray: 0, alpha: 0)       // fades where there is more
        fade.colors = [canTurn(0) ? none : ink, ink, ink, canTurn(1) ? none : ink]
        fade.locations = [0, NSNumber(value: Double(7 / (w + 7))), NSNumber(value: Double(1 - 40 / (w + 7))), 1]
        quietly { for (i, c) in chevrons.enumerated() where !c.isHidden { icon(c, i == 0 ? "chevron.left" : "chevron.right", x: arrow(i).midX, color: canTurn(i) ? Palette.text : Palette.faint, size: 13) } }
    }
    private func canTurn(_ i: Int) -> Bool { i == 0 ? scroll > 0.5 : scroll < listEnd - 0.5 }
    /// Turns to the first session that is not fully on show, or back by as much.
    private func turn(_ i: Int) {
        guard canTurn(i) else { Feedback.shared.bump(); return }
        let ahead = cells.first { $0.x > scroll + 1 && $0.x + $0.w > scroll + listRoom + 1 }?.x ?? listEnd
        let behind = cells.first { $0.x + listRoom >= scroll }?.x ?? 0
        animated(Motion.resize) { slide(to: i == 0 ? behind : ahead) }
    }
    /// The session nearest the left edge.
    private func leading(_ x: CGFloat) -> Int { cells.indices.min { abs(cells[$0].x - x) < abs(cells[$1].x - x) } ?? 0 }
    private static func fullness(_ p: Double) -> NSColor { p >= 90 ? Palette.danger : p >= 70 ? Palette.caution : Palette.good }

    // MARK: Claude needs you

    /// Reacts to sessions that have stopped to wait for the person. A second's grace skips
    /// prompts that answer themselves.
    private func needs(_ now: [UsageStore.Session]) {
        let ids = Set(now.map(\.id)), was = Set(waiting.map(\.id))
        alerted.formIntersection(ids)
        waiting = now.filter { alerted.contains($0.id) }
        if ids.isSubset(of: alerted) { alarm?.cancel(); alarm = nil }
        else if alarm == nil {
            let w = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.alarm = nil
                let still = self.snap.sessions.filter { $0.state == .waiting }
                guard !still.isEmpty, !self.previewing else { return }
                self.alerted = Set(still.map(\.id)); self.waiting = still; self.call()
            }
            alarm = w; DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: w)
        }
        if waiting.isEmpty, !was.isEmpty { settle() }
        else if bannerUp, was != Set(waiting.map(\.id)) { quietly(drawBanner) }
    }

    /// Someone needs you: the mascot knocks and the ribbon makes way for who and why.
    private func call() {
        endStroll(); bannerUp = true; quietly(drawBanner)
        // Then the banner tucks away and the mascot carries on waving. 0 keeps it up until answered.
        let stay = Self.bannerSeconds
        tuck?.cancel()
        if stay > 0 {
            let w = DispatchWorkItem { [weak self] in self?.bannerUp = false; if self?.mode == .waiting { self?.mode = .ribbon } }
            tuck = w; DispatchQueue.main.asyncAfter(deadline: .now() + stay, execute: w)
        }
        if mode == .ribbon { mode = .waiting }
        setMood(wasBusy.count); quietly(drawPips)
        guard !calm else { quietly { knock.opacity = 0.7 }; return }
        func pulse(_ key: String, _ v: [CGFloat]) -> CAKeyframeAnimation {
            let a = CAKeyframeAnimation(keyPath: key); a.values = v; a.keyTimes = [0, 0.05, 0.12, 0.16, 0.5, 1]
            a.duration = Mascot.knock; a.repeatCount = .infinity; return a
        }
        knock.add(pulse("opacity", [0, 1, 0.45, 1, 0, 0]), forKey: "opacity")
        knock.add(pulse("transform.scale.x", [0.4, 0.8, 0.9, 1.1, 2.4, 2.4]), forKey: "spread")
    }

    private func settle() {
        tuck?.cancel(); bannerUp = false; knock.removeAllAnimations(); quietly { knock.opacity = 0 }
        if mode == .waiting { mode = .ribbon }
    }

    /// Who, what they want, and what you can do. Allow is offered only when the whole command is
    /// on the strip: what cannot be read here cannot be approved here.
    private func drawBanner() {
        if pressing, mode == .waiting { stale = true; return }       // never changes under a finger
        banner.sublayers?.forEach { $0.removeFromSuperlayer() }
        allowBox = nil; asked = nil; named = front
        guard let s = named else { return }
        let w = stage.width, why = Label(roundedFont(13, .medium)), who = Label(roundedFont(13, .semibold))
        let go = wordKey("Open", x: w - 54, width: 54, Palette.signal); openKey = go; allowKey = nil
        for l in [go, pip(.waiting, x: 0), who, why] as [CALayer] { banner.addSublayer(l) }

        if let a = asks.last(where: { $0.session == s.id }) {
            let what = Label(NSFont.monospacedSystemFont(ofSize: 12, weight: .medium)), pill: CGFloat = touchID == a.id ? 90 : 76
            what.set(a.text, Palette.text, x: 0, maxWidth: 5000)
            who.set(s.name, Palette.text, x: 10, maxWidth: 170, middle: true)
            why.set("wants to run", Palette.signal, x: 16 + who.textWidth)
            what.frame.origin.x = why.frame.maxX + 7
            if what.frame.maxX + 14 + pill + 8 + 54 <= w {
                banner.addSublayer(what); asked = a
                let k = wordKey(touchID == a.id ? "Touch ID" : "Allow", x: w - 62 - pill, width: pill, Palette.text, symbol: "touchid")
                banner.addSublayer(k); allowKey = k; allowBox = k.frame.offsetBy(dx: stage.minX, dy: 0)
                return
            }
        }
        why.set(waiting.count > 1 ? "+\(waiting.count - 1) more" : s.need, Palette.signal, x: 0)
        who.set(s.name, Palette.text, x: 10, maxWidth: max(40, w - 54 - why.textWidth - 32), middle: true)
        why.frame.origin.x = 10 + who.textWidth + 6
    }

    // MARK: Tips

    /// A short tour: lights up each thing you can touch and says what it does.
    func tips() {
        guard mode == .ribbon, !pressing, !previewing, snap.ready else { return }
        endTour(); endStroll(); UserDefaults.standard.set(true, forKey: "tipsShown")
        let chart = CGRect(x: ribbon.frame.minX + xs[firstCol] - 7, y: Cap.y, width: ribbon.frame.maxX - ribbon.frame.minX - xs[firstCol] + 12, height: Cap.height)
        var steps: [(CGRect, String)] = [(frame(of: .mascot), "Tap him to see your sessions"),
                                         (CGRect(x: readoutX - 5, y: Cap.y, width: 210, height: Cap.height), "Tap here for today's tokens"),
                                         (chart, "Slide along for any moment")]
        if let m = meeting { steps.append((frame(of: .meeting), m.join == nil ? "Tap to open Calendar" : "Tap to join the call")) }
        if limits != nil { steps += [(frame(of: .fiveHour), "Tap a limit for its reset"), (frame(of: .week), "Past the white mark? Too fast")] }
        steps += [(frame(of: .brightness), "Tap, or press and slide"), (frame(of: .volume), "Tap, or press and slide")]
        var i = 0
        func next() {
            guard i < steps.count else { endTour(); return }
            let (box, text) = steps[i]; i += 1
            quietly { hint.set(text, Palette.text, x: readoutX + 1) }
            if i == 1 { quietly { cursor.removeAllAnimations(); cursor.backgroundColor = Self.held; cursor.frame = box; cursor.opacity = 1 } }
            else { animated(Motion.open) { cursor.frame = box } }
        }
        tour = Timer.scheduledTimer(withTimeInterval: 2.8, repeats: true) { _ in next() }
        animated(0.2, showBoxes); next()
    }
    private func endTour() {
        guard tour != nil else { return }
        tour?.invalidate(); tour = nil
        animated(0.2) { cursor.opacity = 0; showBoxes() }
    }

    // MARK: Mascot

    private func setMood(_ busy: Int) {
        home.set(!waiting.isEmpty ? .waving : busy > 0 ? .typing(speed: busy) : Date().timeIntervalSince(lastBusy) < nap ? .awake : .asleep)
    }
    private func setHeat(_ h: Mascot.Heat) { home.set(h); walker.set(h) }
    private var onStage: Mascot { strollAt == nil ? home : walker }

    /// A session finished: he cheers, and sparks fly behind the text, so everything stays readable.
    private func finished() {
        onStage.celebrate()
        if !calm { Sparks.fly(in: sparks, from: CGPoint(x: onStage.position.x + 6, y: 16), width: Self.size.width) }
    }

    private func spot(_ col: Int, _ peak: CGFloat) -> CGPoint {
        let top = (max(0, col - 1)...min(slots - 1, col + 1)).map { height($0, peak) }.max() ?? 2
        return CGPoint(x: ribbon.frame.minX + xs[col] + barW / 2, y: 3 + top)
    }

    /// Ducks out of its corner, pops up in the ribbon and climbs along to the live column.
    func stroll() {
        guard mode == .ribbon, waiting.isEmpty, scrub == nil, !pressing, strollAt == nil, tour == nil, snap.ready, !calm else { return }
        let goal = slots - 3
        animated(0.3) { home.position.y = -24 }
        strollAt = max(firstCol + 2, goal - 34); motion()
        let start = spot(strollAt!, peak)
        quietly { walker.position = CGPoint(x: start.x, y: -20) }
        walker.set(.walking); animated(0.35) { walker.position = start }
        stepper = Timer.scheduledTimer(withTimeInterval: 0.17, repeats: true) { [weak self] t in
            guard let self, let at = self.strollAt else { t.invalidate(); return }
            if at >= goal {
                t.invalidate(); self.walker.set(.awake); self.walker.gaze = 1; self.walker.hop(3, times: 2)
                self.stepper = Timer.scheduledTimer(withTimeInterval: 1.8, repeats: false) { [weak self] _ in self?.endStroll() }
                return
            }
            self.strollAt = at + 1; let peak = self.peak
            CATransaction.begin(); CATransaction.setAnimationDuration(0.17); CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .linear))
            for i in max(0, at - 5)...min(self.slots - 1, at + 4) { self.columns[i].bounds.size.height = self.height(i, peak) }
            self.walker.position = self.spot(at + 1, peak)
            CATransaction.commit()
        }
    }

    private func endStroll() {
        guard strollAt != nil else { return }
        stepper?.invalidate(); stepper = nil; strollAt = nil
        let peak = self.peak
        animated(0.3) {
            walker.position.y = -24; home.position = homeSpot
            for (i, c) in columns.enumerated() { c.bounds.size.height = height(i, peak) }
        }
        walker.gaze = 0; motion()
    }

    // MARK: Surprises (spoilers in Eggs.swift)

    private func caught() {
        let at = walker.presentation()?.position ?? walker.position
        endStroll(); lastTouch = Date(); Feedback.shared.bump()
        if !calm { Eggs.burst(in: sparks, at: CGPoint(x: at.x, y: 16), Palette.p3(1, 0.8, 0.25)) }
        Eggs.caught += 1; peek = (Eggs.caught == 1 ? "Oh!" : "\(Eggs.caught)×", Eggs.caught == 1 ? "you caught him" : "caught"); readout(animate: true); revertSoon(3)
    }
    func newDay(_ now: Date = Date()) {
        home.hat = Hat.on(now); walker.hat = home.hat
        guard Eggs.isNewYear(now), waiting.isEmpty, !pressing, open == nil else { return }
        mode = rest; peek = ("\(Calendar(identifier: .gregorian).component(.year, from: now))", "Happy New Year"); readout(animate: true); revertSoon(8)
        onStage.celebrate(); if !calm { Eggs.fireworks(in: sparks, width: Self.size.width) }
    }

    /// Runs through every reaction, for the menu's "Preview Reactions".
    func preview() {
        guard !previewing else { return }
        endStroll(); mode = .ribbon; previewing = true
        let steps: [(Double, () -> Void)] = [
            (0, { self.setHeat(.cool); self.home.set(.asleep) }),
            (3, { self.home.set(.awake); self.home.hop(4) }),
            (4.5, { self.home.set(.typing(speed: 1)) }), (6.5, { self.home.set(.typing(speed: 4)) }),
            (8.5, { self.setHeat(.warm) }), (10.5, { self.setHeat(.hot) }),
            (13, { self.setHeat(.cool); self.home.set(.awake); self.finished() }),
            (15.5, { self.waiting = [.init(id: "sample", name: "Sample session", state: .waiting, need: "has a question", host: nil, pid: 0, started: 0, since: Date())]; self.call() }),
            (21, { self.waiting = []; self.settle(); self.home.set(.awake) }),
            (22, { self.stroll() }), (31.5, { self.endStroll(); self.previewing = false; self.update(self.snap) })]
        for (t, f) in steps { DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: f) }
    }

    // MARK: Readout

    static func short(_ n: Int) -> String {
        let v = Double(n)
        switch n {
        case ..<1000: return "\(n)"
        case ..<100_000: return String(format: "%.1fk", v / 1e3)
        case ..<1_000_000: return String(format: "%.0fk", v / 1e3)
        case ..<100_000_000: return String(format: "%.2fM", v / 1e6)
        case ..<1_000_000_000: return String(format: "%.0fM", v / 1e6)
        default: return String(format: "%.2fB", v / 1e9)
        }
    }
    private static let clock: DateFormatter = { let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate("jmm"); return f }()
    /// 12- or 24-hour, as this Mac is set.
    private static let halfDays = clock.dateFormat.contains("a")
    private static func hour(_ d: Date) -> Int { let h = Calendar.current.component(.hour, from: d); return halfDays ? (h + 11) % 12 + 1 : h }

    /// The session that has been working longest. The small bars already say how many others there are.
    private var live: UsageStore.Session? { showTokens ? nil : snap.sessions.filter(\.busy).min { $0.since < $1.since } }
    private static func span(_ t: TimeInterval) -> String {
        let s = max(0, Int(t)); return s < 60 ? "\(s)s" : s < 3600 ? "\(s / 60)m" : "\(s / 3600)h \(s % 3600 / 60)m"
    }

    private func readout(animate: Bool) {
        let text: String, note: String
        if let c = open {
            let dead = c == .volume && Hardware.volume == nil
            // The number is on the handle, and shows here while a finger covers that.
            text = onTrack && !dead ? "\(Int(level.rounded()))%" : c == .brightness ? "Brightness" : Hardware.muted && !dead ? "Muted" : "Volume"
            note = dead ? "not adjustable" : ""
        } else if let i = scrub {
            text = Self.short(value(snap.columns[i]))
            note = "at " + Self.clock.string(from: slotTime(i))
        } else if let p = peek { (text, note) = p }
        else if let s = live { text = Self.span(Date().timeIntervalSince(s.since)); note = s.name }
        else {
            text = snap.ready ? Self.short(value(snap.today)) : "–"
            note = !snap.ready ? "reading" : withCache ? "+ cache" : "today"
        }
        guard (text, note) != said else { return }
        let words = note != said.1; said = (text, note)
        number.set(text, animate: animate && !calm && !dragging)
        quietly { caption.set(note, Palette.dim, x: readoutX + number.width + 6, maxWidth: stageX - readoutX - number.width - (peek == nil ? 22 : 8), middle: true) }
        if words, animate, !dragging { caption.rise() }
    }

    private func modeChanged(from old: Mode) {
        if mode != .ribbon { endStroll() }
        endTour(); beyond = 0; home.shades = false
        if mode == .sessions { quietly(drawList) }
        quietly(drawKeys)
        for (l, on) in [(bars, mode == .ribbon), (list, mode == .sessions), (banner, mode == .waiting)] { animated(on ? Motion.enter : Motion.leave) { l.opacity = on ? 1 : 0 } }
        if mode == .sessions || mode == .waiting, !calm {                           // both come from the mascot
            let a = CABasicAnimation(keyPath: "sublayerTransform.translation.x"); a.fromValue = -8; a.toValue = 0
            a.duration = Motion.enter; a.timingFunction = Motion.curve; (mode == .sessions ? list : banner).add(a, forKey: "arrive")
        }
        animated(open == nil ? Motion.leave : Motion.enter) { showBoxes(); showKeys() }
        if case .slider(let c) = old, open == nil {                                 // back into the key it came from
            animated(Motion.leave) { track.frame = pill(c).frame; drawLevel(0, in: pill(c).frame.width); slider.opacity = 0 }
        }
        readout(animate: true); motion()
    }

    private func backToRest() {
        peek = nil; showTokens = false; mode = rest
        if withCache { withCache = false; drawRibbon() }
        readout(animate: true)
    }

    private func revertSoon(_ seconds: Double) {
        revert?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            // Not under a finger. Half a minute without a move means its lift-off was lost.
            if self.pressing, self.lastTouch.timeIntervalSinceNow > -30 { self.revertSoon(1) } else { self.backToRest() }
        }
        revert = w; DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: w)
    }

    private func setScrub(_ i: Int?) {
        guard i != scrub else { return }
        if let i, scrub != nil { (snap.lastSlot - slots + 1 + i) % 12 == 0 ? Feedback.shared.bump() : Feedback.shared.tick() }
        let moving = i != nil && scrub != nil; scrub = i
        (moving ? quietly : { animated(Motion.release, $0) }) {
            for (k, c) in columns.enumerated() { c.opacity = i == nil || k == i ? 1 : abs(k - i!) == 1 ? 0.6 : 0.32 }
        }
        readout(animate: true); motion()
    }

    // MARK: Touch

    private static let keysX: CGFloat = 870, keyW: CGFloat = 64     // about 15 mm, wider than a fingertip
    private static let held = Palette.p3(1, 1, 1, 0.24).cgColor, done = Palette.p3(1, 1, 1, 0.6).cgColor

    /// Where a target is drawn, and so exactly what lights up while it is held.
    private func frame(of t: Target) -> CGRect {
        func box(_ a: CGFloat, _ b: CGFloat) -> CGRect { CGRect(x: a, y: Cap.y, width: b - a, height: Cap.height) }
        func key(_ slot: Int) -> CGRect { Self.levelKey(slot).insetBy(dx: -2, dy: 0) }
        let l = limitsBox.frame.minX
        switch t {
        case .mascot: return box(2, 97)
        case .readout: return box(readoutX - 5, canMute ? 180 : max(caption.frame.maxX + 7, 170))
        case .banner: return box(stage.minX - 7, stage.maxX + 2)
        case .allow: return box((allowBox?.minX ?? 0) - 2, (allowBox?.maxX ?? 0) + 2)
        case .back, .next: return arrow(t == .back ? 0 : 1).offsetBy(dx: stage.minX, dy: 0).insetBy(dx: -2, dy: 0)
        case .session(let i):
            guard cells.indices.contains(i) else { return .zero }
            let x = stage.minX + cells[i].x - scroll, end = stage.minX + listRoom
            return box(max(stage.minX, min(x, end)) - 7, max(stage.minX, min(x + cells[i].w + 7, end)))
        case .meeting: return box(meetingBox.frame.minX - 7, meetingBox.frame.maxX + (joinKey == nil ? 5 : 2))
        case .fiveHour: return box(l - 6, l + Gauge.width + 6)
        case .week: return box(l + Gauge.width + 8, l + 2 * Gauge.width + 20)
        case .minus: return box(248, 248 + Self.keyW)
        case .plus: return key(-1)
        case .mute: return box(186, 244)            // on the quiet side: silent, quieter, louder
        case .brightness: return key(0)
        case .volume: return key(1)
        }
    }

    /// The keys on the right, counted from brightness (0) and volume (1).
    private static func levelKey(_ slot: Int) -> CGRect { CGRect(x: keysX + CGFloat(slot) * (keyW + 4) + 2, y: Cap.y, width: keyW - 4, height: Cap.height) }

    /// The nearest target, or nil over the chart. Hit areas meet in the middle of each gap,
    /// and the one already held gets a little extra so it does not flicker at the edge.
    private func hit(_ x: CGFloat) -> Target? {
        if let t = target { let f = frame(of: t); if x > f.minX - 7, x < f.maxX + 7 { return t } }
        if x < 98 { return .mascot }
        if open != nil {
            if x >= Self.keysX - 2 { return x >= Self.keysX + Self.keyW + 2 ? .volume : .brightness }
            if x >= frame(of: .plus).minX - 2 { return .plus }
            if canMute, x >= 180, x < 246 { return .mute }
            return x < frame(of: .minus).minX - 8 ? .readout : x < frame(of: .minus).maxX + 2 ? .minus : nil
        }
        if x >= Self.keysX + Self.keyW + 2 { return .volume }
        if x >= Self.keysX - 8 { return .brightness }
        if limits != nil, x >= limitsBox.frame.minX - 8 { return x < limitsBox.frame.minX + Gauge.width + 7 ? .fiveHour : .week }
        if mode == .waiting { return allowBox.map { x > $0.minX - 6 && x < $0.maxX + 5 } == true ? .allow : .banner }
        if mode == .sessions {
            if listW > 0, x > stage.minX + arrow(0).minX - 7 { return x > stage.minX + arrow(1).minX - 4 ? .next : .back }
            return cells.firstIndex { x < stage.minX - scroll + $0.x + $0.w + 13 }.map { .session($0) }
        }
        if meeting != nil, x >= meetingBox.frame.minX - 9 { return .meeting }
        return x >= ribbon.frame.minX + xs[firstCol] - 10 ? nil : .readout
    }

    /// Moves the highlight. It jumps to the first target and glides between later ones.
    private func aim(_ t: Target?) {
        guard t != target else { return }
        let first = target == nil; target = t; squeeze(t)
        guard let t else { animated(Motion.leave) { cursor.opacity = 0 }; return }
        if first { quietly { cursor.removeAllAnimations(); cursor.backgroundColor = Self.held; cursor.frame = frame(of: t); cursor.opacity = 1 } }
        else { animated(Motion.release) { cursor.frame = frame(of: t) } }
    }
    private func slot(_ x: CGFloat) -> Int {
        let at = x - ribbon.frame.minX - barW / 2
        return (firstCol..<slots).min { abs(xs[$0] - at) < abs(xs[$1] - at) } ?? slots - 1
    }
    /// What is under the finger gives a little, and comes back when it lifts.
    private func squeeze(_ t: Target?) {
        let word = t == .allow ? allowKey : t == .banner ? openKey : nil
        let l: CALayer? = word ?? (t == .meeting ? meetingBox : t == .fiveHour ? gauges[0] : t == .week ? gauges[1] : t == .back ? chevrons[0] : t == .next ? chevrons[1] : keys.first { $0.target == t }?.icon)
        guard l !== squeezed else { return }
        func scale(_ l: CALayer, _ s: CGFloat) { l.setValue(s, forKeyPath: l.sublayers == nil ? "transform.scale" : "sublayerTransform.scale") }
        if let old = squeezed { animated(Motion.release) { scale(old, 1); if [allowKey, openKey].contains(where: { $0 === old }) { old.opacity = 1 } } }
        if let l { animated(Motion.press) { scale(l, l.sublayers == nil || word != nil ? 0.9 : 0.97); if word != nil { l.opacity = 0.75 } } }
        squeezed = l
    }
    private func watch(_ x: CGFloat) { home.gaze = x > 60 ? 1 : 0 }

    override func touchesBegan(with event: NSEvent) { if let x = event.touches(matching: .began, in: self).first?.location(in: self).x { down(x) } }
    override func touchesMoved(with event: NSEvent) { if let x = event.touches(matching: .moved, in: self).first?.location(in: self).x { move(x) } }
    override func touchesEnded(with event: NSEvent) { up() }
    override func touchesCancelled(with event: NSEvent) { finish() }

    private func down(_ x: CGFloat) {
        endTour(); letGo(); target = nil; swipe = nil; onPill = nil; armed = asked; setScrub(nil)        // never inherit a touch whose end was lost
        if let s = strollAt, abs(spot(s, peak).x - x) < 16 { return caught() }
        endStroll(); watch(x); Feedback.shared.press(); pressing = true; lastTouch = Date()
        aim(hit(x))
        if open != nil || mode == .sessions { revertSoon(12) }      // stays up while touched; the limit is a safety net
        switch target {
        case .brightness, .volume:
            let c = target == .brightness ? Control.brightness : .volume
            onPill = (open == c, false); if open != c { show(c) }; grip = (x, level)
        case .minus: keyAt = x; nudge(-1)
        case .plus: keyAt = x; nudge(1)
        case .mascot: home.hop(5)
        case .session where listW > 0: swipe = (x, scroll, false); trail = [(x, CACurrentMediaTime())]
        case nil:
            if open != nil { onTrack = true; pull(to: trackLevel(x), snap: true) }
            else if mode == .ribbon, snap.ready { setScrub(slot(x)) }
        default: break
        }
    }

    /// Landed on the wrong one? Slide to the right one, or onto the chart to cancel. Nothing
    /// happens until the finger lifts.
    private func move(_ x: CGFloat) {
        watch(x); lastTouch = Date()
        if let k = keyAt { if abs(x - k) > 40 { holdRepeat?.invalidate() } }     // these only press: a rolling thumb must not slide them
        else if let g = grip {
            if onPill?.moved == false, abs(x - g.x) > 8 { onPill?.moved = true; grip = (g.x + (x > g.x ? 8 : -8), g.level) }
            if onPill?.moved == true, let g = grip { pull(to: g.level + Double((x - g.x) / Self.travel)) }
        } else if onTrack { pull(to: trackLevel(x)) }
        else if swipe != nil { drag(x) }
        else if scrub != nil { setScrub(slot(x)) }
        else if pressing {
            let t = hit(x)
            if t != target { aim(t); if t != nil { Feedback.shared.tick() } }
        }
    }

    private func up() {
        if let p = onPill, p.again, !p.moved { mode = rest }        // the way in is the way out
        if swipe?.moving == true { settleList() }
        else if grip == nil, keyAt == nil, let t = target {         // a flash says "done"; a cancel has none
            quietly { cursor.backgroundColor = Self.done }; CATransaction.flush()
            choose(t)
            if t == .readout { quietly { cursor.frame = frame(of: t) } }     // the words just changed length
        }
        Feedback.shared.release(); finish()
    }
    private func finish() {
        let slid = onPill?.moved == true; onPill = nil; lastTouch = Date()
        animated(Motion.enter) { cursor.opacity = 0 }
        pressing = false; target = nil; squeeze(nil)
        if swipe?.moving == true { settleList() }                   // a swipe cut short still lands on a session
        swipe = nil
        letGo(); setScrub(nil); home.gaze = 0
        if stale { stale = false; quietly { if mode == .sessions { drawList() }; if bannerUp { drawBanner() } } }
        if mode == .sessions { revertSoon(8) }
        if open != nil { revertSoon(slid ? 1.2 : 3) }       // one slide is usually the whole job
    }

    // MARK: Sliders

    private static let travel: CGFloat = 2.8                        // finger travel per 1% when sliding from a key
    private var trackBox: CGRect {
        // The grip needs room at both ends. Whole dots between bars keep them all equally sharp.
        let side = Handle.grip.width / 2, from = frame(of: .minus).maxX + 6 + side, to = frame(of: .plus).minX - 6 - side
        let w = ((to - from) / 25).rounded(.down) * 25
        return CGRect(x: ((from + to - w) / 2).rounded(), y: Cap.y, width: w, height: Cap.height)
    }
    private var stepW: CGFloat { trackBox.width / 100 }
    private var canMute: Bool { open == .volume && Hardware.volume != nil }
    /// The handle goes to the finger.
    private func trackLevel(_ x: CGFloat) -> Double { Double((x - trackBox.minX) / stepW) }

    /// The key you pressed grows into the slider.
    private func show(_ c: Control) {
        level = Double((c == .brightness ? Hardware.brightness : Hardware.volume) ?? 0) * 100
        if open == nil {
            let p = pill(c)
            if (slider.presentation()?.opacity ?? 0) < 0.05 { quietly { track.frame = p.frame; drawLevel(0, in: p.frame.width) } }     // else it is still closing: carry on from there
            quietly { slider.opacity = 1 }; CATransaction.flush()
        }
        mode = .slider(c); revertSoon(12)
        animated(Motion.open) { track.frame = trackBox; drawLevel(0) }
    }

    /// The edge stays under the finger, and the level follows it 1% at a time. Every 10% holds on a
    /// little longer, so round numbers are easy to land on.
    private func pull(to finger: Double, snap: Bool = false) {
        let raw = max(0, min(100, finger)), want = raw.rounded(), hold = level.truncatingRemainder(dividingBy: 10) == 0 ? 1.45 : 0.8
        if want != level, snap || abs(raw - level) > hold {
            let now = CACurrentMediaTime()
            if snap { steady = nil } else { if now - changed > 0.2 { steady = (level, now) }; changed = now }
            step(to: want)
        }
        animated(0.06) { drawLevel(CGFloat(raw - level)) }
    }

    /// Minus and plus go to the next 10%. Holding repeats, slowly enough to stop in time.
    private func nudge(_ by: Double) {
        func once() {
            let next = by > 0 ? ((level + 0.4) / 10).rounded(.down) * 10 + 10 : ((level - 0.4) / 10).rounded(.up) * 10 - 10
            guard next >= 0, next <= 100 else { holdRepeat?.invalidate(); Feedback.shared.bump(); if next > 100 { past() }; return }
            step(to: next); animated(Motion.press) { drawLevel(0) }
        }
        once()
        // Common modes: a default-mode timer sleeps for as long as a finger is down.
        let wait = Timer(timeInterval: 0.42, repeats: false) { [weak self] _ in
            let again = Timer(timeInterval: 0.22, repeats: true) { _ in once() }
            self?.holdRepeat = again; RunLoop.main.add(again, forMode: .common)
        }
        holdRepeat = wait; RunLoop.main.add(wait, forMode: .common)
    }

    /// Pressing plus when it is already full. Three times on the volume and it goes one further.
    private func past() {
        if open == .brightness { home.shades = true; return }
        guard Hardware.volume != nil, !Hardware.muted else { return }
        beyond += 1
        guard beyond >= 3 else { return }
        quietly { drawLevel(0) }; home.hop(4)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in guard let self else { return }; self.beyond = 0; if self.open != nil { quietly { self.drawLevel(0) } } }
    }

    private func step(to n: Double, quiet: Bool = false) {
        guard let c = open, c == .brightness || Hardware.volume != nil else { return }
        let line = n > level ? (n / 10).rounded(.down) * 10 > level : (n / 10).rounded(.up) * 10 < level      // reached or crossed a 10% line
        level = n; beyond = 0; home.shades = c == .brightness && n == 100
        if !quiet { if n == 0 || n == 100 { Feedback.shared.bump() } else if line { Feedback.shared.step() } }
        let v = Float(n / 100)
        if c == .brightness { Hardware.brightness = v }
        else { Hardware.volume = v; if Hardware.muted, v > 0 { Hardware.muted = false; quietly(drawKeys) } }
        readout(animate: true)
    }

    /// Bars, one for every 2%, rise towards the handle. `lean` is how far the finger is past the level, in percent.
    private func drawLevel(_ lean: CGFloat, in width: CGFloat? = nil) {
        let pitch = (width ?? trackBox.width) / 50, at = max(0, min(100, CGFloat(level) + lean)) / 2, off = open == .volume && (Hardware.muted || Hardware.volume == nil)
        for (i, r) in rungs.enumerated() {
            let d = abs(CGFloat(i) - at), near = max(0, 1 - d / 13)
            r.opacity = Float(max(0, min(1, (d * pitch - Handle.grip.width / 2 - 4) / 3)))       // none peek out from under the handle
            r.bounds = CGRect(x: 0, y: 0, width: 2.5, height: 12 + 11 * near * near * (3 - 2 * near))
            r.position = CGPoint(x: CGFloat(i) * pitch, y: 0)
            r.backgroundColor = Palette.p3(1, 1, 1, CGFloat(i) > at ? 0.26 : off ? 0.4 : 0.72).cgColor
        }
        handle.position = CGPoint(x: at * pitch, y: 0)
        handle.set(beyond >= 3 ? "11" : open == .volume && Hardware.volume == nil ? "–" : "\(Int(level.rounded()))", off: off)
    }

    private func letGo() {
        holdRepeat?.invalidate(); holdRepeat = nil
        let held = grip != nil || onTrack; grip = nil; onTrack = false
        if open != nil, held {
            // A finger rolls as it lifts. A tiny move right at the end was not meant.
            if let s = steady, CACurrentMediaTime() - s.at < 0.12, abs(level - s.level) <= 2 { step(to: s.level, quiet: true) }
            animated(Motion.release) { drawLevel(0) }
        }
        keyAt = nil; steady = nil; changed = 0
    }

    /// The list goes where the finger goes, with a tick for each session that passes.
    private func drag(_ x: CGFloat) {
        guard let s = swipe else { return }
        if !s.moving {
            guard abs(x - s.x) > 8 else { return }
            swipe = (s.x + (x > s.x ? 8 : -8), s.from, true); aim(nil)
        }
        guard let s = swipe else { return }
        let was = leading(scroll), now = CACurrentMediaTime()
        trail = trail.filter { now - $0.at < 0.1 } + [(x, now)]
        quietly { slide(to: s.from + s.x - x) }
        if leading(scroll) != was { Feedback.shared.tick() }
    }
    /// Lets go: a flick carries it on, and it comes to rest with a session at the edge.
    private func settleList() {
        guard let s = swipe else { return }
        swipe = nil
        guard !cells.isEmpty else { return }
        let now = CACurrentMediaTime(), recent = trail.filter { now - $0.at < 0.1 }
        let speed = recent.count > 1 ? (recent.first!.x - recent.last!.x) / CGFloat(max(0.05, recent.last!.at - recent.first!.at)) : 0
        let aimed = scroll + max(-220, min(220, speed * 0.18)); var i = leading(aimed)
        if i == leading(s.from), abs(speed) > 150 { i += speed > 0 ? 1 : -1 }       // a short flick still turns one
        i = max(0, min(cells.count - 1, i))
        animated(Motion.resize) { slide(to: aimed > listEnd - 20 ? listEnd : cells[i].x) }
    }

    private func choose(_ t: Target) {
        switch t {
        case .mascot:
            if waiting.isEmpty, Eggs.tickled() {
                mode = rest; home.somersault(); if !calm { Sparks.fly(in: sparks, from: CGPoint(x: homeSpot.x, y: 16), width: Self.size.width) }
            }
            else if mode == .sessions { mode = rest }
            else if let s = front, mode != .waiting {               // banner tucked away
                if asks.contains(where: { $0.session == s.id }) { call(); if asked == nil { s.open() } }     // bring Allow back
                else { s.open() }
            }
            else { scroll = 0; mode = .sessions; revertSoon(8) }
        case .back, .next: turn(t == .back ? 0 : 1); revertSoon(8)
        case .banner: named?.open()
        case .allow: if let a = asked, a == armed { touchID = a.id; onAllow?(a); quietly(drawBanner) }      // the sensor, not this tap, approves
        case .session(let i): if shown.indices.contains(i) { shown[i].open() }
        case .readout where open != nil: mode = rest
        case .readout:
            peek = nil                                              // live work, then tokens, then tokens with cache
            if live != nil { showTokens = true }
            else if withCache { withCache = false; showTokens = false } else { withCache = true }
            if snap.ready { drawRibbon() }; readout(animate: true); revertSoon(8)
        case .meeting:
            if let call = meeting?.join { NSWorkspace.shared.open(call); onJoin?() }
            else if let cal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") { NSWorkspace.shared.open(cal) }
        case .fiveHour, .week:
            guard let l = limits, let w = t == .fiveHour ? l.fiveHour : l.week, let at = w.resets else { return }
            func left(_ s: TimeInterval) -> String { let m = max(0, Int(s / 60)); return m >= 1440 ? "\(m / 1440)d \(m % 1440 / 60)h" : Self.span(s) }
            peek = (left(at.timeIntervalSinceNow), "to reset"); mode = rest
            readout(animate: true); revertSoon(4)
        case .mute:
            Hardware.muted.toggle(); quietly { drawKeys(); drawLevel(0) }; readout(animate: true)
        case .brightness: if open == .brightness { mode = rest } else { show(.brightness) }     // reached by sliding here, or by VoiceOver
        case .volume: if open == .volume { mode = rest } else { show(.volume) }
        case .minus, .plus: break                                   // already acted, on the way down
        }
    }

    // MARK: VoiceOver

    private final class Key: NSAccessibilityElement {
        var press: () -> Void = {}
        override func accessibilityPerformPress() -> Bool { press(); return true }
    }
    override func isAccessibilityElement() -> Bool { false }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? { "Ember" }
    override func accessibilityChildren() -> [Any]? {
        func limit(_ name: String, _ w: PlanLimits.Window?) -> String {
            guard let w else { return "\(name) limit, no reading yet" }
            return "\(name) limit, \(Int(w.used.rounded())) percent used, " + (w.short == nil ? "on track" : "runs out early at this pace")
        }
        var keys: [(Target, String)] = [(.mascot, mode == .sessions ? "Close session list" : "Show sessions, \(snap.sessions.filter(\.busy).count) working")]
        switch mode {
        case .ribbon:
            keys.append((.readout, "\(said.0) \(said.1)"))
            if let m = meeting { keys.append((.meeting, "\(m.title), \(m.when)\(m.join == nil ? "" : ", join call")")) }
        case .sessions:
            for (i, s) in shown.enumerated() {
                let state = s.state == .waiting ? s.need : s.busy ? "working" : "idle"
                keys.append((.session(i), "\(s.name), \(state)" + (s.fill.map { ", memory \(Int($0)) percent full" } ?? "")))
            }
            if listW > 0 { keys += [(.back, "Earlier sessions"), (.next, "More sessions")] }
        case .waiting:
            if let s = named { keys.append((.banner, "Open \(s.name), \(asked.map { "wants to run \($0.text)" } ?? s.need)")) }
            if let a = asked { keys.append((.allow, "Allow \(a.text), needs Touch ID")) }
        case .slider(let c):
            keys += [(.readout, "\(said.0) \(said.1), close")] + (canMute ? [(.mute, Hardware.muted ? "Unmute" : "Mute")] : []) + [(.minus, "Decrease"), (.plus, "Increase")]
        }
        if open == nil {
            if let l = limits { keys += [(.fiveHour, limit("Five hour", l.fiveHour)), (.week, limit("Weekly", l.week))] }
        }
        keys += [(.brightness, "Brightness, \(Int((Hardware.brightness ?? 0) * 100)) percent" + (open == .brightness ? ", close" : "")),
                 (.volume, (Hardware.volume.map { Hardware.muted ? "Volume, muted" : "Volume, \(Int($0 * 100)) percent" } ?? "No volume control") + (open == .volume ? ", close" : ""))]
        return keys.map { t, name in
            let k = Key(); k.setAccessibilityRole(.button); k.setAccessibilityLabel(name)
            k.setAccessibilityParent(self); k.setAccessibilityFrameInParentSpace(frame(of: t))
            k.press = { [weak self] in
                self?.armed = self?.asked           // no finger lands first
                guard let self else { return }
                if t == .minus || t == .plus { self.nudge(t == .plus ? 1 : -1); self.letGo(); self.revertSoon(12) } else { self.choose(t) }
            }
            return k
        }
    }
}
