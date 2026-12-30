import Foundation

struct PlanLimits: Equatable {
    struct Window: Equatable {
        let used: Double, resets: Date?, length: TimeInterval
        /// How much of the window's time has passed, 0 to 1.
        var gone: Double? { resets.map { max(0, min(1, 1 - $0.timeIntervalSinceNow / length)) } }
        /// Where the percentage lands at the reset if you carry on like this. The first tenth of a
        /// window counts as a whole tenth, so one early burst does not cry wolf.
        var landing: Double { used / max(gone ?? 1, 0.1) }
        /// How long before the reset it runs out at this pace, or nil if it lasts.
        var short: TimeInterval? { landing >= 100 ? length * (1 - 100 / landing) : nil }
    }
    var fiveHour: Window?, week: Window?, seen = Date()
    /// Only Claude Code on this Mac reports in, so use on a phone or the web shows up late.
    var old: Bool { seen.timeIntervalSinceNow < -1800 }
}

/// Reads the percentages that the ember-limits mod saves from inside Claude Code.
final class LimitsReader {
    static let file = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Ember/limits.json")
    var onChange: ((PlanLimits?) -> Void)?

    /// Whether Claude Code has the plugin that saves them.
    static var connected: Bool {
        let f = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
        guard let d = try? JSONSerialization.jsonObject(with: Data(contentsOf: f)) as? [String: Any] else { return false }
        if ((d["env"] as? [String: Any])?["CLAUDE_CODE_PLUGIN_DIRS"] as? String ?? "").contains("ember-limits") { return true }
        return (d["enabledPlugins"] as? [String: Any])?["ember-limits@ember"] as? Bool == true
    }
    /// Returns what went wrong, or nil. Takes a few seconds, so not on the main thread.
    static func connect() -> String? { Support.run("limits", "on") }
    private var timer: Timer?

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.read() }
        read()
    }

    private func read() {
        guard let data = try? Data(contentsOf: Self.file),
              let d = try? JSONSerialization.jsonObject(with: data) as? [String: [String: Any]] else { return }
        // A window past its reset time says nothing about now, so it shows a dash.
        func window(_ k: String, _ hours: Double) -> PlanLimits.Window? {
            guard let w = d[k], let used = (w["percentUsed"] as? NSNumber)?.doubleValue else { return nil }
            let resets = (w["resetsAt"] as? String).flatMap(UsageStore.epoch).map(Date.init(timeIntervalSince1970:))
            if let r = resets, r < Date() { return nil }
            return .init(used: used.isNaN ? 0 : max(0, min(999, used)), resets: resets, length: hours * 3600)
        }
        let seen = (try? FileManager.default.attributesOfItem(atPath: Self.file.path)[.modificationDate]) as? Date
        let l = PlanLimits(fiveHour: window("five_hour", 5), week: window("seven_day", 168), seen: seen ?? .distantPast)
        onChange?(l.fiveHour == nil && l.week == nil ? nil : l)
    }
}
