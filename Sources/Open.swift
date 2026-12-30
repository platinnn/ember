import AppKit

extension UsageStore.Session {
    /// Brings this session to the front: its own page in the Claude app, or the window it runs in.
    func open() {
        if let host, host.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil,
           let url = URL(string: "claude://code/\(state == .waiting ? "needs-input" : "continue")?session=\(host)") {
            NSWorkspace.shared.open(url)
            return
        }
        var p = pid                             // a terminal session: climb to the app that owns it
        while p > 1 {
            if let app = NSRunningApplication(processIdentifier: p), app.activationPolicy == .regular { app.activate(); return }
            // The short form: Terminal starts shells through "login", which is root's, and the long one refuses those.
            var info = proc_bsdshortinfo(); let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
            guard proc_pidinfo(p, PROC_PIDT_SHORTBSDINFO, 0, &info, size) == size else { return }
            p = Int32(info.pbsi_ppid)
        }
    }
}
