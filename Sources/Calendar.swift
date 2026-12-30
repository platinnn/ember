import AppKit
import EventKit

/// The next event from the Mac's own Calendar, from an hour before it starts.
final class NextMeeting {
    struct Info: Equatable { let title: String, when: String; let soon: Bool, tint: NSColor; var join: URL? = nil }
    var onChange: ((Info?) -> Void)?
    private let store = EKEventStore()
    private var timer: Timer?, ear: Timer?, changes: NSObjectProtocol?
    private var near = false, callSince: Date?, shown: String?, tapped: (id: String, at: Date)?, joinedID: String?
    private let queue = DispatchQueue(label: "ember.call", qos: .utility)
    static var on: Bool {
        get { UserDefaults.standard.object(forKey: "meetings") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "meetings") }
    }

    enum Access { case never, refused, given }
    static var access: Access {
        let s = EKEventStore.authorizationStatus(for: .event)
        if #available(macOS 14, *), s == .fullAccess { return .given }
        return s == .notDetermined ? .never : s == .authorized ? .given : .refused
    }
    var calendars: Int { Self.access == .given ? store.calendars(for: .event).count : 0 }

    /// macOS's question comes up only after Connect. The exception is an update: macOS ties the
    /// permission to one exact build, so a new one has to ask again for what was already allowed.
    func start() {
        note()
        guard Self.on, Self.access == .given || Self.access == .never && UserDefaults.standard.bool(forKey: "calendarAllowed") else { return }
        connect()
    }
    func connect(_ done: @escaping () -> Void = {}) {
        let ready: (Bool, Error?) -> Void = { [weak self] ok, _ in
            DispatchQueue.main.async { UserDefaults.standard.set(ok, forKey: "calendarAllowed"); self?.note(); if ok, Self.on { self?.watch() }; done() }
        }
        if #available(macOS 14, *) { store.requestFullAccessToEvents(completion: ready) }
        else { store.requestAccess(to: .event, completion: ready) }
    }
    /// For --status: run from a terminal, that would report the terminal's own permission.
    private func note() { UserDefaults.standard.set("\(Self.access)", forKey: "calendarAccess") }
    func stop() {
        timer?.invalidate(); timer = nil; ear?.invalidate(); ear = nil; callSince = nil
        if let c = changes { NotificationCenter.default.removeObserver(c) }; changes = nil
        onChange?(nil)
    }

    private func watch() {
        guard timer == nil else { return }
        changes = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in self?.refresh() }
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in self?.refresh() }
        ear = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in self?.listen() }
        refresh()
    }

    /// Join was tapped, so stop asking.
    func joined() { if let shown { tapped = (shown, Date()); refresh() } }

    /// Looks for a call only around a meeting: from 15 minutes before one until 5 after its start.
    private func listen() {
        guard near else { callSince = nil; return }
        queue.async { [weak self] in
            let on = Call.isOn()
            DispatchQueue.main.async {
                guard let self, on != (self.callSince != nil) else { return }
                self.callSince = on ? Date() : nil; self.refresh()
            }
        }
    }
    private static func id(_ e: EKEvent) -> String { "\(e.eventIdentifier ?? "") \(e.startDate.timeIntervalSince1970)" }

    /// The calendar's colour, lifted so dark ones still show on black.
    private static func vivid(_ c: CGColor?) -> NSColor {
        guard let c = c.flatMap(NSColor.init(cgColor:))?.usingColorSpace(.displayP3) else { return Palette.text }
        return NSColor(colorSpace: .displayP3, hue: c.hueComponent, saturation: min(c.saturationComponent, 0.8),
                       brightness: max(c.brightnessComponent, 0.92), alpha: 1)
    }

    /// The call link in an invitation. Invitations come from other people, so only the known call services count.
    private static func call(_ e: EKEvent) -> URL? {
        let text = [e.url?.absoluteString, e.location, e.notes].compactMap { $0 }.joined(separator: "\n")
        let links = (try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue))?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? []
        return links.compactMap(\.url).first { u in
            guard u.scheme == "https", u.user == nil, u.port == nil, let h = u.host?.lowercased(), h.range(of: "^[a-z0-9.-]+$", options: .regularExpression) != nil else { return false }
            if h == "meet.google.com" { return u.path.range(of: "^/([a-z]{3,4}-[a-z]{4}-[a-z]{3,4}|lookup/[A-Za-z0-9_-]+)$", options: .regularExpression) != nil }   // not its redirect page
            return ["teams.microsoft.com", "teams.live.com", "zoom.us", "webex.com"].contains { h == $0 || h.hasSuffix("." + $0) }
        }
    }

    private func refresh() {
        let now = Date()
        let span = store.predicateForEvents(withStart: now.addingTimeInterval(-300), end: now.addingTimeInterval(3600), calendars: nil)
        let soon = store.events(matching: span)
            .filter { e in !e.isAllDay && e.status != .canceled && e.startDate > now.addingTimeInterval(-300) && e.startDate <= now.addingTimeInterval(3600)
                && !(e.attendees ?? []).contains { $0.isCurrentUser && $0.participantStatus == .declined } }
        near = soon.contains { $0.startDate <= now.addingTimeInterval(900) }
        let next = soon.sorted { $0.startDate < $1.startDate }.first { e in
            let id = Self.id(e)
            guard id != joinedID else { return false }
            guard Call.covers(start: e.startDate, since: callSince, tapped: tapped?.id == id ? tapped?.at : nil) else { return true }
            if callSince != nil, now >= e.startDate { joinedID = id }       // muting or hanging up does not bring it back
            return false
        }
        shown = next.map(Self.id)
        onChange?(next.map { e in
            let m = Int(ceil(e.startDate.timeIntervalSince(now) / 60))
            return Info(title: e.title ?? "Event", when: m <= 0 ? "now" : m < 60 ? "\(m)m" : "\(m / 60)h \(m % 60)m", soon: m <= 5, tint: Self.vivid(e.calendar.cgColor),
                        join: m <= 10 ? Self.call(e) : nil)
        })
    }
}
