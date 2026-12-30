import Foundation
import CoreServices

/// Reads token counts from Claude Code's local logs. Only usage numbers, ids and
/// timestamps are kept; message text is never stored, and nothing leaves this Mac.
final class UsageStore {
    static let slots = 132, slotSeconds = 300.0 // 5-minute columns, up to 11 hours

    struct Tokens { var fresh = 0, cached = 0 } // fresh = input + cache writes + output
    struct Session {
        enum State { case busy, waiting, idle }
        let id: String, name: String, state: State
        let need: String                        // what it wants from you, in a few words
        let host: String?, pid: Int32           // its id in the Claude app, and its process
        let started: Double, since: Date        // since: when it last changed state
        var fill: Double? = nil                 // how full its memory is, in percent
        var busy: Bool { state == .busy }
    }
    struct Snapshot {
        var columns = [Tokens](repeating: Tokens(), count: UsageStore.slots)
        var lastSlot = 0                        // absolute slot number of the rightmost column
        var today = Tokens()
        var sessions: [Session] = []
        var ready = false
    }

    var onChange: ((Snapshot) -> Void)?

    private let queue = DispatchQueue(label: "ember.usage", qos: .userInitiated)
    private let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude")
    private var offsets: [String: Int] = [:]
    private var seen: [String: (slot: Int, tokens: Tokens)] = [:]
    private var buckets: [Int: Tokens] = [:]    // keyed by absolute slot number
    private var snap = Snapshot()
    /// Early in the day the ribbon still reaches back into yesterday.
    private var cutoff = min(UsageStore.midnight, Date().timeIntervalSince1970 - Double(slots) * slotSeconds)
    private static var midnight: Double { Calendar.current.startOfDay(for: Date()).timeIntervalSince1970 }
    private var stream: FSEventStreamRef?
    private var timer: DispatchSourceTimer?

    func start() {
        queue.async { [self] in
            loadSessions(); publish()
            let t0 = Date()
            scanAll(); snap.ready = true; publish()
            NSLog("Ember: read today's logs in %.2fs, %d messages, %d fresh, %d cached",
                  Date().timeIntervalSince(t0), seen.count, snap.today.fresh, snap.today.cached)
            watch()
            let t = DispatchSource.makeTimerSource(queue: queue)
            t.schedule(deadline: .now() + 5, repeating: 5, leeway: .seconds(1))
            t.setEventHandler { [weak self] in self?.tick() }
            t.resume(); timer = t
        }
    }

    private func publish() {
        let now = Int(Date().timeIntervalSince1970 / Self.slotSeconds), dawn = Int(Self.midnight / Self.slotSeconds)
        snap.lastSlot = now
        snap.columns = (now - Self.slots + 1...now).map { buckets[$0] ?? Tokens() }
        snap.today = buckets.reduce(into: Tokens()) { if $1.key >= dawn { $0.fresh += $1.value.fresh; $0.cached += $1.value.cached } }
        let s = snap; DispatchQueue.main.async { self.onChange?(s) }
    }

    private func tick() {
        let oldest = min(Self.midnight, Date().timeIntervalSince1970 - Double(Self.slots) * Self.slotSeconds)
        if oldest - cutoff > 3600 {             // forget what no longer shows
            cutoff = oldest; let first = Int(oldest / Self.slotSeconds)
            buckets = buckets.filter { $0.key >= first }; seen = seen.filter { $0.value.slot >= first }
        }
        loadSessions(); publish()               // also catches sessions whose process died
    }

    // MARK: Logs

    private func scanAll() {
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        guard let walk = FileManager.default.enumerator(at: root.appendingPathComponent("projects"),
                                                        includingPropertiesForKeys: keys) else { return }
        for case let url as URL in walk where url.pathExtension == "jsonl" {
            guard let m = try? url.resourceValues(forKeys: Set(keys)).contentModificationDate,
                  m.timeIntervalSince1970 >= cutoff else { continue }
            read(url.path)
        }
    }

