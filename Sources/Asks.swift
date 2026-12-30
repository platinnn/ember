import AppKit

/// Permission requests waiting for an answer. EmberAsk, started by Claude Code for each request,
/// announces them. Ember only shows them and says "the person tapped Allow"; EmberAsk then asks for
/// a fingerprint itself. A forged message here can therefore never approve anything.
///
/// Every app on the Mac can overhear these announcements, so they carry only a random id. The
/// command itself is in a file that only this user's account can read.
struct Ask: Equatable { let id: String, session: String, text: String, pid: Int32 }

final class Asks {
    var onChange: (([Ask]) -> Void)?, onMissed: ((String) -> Void)?
    private var all: [Ask] = [], check: Timer?
    private let center = DistributedNotificationCenter.default()
    static let notes = LimitsReader.file.deletingLastPathComponent().appendingPathComponent("asks")
    private func post(_ what: String, _ id: String) {
        center.postNotificationName(.init("local.ember.\(what)"), object: id, userInfo: nil, deliverImmediately: true)
    }

    private static func read(_ id: String) -> Ask? {
        guard UUID(uuidString: id) != nil, let f = try? FileHandle(forReadingFrom: notes.appendingPathComponent(id)) else { return nil }
        defer { try? f.close() }
        guard let t = try? f.read(upToCount: 4096), let d = try? JSONSerialization.jsonObject(with: t) as? [String: String],
              let session = d["session"], let text = d["text"], let pid = d["pid"].flatMap({ Int32($0) }), pid > 1, (1...65).contains(text.count),
              text.unicodeScalars.allSatisfy({ (0x20...0x7E).contains($0.value) }) else { return nil }
        return Ask(id: id, session: session, text: text, pid: pid)
    }

    func start() {
        center.addObserver(forName: .init("local.ember.ask"), object: nil, queue: .main) { [weak self] n in
            guard let self, self.all.count < 8, let id = n.object as? String, !self.all.contains(where: { $0.id == id }),
                  let ask = Self.read(id) else { return }
            self.all.append(ask); self.post("heard", id); self.onChange?(self.all)
            if self.check == nil { self.check = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.sweep() } }
        }
        center.addObserver(forName: .init("local.ember.done"), object: nil, queue: .main) { [weak self] n in
            guard let self, let id = n.object as? String, self.all.contains(where: { $0.id == id }) else { return }
            self.all.removeAll { $0.id == id }; self.onChange?(self.all)
        }
        center.addObserver(forName: .init("local.ember.missed"), object: nil, queue: .main) { [weak self] n in
            if let id = n.object as? String { self?.onMissed?(id) }
        }
    }
    func allow(_ a: Ask) { post("go", a.id) }

    /// A helper that was killed cannot say it is done.
    private func sweep() {
        let gone = all.filter { kill($0.pid, 0) != 0 }
        for a in gone { try? FileManager.default.removeItem(at: Self.notes.appendingPathComponent(a.id)) }
        if !gone.isEmpty { all.removeAll(where: gone.contains); onChange?(all) }
        if all.isEmpty { check?.invalidate(); check = nil }
    }
}

/// Whether Claude Code runs EmberAsk, which is one entry in its settings. The bundled script does
/// the editing: it saves a copy first and leaves everything else in the file as it was.
enum Approvals {
    static var on: Bool {
        let f = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
        guard let d = try? JSONSerialization.jsonObject(with: Data(contentsOf: f)) as? [String: Any],
              let groups = (d["hooks"] as? [String: Any])?["PermissionRequest"] as? [[String: Any]] else { return false }
        return groups.contains { ($0["hooks"] as? [[String: Any]] ?? []).contains { ($0["command"] as? String ?? "").contains("/EmberAsk") } }
    }
    /// Returns what went wrong, or nil.
    static func set(_ on: Bool) -> String? {
        Support.run("approvals", on ? "on" : "off")
    }
}

/// The two small scripts that change Claude Code's setup. install.sh and uninstall.sh use them too.
enum Support {
    static func run(_ name: String, _ word: String) -> String? {
        guard let script = Bundle.main.url(forResource: name, withExtension: nil) else { return "Ember is missing a file. Install it again." }
        let p = Process(), out = Pipe(), python = name == "approvals"
        p.executableURL = URL(fileURLWithPath: python ? "/usr/bin/python3" : "/bin/zsh"); p.arguments = [python ? "-I" : "-f", script.path, word]
        p.standardOutput = out; p.standardError = out; p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return error.localizedDescription }
        let late = DispatchWorkItem { p.terminate() }; DispatchQueue.global().asyncAfter(deadline: .now() + 60, execute: late)
        let said = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        p.waitUntilExit(); late.cancel()
        return p.terminationStatus == 0 ? nil : said.isEmpty ? "That did not work. Try again." : String(said.prefix(200))
    }
}
