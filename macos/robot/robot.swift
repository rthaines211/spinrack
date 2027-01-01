// Uses a Mac app the way a person does: finds what VoiceOver would read, presses it, types,
// and takes pictures. For the robot tests of LCS (start.sh, update.sh).
//
//   robot <app name or bundle id> <command> ...
//     see <words> [seconds]     waits until the words are on screen and prints what has them
//     gone <words> [seconds]    waits until they aren't
//     press <words> [seconds]   waits for a button, link, row or menu item with them, presses it
//     read <words>              what the words' own element says, in full
//     type <text>               types it where the keyboard is
//     key <name>                return, escape, right, left, cmd-shift-g, cmd-q ...
//     tree                      everything there is to see
//
// <words> is a regular expression, any case, anywhere in the text. Needs the Accessibility
// permission (GitHub's Macs have it; on your own, macOS asks once for Terminal).
import AppKit
import ApplicationServices

func fail(_ s: String) -> Never { FileHandle.standardError.write(Data((s + "\n").utf8)); exit(1) }

let args = Array(CommandLine.arguments.dropFirst())
guard args.count >= 2 else { fail("usage: robot <app> see|gone|press|read|type|key|tree ...") }
guard AXIsProcessTrusted() else { fail("robot may not use other apps: System Settings > Privacy & Security > Accessibility") }
let (name, command) = (args[0], args[1])
let words = args.count > 2 ? args[2] : ""
let limit = Date().addingTimeInterval(args.count > 3 ? Double(args[3]) ?? 20 : 20)

func app() -> NSRunningApplication? {
    NSWorkspace.shared.runningApplications.first {
        !$0.isTerminated && ($0.bundleIdentifier == name || $0.localizedName == name)
    }
}

func get(_ e: AXUIElement, _ what: String) -> AnyObject? {
    var v: AnyObject?
    return AXUIElementCopyAttributeValue(e, what as CFString, &v) == .success ? v : nil
}

/// All that is said of one element: title, description, value, help.
func text(_ e: AXUIElement) -> String {
    var all: [String] = []
    for a in ["AXTitle", "AXDescription", "AXValue", "AXHelp"] {
        if let s = get(e, a) as? String, !s.isEmpty, !all.contains(s) { all.append(s) }
    }
    return all.joined(separator: " | ")
}

func actions(_ e: AXUIElement) -> [String] {
    var a: CFArray?
    return AXUIElementCopyActionNames(e, &a) == .success ? a as? [String] ?? [] : []
}

/// Goes through the app's windows and its menu bar; `visit` says whether to go on.
@discardableResult
func walk(_ e: AXUIElement, _ depth: Int = 0, _ visit: (AXUIElement, Int) -> Bool) -> Bool {
    if depth > 60 { return true }
    if !visit(e, depth) { return false }
    for c in get(e, "AXChildren") as? [AXUIElement] ?? [] where !walk(c, depth + 1, visit) { return false }
    return true
}

func root() -> AXUIElement? {
    guard let a = app() else { return nil }
    let e = AXUIElementCreateApplication(a.processIdentifier)
    AXUIElementSetMessagingTimeout(e, 5)
    // What VoiceOver says to an app when it starts: Flutter then tells what is in its window.
    AXUIElementSetAttributeValue(e, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
    return e
}

func find(_ words: String, pressable: Bool) -> AXUIElement? {
    guard let root = root() else { return nil }
    var found: AXUIElement?
    walk(root) { e, _ in
        guard text(e).range(of: words, options: [.regularExpression, .caseInsensitive]) != nil else { return true }
        if pressable && ((get(e, "AXEnabled") as? Bool) == false || !actions(e).contains("AXPress")) { return true }
        found = e
        return false
    }
    return found
}

func wait(for what: () -> AXUIElement?) -> AXUIElement? {
    repeat {
        if let e = what() { return e }
        usleep(300_000)
    } while Date() < limit
    return nil
}

func send(_ code: CGKeyCode, _ flags: CGEventFlags = [], _ typed: String? = nil) {
    for down in [true, false] {
        guard let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else { fail("can't make a key press") }
        e.flags = flags
        if let typed { e.keyboardSetUnicodeString(stringLength: typed.utf16.count, unicodeString: Array(typed.utf16)) }
        e.post(tap: .cghidEventTap)
        usleep(20_000)
    }
}

switch command {
case "see":
    guard let e = wait(for: { find(words, pressable: false) }) else { fail("never seen: \(words)") }
    print(text(e))
case "gone":
    while find(words, pressable: false) != nil {
        if Date() > limit { fail("still there: \(words)") }
        usleep(300_000)
    }
case "press":
    guard let e = wait(for: { find(words, pressable: true) }) else { fail("nothing to press: \(words)") }
    let said = text(e)
    let r = AXUIElementPerformAction(e, "AXPress" as CFString)
    // A button that opens a question answers only once the question is gone.
    guard r == .success || r == .cannotComplete else { fail("couldn't press \(said): \(r.rawValue)") }
    print("pressed: \(said)")
case "read":
    guard let e = find(words, pressable: false) else { fail("not there: \(words)") }
    print(text(e))
case "type":
    app()?.activate()
    for c in words { send(0, [], String(c)) }
case "key":
    app()?.activate()
    var parts = words.lowercased().split(separator: "-").map(String.init)
    let keys: [String: CGKeyCode] = ["return": 36, "escape": 53, "right": 124, "left": 123, "space": 49,
                                     "g": 5, "q": 12, "w": 13, "s": 1]
    guard let k = keys[parts.removeLast()] else { fail("no such key: \(words)") }
    var flags: CGEventFlags = []
    for p in parts { flags.insert(p == "cmd" ? .maskCommand : p == "shift" ? .maskShift : p == "ctrl" ? .maskControl : .maskAlternate) }
    send(k, flags)
case "tree":
    guard let r = root() else { fail("\(name) isn't running") }
    sleep(1)
    walk(r) { e, depth in
        let role = get(e, "AXRole") as? String ?? "?"
        if role == "AXMenuBar" && words != "menus" { return true }
        let t = text(e)
        if !t.isEmpty || actions(e).contains("AXPress") {
            print(String(repeating: " ", count: depth) + role + (actions(e).contains("AXPress") ? "* " : " ") + t.replacingOccurrences(of: "\n", with: " / "))
        }
        return true
    }
default:
    fail("unknown command: \(command)")
}
