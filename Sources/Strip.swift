import AppKit

/// Apple shipped two Touch Bars, with the same height and dot size:
///
///   1004 points  beside a physical Esc key    16-inch 2019, 13-inch 2020, M1 and M2
///   1085 points  with Esc on the glass        13- and 15-inch, 2016 to 2019
///
/// The 81 points between them are the Esc key and its gap. So Ember draws an Esc key there, and
/// everything else keeps its size and place on every Mac.
enum Strip {
    /// EMBER_STRIP=1085 (or 1004) draws that strip in a window instead, to check it without the Mac.
    static let pretend = ProcessInfo.processInfo.environment["EMBER_STRIP"].flatMap(Double.init).map { CGFloat($0) }
    static let width: CGFloat? = pretend ?? measured ?? byModel
    static var needsEsc: Bool { (width ?? 0) - StripView.size.width >= EscKey.size.width }

    /// The older DFRGetScreenSize says 1085 on every Mac, so ask the display itself.
    private static var measured: CGFloat? {
        typealias Main = @convention(c) () -> UnsafeRawPointer?
        typealias Size = @convention(c) (UnsafeRawPointer) -> CGSize
        let lib = dlopen("/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation", RTLD_NOW)
        guard let main = dlsym(lib, "DFRTouchBarGetMain"), let size = dlsym(lib, "DFRTouchBarGetScreenSize"),
              let bar = unsafeBitCast(main, to: Main.self)() else { return nil }
        let w = unsafeBitCast(size, to: Size.self)(bar).width
        return w >= StripView.size.width && w < 1400 ? w : nil
    }
    private static var byModel: CGFloat? {
        var n = 0; sysctlbyname("hw.model", nil, &n, nil, 0)
        var c = [CChar](repeating: 0, count: max(n, 1)); sysctlbyname("hw.model", &c, &n, nil, 0)
        switch String(cString: c) {
        case "MacBookPro13,2", "MacBookPro13,3", "MacBookPro14,2", "MacBookPro14,3",
             "MacBookPro15,1", "MacBookPro15,2", "MacBookPro15,3", "MacBookPro15,4": return 1085
        case "MacBookPro16,1", "MacBookPro16,2", "MacBookPro16,3", "MacBookPro16,4", "MacBookPro17,1", "Mac14,7": return 1004
        default: return nil
        }
    }
}

/// The strip, plus an Esc key on Macs that only have one on the glass. Ember covers the system's.
final class StripRoot: NSView {
    let esc = EscKey(frame: NSRect(origin: .zero, size: EscKey.size))
    private let wide: CGFloat
    init(_ strip: StripView) {
        wide = Strip.width ?? StripView.size.width
        super.init(frame: NSRect(x: 0, y: 0, width: wide, height: 30))
        wantsLayer = true; layer!.backgroundColor = .black
        strip.setFrameOrigin(NSPoint(x: wide - StripView.size.width, y: 0)); addSubview(strip)
        if Strip.needsEsc { addSubview(esc) }
    }
    required init?(coder: NSCoder) { fatalError() }
    override var intrinsicContentSize: NSSize { NSSize(width: wide, height: 30) }
}

/// Presses the real Esc for the app in front. macOS asks once for Accessibility access; until
/// then a tap steps aside, which brings back the system's own Esc key.
final class EscKey: NSView {
    static let size = NSSize(width: 64, height: 30)
    static var allowed: Bool { CGPreflightPostEventAccess() }
    var onBlocked: (() -> Void)?
    private let cap = CALayer(), word = Label(roundedFont(15, .medium))
    private var inside = false { didSet { quietly { cap.backgroundColor = (inside ? Palette.p3(1, 1, 1, 0.24) : Palette.key).cgColor } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true; allowedTouchTypes = .direct
        cap.frame = CGRect(x: 0, y: Cap.y, width: 64, height: Cap.height); cap.cornerRadius = Cap.radius; layer!.addSublayer(cap)
        word.set("esc", Palette.text, x: 0); word.frame.origin.x = 32 - word.textWidth / 2; layer!.addSublayer(word)
        inside = false; cap.backgroundColor = Palette.key.cgColor
        setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel("Escape")
    }
    required init?(coder: NSCoder) { fatalError() }

    override func touchesBegan(with event: NSEvent) { inside = true; Feedback.shared.press() }
    override func touchesMoved(with event: NSEvent) {
        if let x = event.touches(matching: .moved, in: self).first?.location(in: self).x { inside = x < bounds.width + 8 }
    }
    override func touchesEnded(with event: NSEvent) { if inside { press() }; inside = false; Feedback.shared.release() }
    override func touchesCancelled(with event: NSEvent) { inside = false }
    override func accessibilityPerformPress() -> Bool { press(); return true }

    private func press() {
        guard Self.allowed else { CGRequestPostEventAccess(); onBlocked?(); return }
        for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: down)?.post(tap: .cghidEventTap) }
    }
}
