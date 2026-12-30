// EmberAsk: lets a fingerprint answer a Claude Code permission request from the Touch Bar.
//
// Claude Code runs this as a PermissionRequest hook, alongside its own dialog, with the request on
// standard input. It shows the command on the strip; if the person taps Allow there, it asks for
// Touch ID and only a match prints "allow". In every other case it prints nothing, which leaves
// the decision with Claude Code's own dialog. It can never deny, and never changes a rule.
import AppKit
import LocalAuthentication

func leave() -> Never { exit(0) }
/// The Touch ID prompt is one line, and hides text that does not fit. About 750 points are free,
/// and "Touch ID to run:" takes up to 150 of them, depending on the language.
func fits(_ s: String) -> Bool { NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: 15)]).size().width <= 600 }

guard let request = try? JSONSerialization.jsonObject(with: FileHandle.standardInput.readDataToEndOfFile()) as? [String: Any],
      let session = request["session_id"] as? String, request["tool_name"] as? String == "Bash",
      let input = request["tool_input"] as? [String: Any], let command = input["command"] as? String,
      // Anything that would change how it runs, and is not on the strip, goes to Claude Code's dialog.
      Set(input.keys).isSubset(of: ["command", "description", "timeout", "run_in_background", "dangerouslyDisableSandbox"]),
      ["run_in_background", "dangerouslyDisableSandbox"].allSatisfy({ input[$0] == nil || input[$0] as? Bool == false }),
      // Short, single-line, plain characters only: what is approved must be exactly what is seen.
      (1...65).contains(command.count), command.unicodeScalars.allSatisfy({ (0x20...0x7E).contains($0.value) }),
      !command.contains("   "), fits(command),
      LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else { leave() }

let id = UUID().uuidString, center = DistributedNotificationCenter.default(), home = FileManager.default.homeDirectoryForCurrentUser
let sessions = home.appendingPathComponent(".claude/sessions"), notes = home.appendingPathComponent("Library/Application Support/Ember/asks"), note = notes.appendingPathComponent(id)
var heard = false, seenWaiting = false, sensor: LAContext?, turn: Int32 = -1, age = 0

func post(_ what: String, _ body: String) { center.postNotificationName(.init("local.ember.\(what)"), object: body, userInfo: nil, deliverImmediately: true) }
/// One prompt at a time on this Mac, and two quiet seconds after each, so a finger meant for one
/// request cannot land on another that takes its place.
func takeTurn() -> Bool {
    turn = open(notes.appendingPathComponent("sensor").path, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
    var s = stat()
    guard turn >= 0, flock(turn, LOCK_EX | LOCK_NB) == 0, fstat(turn, &s) == 0,
          s.st_size == 0 || abs(Date().timeIntervalSince1970 - Double(s.st_mtimespec.tv_sec)) >= 3 else { if turn >= 0 { close(turn) }; turn = -1; return false }
    return true
}
func finish(allowed: Bool = false) -> Never {
    if turn >= 0 { pwrite(turn, "1", 1, 0); futimes(turn, nil) }
    sensor?.invalidate(); try? FileManager.default.removeItem(at: note); post("done", id)
    if allowed { print(#"{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}"#) }
    leave()
}
func record() -> [String: Any]? {
    for f in (try? FileManager.default.contentsOfDirectory(at: sessions, includingPropertiesForKeys: nil)) ?? [] where f.pathExtension == "json" {
        if let d = try? Data(contentsOf: f), let r = try? JSONSerialization.jsonObject(with: d) as? [String: Any], r["sessionId"] as? String == session { return r }
    }
    return nil
}

for s in [SIGTERM, SIGINT, SIGHUP] { signal(s, SIG_IGN) }
let ends = [SIGTERM, SIGINT, SIGHUP].map { s -> DispatchSourceSignal in
    let d = DispatchSource.makeSignalSource(signal: s, queue: .main); d.setEventHandler { finish() }; d.resume(); return d
}

center.addObserver(forName: .init("local.ember.heard"), object: id, queue: .main) { _ in heard = true }
center.addObserver(forName: .init("local.ember.go"), object: id, queue: .main) { _ in
    // Any program can send this, so it only ever raises the prompt, and once per request: a prompt
    // that was cancelled or failed never comes back. Nobody reads and taps within a second.
    guard sensor == nil else { return }
    guard age >= 2, takeTurn() else { post("missed", id); return }
    let c = LAContext(); c.localizedFallbackTitle = ""; sensor = c        // a fingerprint only, never a typed password
    // One line, command first: macOS shows only the first line on the Touch Bar, beside the sensor.
    c.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: "run: \(command)") { ok, _ in
        DispatchQueue.main.async { finish(allowed: ok) }
    }
}

// Gone as soon as the request is answered elsewhere, Ember is not running, or Claude Code quits.
Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
    age += 1
    let waiting = record()?["status"] as? String == "waiting"
    if waiting { seenWaiting = true }
    if getppid() == 1 || (age >= 4 && !heard) || (seenWaiting && !waiting) || (age > 20 && !seenWaiting) || age > 1180 { finish() }
}
// Any app can overhear the announcement, so it carries only the id. The command goes in a file that
// only this account can read, and that goes away with the request.
try? FileManager.default.createDirectory(at: notes, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
guard let body = try? JSONSerialization.data(withJSONObject: ["session": session, "text": command, "pid": String(getpid())]),
      FileManager.default.createFile(atPath: note.path, contents: body, attributes: [.posixPermissions: 0o600]) else { leave() }
post("ask", id)
RunLoop.main.run()