    /// Reads whatever was appended since last time, up to the last complete line.
    private func read(_ path: String) {
        let fd = open(path, O_RDONLY); guard fd >= 0 else { return }
        defer { close(fd) }
        var st = stat(); guard fstat(fd, &st) == 0 else { return }
        let size = Int(st.st_size)
        var from = offsets[path] ?? 0
        if from > size { from = 0 }             // file was rewritten
        guard size > from else { return }
        let page = Int(getpagesize()), base = from / page * page
        guard let map = mmap(nil, size - base, PROT_READ, MAP_PRIVATE, fd, off_t(base)), map != MAP_FAILED else { return }
        defer { munmap(map, size - base) }

        let start = UnsafeRawPointer(map) + (from - base)
        var end = UnsafeRawPointer(map) + (size - base)
        while end > start, (end - 1).load(as: UInt8.self) != 10 { end -= 1 }
        guard end > start else { return }
        offsets[path] = from + (end - start)

        var p = start
        while let h = Self.nextUsage(p, end) {
            var a = h; while a > p, (a - 1).load(as: UInt8.self) != 10 { a -= 1 }
            let b = memchr(h, 10, end - h).map { UnsafeRawPointer($0) } ?? end
            autoreleasepool { ingest(Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: a), count: b - a, deallocator: .none)) }
            p = min(b + 1, end)
        }
    }

    /// Boyer-Moore-Horspool search for `"usage":{`. Skipping up to nine bytes at a time is
    /// far quicker here than memmem, which stops at every one of JSON's quote marks.
    private static let needle = Array("\"usage\":{".utf8)
    private static let skip: [Int] = {
        var t = [Int](repeating: needle.count, count: 256)
        for (i, b) in needle.dropLast().enumerated() { t[Int(b)] = needle.count - 1 - i }
        return t
    }()
    private static func nextUsage(_ from: UnsafeRawPointer, _ end: UnsafeRawPointer) -> UnsafeRawPointer? {
        needle.withUnsafeBufferPointer { n in skip.withUnsafeBufferPointer { t in
            let last = n.count - 1
            var p = from
            while p + last < end {
                let c = p.load(fromByteOffset: last, as: UInt8.self)
                if c == n[last], memcmp(p, n.baseAddress!, last) == 0 { return p }
                p += t[Int(c)]
            }
            return nil
        } }
    }

    private func ingest(_ line: Data) {
        guard let d = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              d["type"] as? String == "assistant",
              let stamp = d["timestamp"] as? String, let t = Self.epoch(stamp), t >= cutoff,
              let m = d["message"] as? [String: Any], let id = m["id"] as? String,
              let u = m["usage"] as? [String: Any] else { return }
        func n(_ k: String) -> Int { Int(max(0, min(1e12, (u[k] as? NSNumber)?.doubleValue ?? 0))) }
        let tokens = Tokens(fresh: n("input_tokens") + n("cache_creation_input_tokens") + n("output_tokens"),
                            cached: n("cache_read_input_tokens"))
        // One message spans several log lines, and forked sessions copy old ones:
        // count each message once, at its latest value.
        let key = id + "|" + (d["requestId"] as? String ?? "")
        let old = seen[key], slot = old?.slot ?? Int(t / Self.slotSeconds)
        buckets[slot, default: Tokens()].fresh += tokens.fresh - (old?.tokens.fresh ?? 0)
        buckets[slot, default: Tokens()].cached += tokens.cached - (old?.tokens.cached ?? 0)
        seen[key] = (slot, tokens)
    }

    /// "2026-12-30T10:58:27.605Z" to epoch seconds, without a slow formatter.
    static func epoch(_ s: String) -> Double? {
        let c = Array(s.utf8); guard c.count >= 19 else { return nil }
        func v(_ i: Int, _ n: Int) -> Int { c[i..<i + n].reduce(0) { $0 * 10 + Int($1) - 48 } }
        var y = v(0, 4); let mo = v(5, 2), d = v(8, 2)
        if mo <= 2 { y -= 1 }
        let era = y / 400, yoe = y - era * 400
        let doy = (153 * (mo + (mo > 2 ? -3 : 9)) + 2) / 5 + d - 1
        let days = era * 146097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719468
        return Double(days * 86400 + v(11, 2) * 3600 + v(14, 2) * 60 + v(17, 2))
    }

    // MARK: Sessions

    /// Saved per session by the ember-limits mod, after each reply.
    private static let fills = LimitsReader.file.deletingLastPathComponent().appendingPathComponent("memory")
    private static let sample = ProcessInfo.processInfo.environment["EMBER_SAMPLE"] != nil
    private static func fill(_ id: String) -> Double? {
        if sample { return Double(id.utf8.reduce(7) { ($0 * 31 + Int($1)) % 97 }) }
        guard UUID(uuidString: id) != nil, let t = try? String(contentsOf: fills.appendingPathComponent(id), encoding: .utf8) else { return nil }
        return Double(t.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isNaN ? nil : max(0, min(100, $0)) }
    }
    /// Drops the notes of sessions that ended days ago.
    static func tidy() {
        let fm = FileManager.default
        try? fm.createDirectory(at: fills, withIntermediateDirectories: true)
        for f in (try? fm.contentsOfDirectory(at: Asks.notes, includingPropertiesForKeys: nil)) ?? [] where UUID(uuidString: f.lastPathComponent) != nil { try? fm.removeItem(at: f) }   // left by a crash
        for f in (try? fm.contentsOfDirectory(at: fills, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] where UUID(uuidString: f.lastPathComponent) != nil {
            if let d = try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, d.timeIntervalSinceNow < -7 * 86400 { try? fm.removeItem(at: f) }
        }
    }

    /// For filming, or sharing a screen: with a folder set here, only its sessions are on the strip, and no meeting.
    ///   defaults write local.ember.touchbar only ~/Demo        defaults delete local.ember.touchbar only
    static var only: String? {
        UserDefaults.standard.string(forKey: "only").map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath).resolvingSymlinksInPath().path }
    }

    private func loadSessions() {
        let only = Self.only
        let dir = root.appendingPathComponent("sessions")
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        snap.sessions = files.filter { $0.pathExtension == "json" }.compactMap { url in
            guard let data = try? Data(contentsOf: url),
                  let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let pid = d["pid"] as? Int32, pid > 1, kill(pid, 0) == 0 || errno == EPERM else { return nil }
            if let only, !((d["cwd"] as? String ?? "") + "/").hasPrefix(only + "/") { return nil }
            let folder = (d["cwd"] as? String).map { ($0 as NSString).lastPathComponent }
            let state: Session.State = d["status"] as? String == "busy" ? .busy : d["status"] as? String == "waiting" ? .waiting : .idle
            let need: String
            switch d["waitingFor"] as? String {
            case "permission prompt", "sandbox request": need = "needs your OK"
            case "input needed": need = "has a question"
            default: need = "needs you"
            }
            let id = d["sessionId"] as? String ?? url.lastPathComponent
            return Session(id: id,
                           name: Label.clean(d["name"] as? String ?? folder ?? "Session"), state: state, need: need,
                           host: d["entrypoint"] as? String == "claude-desktop" ? d["hostSessionId"] as? String : nil,
                           pid: pid, started: (d["startedAt"] as? NSNumber)?.doubleValue ?? 0,
                           since: (d["statusUpdatedAt"] as? NSNumber).map { Date(timeIntervalSince1970: max(0, min(Date().timeIntervalSince1970, $0.doubleValue / 1000))) } ?? Date(),
                           fill: Self.fill(id))
        }.sorted { $0.started < $1.started }
    }

    // MARK: Watching

    private func watch() {
        var ctx = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                       retain: nil, release: nil, copyDescription: nil)
        let cb: FSEventStreamCallback = { _, info, _, paths, _, _ in
            let me = Unmanaged<UsageStore>.fromOpaque(info!).takeUnretainedValue()
            me.changed(unsafeBitCast(paths, to: NSArray.self) as? [String] ?? [])
        }
        // NoDefer: the first change after a quiet spell arrives at once, so the strip answers as you press Return.
        let flags = kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer
        guard let s = FSEventStreamCreate(nil, cb, &ctx,
                                          [root.path + "/projects", root.path + "/sessions"] as CFArray,
                                          FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.5, UInt32(flags)) else { return }
        FSEventStreamSetDispatchQueue(s, queue); FSEventStreamStart(s); stream = s
    }

    private func changed(_ paths: [String]) {
        for p in Set(paths) where p.hasSuffix(".jsonl") { read(p) }
        if paths.contains(where: { $0.contains("/sessions/") }) { loadSessions() }
        publish()
    }
}
