// What YabaiBar stores (settings.json), the profiles, the list of shortcut actions, and how settings become yabai commands.
import AppKit
import Carbon.HIToolbox

// MARK: files

enum Paths {
    static let home = FileManager.default.homeDirectoryForCurrentUser
    static let dir = home.appendingPathComponent("Library/Application Support/YabaiBar")
    static let settings = dir.appendingPathComponent("settings.json")
    static let yabairc = dir.appendingPathComponent("yabairc")       // written by the app from settings.json, never by hand
    static let log = dir.appendingPathComponent("yabai.log")
    static let res = Bundle.main.resourceURL!
    static let yabai = res.appendingPathComponent("yabai")
    static let agent = home.appendingPathComponent("Library/LaunchAgents/com.hertn.yabaibar.plist")
}

/// yabai and shortcut commands find the bundled yabai first.
let shellEnv: [String: String] = {
    var e = ProcessInfo.processInfo.environment
    e["PATH"] = Paths.res.path + ":/usr/bin:/bin:/usr/sbin:/sbin"
    return e
}()

@discardableResult
func sh(_ command: String) -> (status: Int32, out: String) {
    let p = Process(), pipe = Pipe()
    p.executableURL = URL(fileURLWithPath: "/bin/sh")
    p.arguments = ["-c", command]
    p.environment = shellEnv
    p.standardOutput = pipe; p.standardError = pipe
    guard (try? p.run()) != nil else { return (-1, "") }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus, String(decoding: data, as: UTF8.self))
}

/// single-quote for the shell
func q(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

// MARK: settings

/// Every `yabai -m config` setting. Names follow yabai's, values are yabai's own words.
struct Config: Codable, Equatable {
    // windows
    var layout = "bsp", splitType = "auto", splitRatio = 0.5, autoBalance = "off"
    var windowPlacement = "second_child", insertionPoint = "focused", zoomPersist = true
    // spacing
    var gap = 0, top = 0, bottom = 0, left = 0, right = 0
    var externalBar = "off", barTop = 40, barBottom = 0
    var menubarOpacity = 1.0
    // mouse and focus
    var mouseModifier = "fn", mouseAction1 = "move", mouseAction2 = "resize", mouseDropAction = "swap"
    var focusFollowsMouse = "off", mouseFollowsFocus = false
    var insertFeedbackColor = "0xffd75f5f"
    var displayOrder = "default", originDisplay = "default", skipFocusAnimation = false
    // extras (need SIP partly off)
    var shadow = "on", opacity = false, activeOpacity = 1.0, normalOpacity = 0.9, opacityDuration = 0.0
    var animationDuration = 0.0, animationEasing = "ease_out_circ"

    var commands: [(String, String)] {
        func b(_ v: Bool) -> String { v ? "on" : "off" }
        func f(_ v: Double) -> String { String(format: "%.2f", v) }
        return [
            ("layout", layout), ("split_type", splitType), ("split_ratio", f(splitRatio)), ("auto_balance", autoBalance),
            ("window_placement", windowPlacement), ("window_insertion_point", insertionPoint), ("window_zoom_persist", b(zoomPersist)),
            ("window_gap", "\(gap)"), ("top_padding", "\(top)"), ("bottom_padding", "\(bottom)"),
            ("left_padding", "\(left)"), ("right_padding", "\(right)"),
            ("external_bar", "\(externalBar):\(barTop):\(barBottom)"), ("menubar_opacity", f(menubarOpacity)),
            ("mouse_modifier", mouseModifier), ("mouse_action1", mouseAction1), ("mouse_action2", mouseAction2),
            ("mouse_drop_action", mouseDropAction), ("focus_follows_mouse", focusFollowsMouse),
            ("mouse_follows_focus", b(mouseFollowsFocus)), ("insert_feedback_color", insertFeedbackColor),
            ("display_arrangement_order", displayOrder), ("window_origin_display", originDisplay),
            ("skip_window_focus_animation", b(skipFocusAnimation)),
            ("window_shadow", shadow), ("window_opacity", b(opacity)), ("active_window_opacity", f(activeOpacity)),
            ("normal_window_opacity", f(normalOpacity)), ("window_opacity_duration", f(opacityDuration)),
            ("window_animation_duration", f(animationDuration)), ("window_animation_easing", animationEasing),
        ]
    }
}

struct Rule: Codable, Equatable, Identifiable {
    var id = UUID()
    var app = "", title = ""
    var float = true
    var display = 0, space = 0        // 0 = leave it where it opens
    var grid = ""                     // where a floating window is put: rows:cols:x:y:w:h, "" = where it opens
    var sticky = false                // extras
    var opacity = 0.0                 // extras; 0 = normal
    var scratchpad = ""               // extras: a name a shortcut can show and hide the window by

    var label: String { "yb-" + id.uuidString.prefix(8) }
    var args: String? {
        guard !app.isEmpty || !title.isEmpty else { return nil }
        var a = ["label=\(label)"]
        if !app.isEmpty { a.append("app=" + q("^" + NSRegularExpression.escapedPattern(for: app) + "$")) }
        if !title.isEmpty { a.append("title=" + q(NSRegularExpression.escapedPattern(for: title))) }
        a.append("manage=" + (float ? "off" : "on"))
        if display > 0 { a.append("display=\(display)") }
        if space > 0 { a.append("space=\(space)") }
        if !grid.isEmpty { a.append("grid=\(grid)") }
        if sticky { a.append("sticky=on") }
        if !scratchpad.isEmpty { a.append("scratchpad=" + q(scratchpad)) }
        if opacity > 0 { a.append(String(format: "opacity=%.2f", opacity)) }
        return a.joined(separator: " ")
    }
}

struct Hotkey: Codable, Equatable, Identifiable {
    var id = UUID()
    var key = "", mods: [String] = []    // key: "h", "left"...; mods: alt shift cmd ctrl
    var command = ""

    /// same keys doing the same thing, whatever the id
    static func == (a: Hotkey, b: Hotkey) -> Bool { a.key == b.key && Set(a.mods) == Set(b.mods) && a.command == b.command }

    /// a command a shared profile may carry: one from the action list, or showing a scratchpad. Anything else
    /// would be a shell command from a stranger, run when a key is pressed.
    var isSafe: Bool {
        if command.isEmpty || action != nil { return true }
        guard let name = scratchpad else { return false }
        return command == Hotkey.scratchPrefix + q(name) && !name.contains("'")
    }

    var action: Action? { Action.all.first { $0.command == command } }
    static let scratchPrefix = "yabai -m window --toggle "
    var scratchpad: String? { action == nil && command.hasPrefix(Hotkey.scratchPrefix) ? String(command.dropFirst(Hotkey.scratchPrefix.count)).trimmingCharacters(in: CharacterSet(charactersIn: "'")) : nil }
    var title: String { action?.title ?? scratchpad.map { "Show or hide “\($0)”" } ?? (command.isEmpty ? "Choose an action" : command) }
    var group: String { action?.group ?? (scratchpad != nil ? "Window" : "") }
    var keyCode: Int? { Keys.codes[key] }
    /// a global shortcut needs ⌥, ⌘ or ⌃ (⇧ alone would steal capital letters), F-keys excepted
    var typingSafe: Bool { mods.contains { ["alt", "cmd", "ctrl"].contains($0) } || (key.hasPrefix("f") && key.count > 1) }
    var combo: String { mods.isEmpty && key.isEmpty ? "" : Keys.symbols(mods) + Keys.display(key) }
    var carbonMods: UInt32 {
        mods.reduce(0) { $0 | (["alt": UInt32(optionKey), "shift": UInt32(shiftKey), "cmd": UInt32(cmdKey), "ctrl": UInt32(controlKey)][$1] ?? 0) }
    }
}

/// yabai's own settings for one space (Mission Control desktop); "" or -1 = same as everywhere
struct SpaceSetting: Codable, Equatable {
    var index = 1
    var label = "", layout = ""
    var gap = -1
}

struct Settings: Codable, Equatable {
    var config = Config()
    var rules: [Rule] = []
    var hotkeys = Hotkey.standard
    var spaces: [SpaceSetting] = []
    var profiles: [Profile] = []     // the user's own; built-in ones live in code
    var profile = Profile.builtIn[0].id   // the profile last picked
    var restartAfterLogin = true
    var checkUpdates = true
    var extras = false               // load yabai's helper into the Dock (needs SIP partly off)
}

// MARK: profiles

/// A whole setup: window settings, shortcuts, app rules and per-space settings. Built-in ones come with the app;
/// people save their own and share them as .yabaibar files.
struct Profile: Codable, Equatable, Identifiable {
    var id = UUID()
    var name = "", note = ""
    var config = Config()
    var hotkeys = Hotkey.standard
    var rules: [Rule] = []
    var spaces: [SpaceSetting] = []

    var isBuiltIn: Bool { Profile.builtIn.contains { $0.id == id } }
    func matches(_ s: Settings) -> Bool { config == s.config && hotkeys == s.hotkeys && rules == s.rules && spaces == s.spaces }
    func apply(to s: inout Settings) { s.config = config; s.hotkeys = hotkeys; s.rules = rules; s.spaces = spaces; s.profile = id }
    init(id: UUID = UUID(), name: String, note: String = "", from s: Settings) {
        self.id = id; self.name = name; self.note = note; config = s.config; hotkeys = s.hotkeys; rules = s.rules; spaces = s.spaces
    }
    init(id: String, name: String, note: String, config c: Config) { self.id = UUID(uuidString: id)!; self.name = name; self.note = note; config = c }
    init() {}

    static let builtIn: [Profile] = [
        Profile(id: "8E0F64A3-0D1B-4C55-9A57-3C1E0B6D0001", name: "Default",
                note: "The maker's setup: tiled edge to edge, no gaps, hold fn and drag to move or resize.", config: Config()),
        Profile(id: "8E0F64A3-0D1B-4C55-9A57-3C1E0B6D0002", name: "Roomy", note: "Tiled with space around windows, kept even.", config: {
            var c = Config(); c.gap = 12; c.top = 12; c.bottom = 12; c.left = 12; c.right = 12; c.autoBalance = "on"; return c
        }()),
        Profile(id: "8E0F64A3-0D1B-4C55-9A57-3C1E0B6D0003", name: "Stacked", note: "Each window fills the screen; switch between them with shortcuts.", config: {
            var c = Config(); c.layout = "stack"; return c
        }()),
        Profile(id: "8E0F64A3-0D1B-4C55-9A57-3C1E0B6D0004", name: "Floating", note: "No tiling: windows stay where you put them. Shortcuts and fn-drag still work.", config: {
            var c = Config(); c.layout = "float"; return c
        }()),
    ]

    // MARK: sharing

    static let fileExtension = "yabaibar"

    func fileData() -> Data {
        var p = self; p.id = UUID()   // a copy, so importing never replaces someone's own profile
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        let body = try! JSONSerialization.jsonObject(with: e.encode(p))
        return try! JSONSerialization.data(withJSONObject: ["format": "YabaiBar profile", "version": 1, "profile": body], options: [.prettyPrinted, .sortedKeys])
    }

    /// Reads a shared profile. Values yabai wouldn't accept go back to defaults, shortcuts that aren't from the
    /// action list are dropped (their number is returned), so a file can never make YabaiBar run a stranger's command.
    static func read(_ data: Data) -> (Profile, dropped: Int)? {
        guard let d = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], d["format"] as? String == "YabaiBar profile",
              var body = d["profile"] as? [String: Any] else { return nil }
        body["rules"] = (body["rules"] as? [Any])?.map { merge($0, json(Rule())) }
        body["hotkeys"] = (body["hotkeys"] as? [Any])?.map { merge($0, json(Hotkey())) }
        body["spaces"] = (body["spaces"] as? [Any])?.map { merge($0, json(SpaceSetting())) }
        guard let merged = try? JSONSerialization.data(withJSONObject: merge(body, json(Profile()))),
              var p = try? JSONDecoder().decode(Profile.self, from: merged) else { return nil }
        let before = p.hotkeys.count
        p.hotkeys = p.hotkeys.filter(\.isSafe).map { var h = $0; h.id = UUID(); if !h.typingSafe { h.key = ""; h.mods = [] }; return h }
        p.rules = p.rules.map { var r = $0; r.id = UUID(); r.grid = r.grid.range(of: #"^\d+:\d+:\d+:\d+:\d+:\d+$"#, options: .regularExpression) != nil ? r.grid : ""; return r }
        p.spaces = p.spaces.map { var sp = $0; if !["", "bsp", "stack", "float"].contains(sp.layout) { sp.layout = "" }; return sp }
        p.config = p.config.sanitized()
        p.id = UUID()
        p.name = String(p.name.prefix(60)).trimmingCharacters(in: .whitespacesAndNewlines)
        if p.name.isEmpty { p.name = "Imported" }
        return (p, before - p.hotkeys.count)
    }
}

extension Config {
    /// every word-valued setting checked against what yabai accepts (they go into a shell script)
    func sanitized() -> Config {
        var c = self, d = Config()
        func pick(_ v: inout String, _ ok: [String], _ def: String) { if !ok.contains(v) { v = def } }
        pick(&c.layout, ["bsp", "stack", "float"], d.layout)
        pick(&c.splitType, ["auto", "vertical", "horizontal"], d.splitType)
        pick(&c.autoBalance, ["off", "on", "x-axis", "y-axis"], d.autoBalance)
        pick(&c.windowPlacement, ["first_child", "second_child"], d.windowPlacement)
        pick(&c.insertionPoint, ["focused", "first", "last"], d.insertionPoint)
        pick(&c.externalBar, ["off", "main", "all"], d.externalBar)
        pick(&c.mouseModifier, ["fn", "alt", "cmd", "ctrl", "shift"], d.mouseModifier)
        pick(&c.mouseAction1, ["move", "resize"], d.mouseAction1)
        pick(&c.mouseAction2, ["move", "resize"], d.mouseAction2)
        pick(&c.mouseDropAction, ["swap", "stack"], d.mouseDropAction)
        pick(&c.focusFollowsMouse, ["off", "autofocus", "autoraise"], d.focusFollowsMouse)
        pick(&c.displayOrder, ["default", "vertical", "horizontal"], d.displayOrder)
        pick(&c.originDisplay, ["default", "focused", "cursor"], d.originDisplay)
        pick(&c.shadow, ["on", "off", "float"], d.shadow)
        pick(&c.animationEasing, ["sine", "quad", "cubic", "quart", "quint", "expo", "circ"].flatMap { n in ["in", "out", "in_out"].map { "ease_\($0)_\(n)" } }, d.animationEasing)
        if c.insertFeedbackColor.range(of: "^0x[0-9a-fA-F]{8}$", options: .regularExpression) == nil { c.insertFeedbackColor = d.insertFeedbackColor }
        func clamp(_ v: inout Int, _ hi: Int) { v = min(max(v, 0), hi) }
        func clampD(_ v: inout Double, _ lo: Double, _ hi: Double) { v = v.isFinite ? min(max(v, lo), hi) : lo }
        for kp in [\Config.gap, \.top, \.bottom, \.left, \.right, \.barTop, \.barBottom] { clamp(&c[keyPath: kp], 200) }
        clampD(&c.splitRatio, 0.1, 0.9); clampD(&c.menubarOpacity, 0, 1); clampD(&c.activeOpacity, 0.1, 1); clampD(&c.normalOpacity, 0.1, 1)
        clampD(&c.opacityDuration, 0, 2); clampD(&c.animationDuration, 0, 2)
        return c
    }
}

extension Hotkey {
    static func k(_ mods: [String], _ key: String, _ cmd: String) -> Hotkey { Hotkey(key: key, mods: mods, command: cmd) }
    static var standard: [Hotkey] {
        let dirs = [("h", "west"), ("j", "south"), ("k", "north"), ("l", "east")]
        return dirs.map { k(["alt"], $0.0, "yabai -m window --focus \($0.1)") }
            + dirs.map { k(["shift", "alt"], $0.0, "yabai -m window --swap \($0.1)") }
            + dirs.map { k(["shift", "cmd"], $0.0, "yabai -m window --warp \($0.1)") }
            + [k(["ctrl", "alt"], "h", Action.grow["left"]!), k(["ctrl", "alt"], "j", Action.grow["down"]!),
               k(["ctrl", "alt"], "k", Action.grow["up"]!), k(["ctrl", "alt"], "l", Action.grow["right"]!),
               k(["alt"], "r", "yabai -m space --rotate 90"), k(["alt"], "e", "yabai -m space --balance"),
               k(["alt"], "t", "yabai -m window --toggle float --grid 4:4:1:1:2:2"),
               k(["alt"], "f", "yabai -m window --toggle zoom-fullscreen"),
               k(["ctrl", "shift"], "l", "yabai -m window --space next || yabai -m window --space first"),
               k(["ctrl", "shift"], "h", "yabai -m window --space prev || yabai -m window --space last"),
               k(["ctrl", "cmd"], "l", "yabaibar:space next"), k(["ctrl", "cmd"], "h", "yabaibar:space prev")]
    }
}

// MARK: actions a shortcut can do

struct Action: Identifiable {
    let group: String, title: String, command: String
    var extras = false
    var sub: String? = nil      // shown in a submenu of its group
    var id: String { command }

    // the default resize keys: make the window bigger on that side, or the neighbour smaller when it's at the edge
    static let grow: [String: String] = [
        "left": "yabai -m window --resize left:-50:0 || yabai -m window --resize right:-50:0",
        "right": "yabai -m window --resize right:50:0 || yabai -m window --resize left:50:0",
        "down": "yabai -m window --resize bottom:0:50 || yabai -m window --resize top:0:50",
        "up": "yabai -m window --resize top:0:-50 || yabai -m window --resize bottom:0:-50",
    ]

    static let all: [Action] = {
        let dirs = [("left", "west"), ("right", "east"), ("up", "north"), ("down", "south")]
        func A(_ g: String, _ t: String, _ c: String, extras: Bool = false, sub: String? = nil) -> Action {
            Action(group: g, title: t, command: c, extras: extras, sub: sub)
        }
        var a: [Action] = []
        for (d, y) in dirs { a.append(A("Focus", "Focus window \(d)", "yabai -m window --focus \(y)")) }
        a += [A("Focus", "Focus last window", "yabai -m window --focus recent"),
              A("Focus", "Focus window under the mouse", "yabai -m window --focus mouse"),
              A("Focus", "Focus next in stack", "yabai -m window --focus stack.next || yabai -m window --focus stack.first"),
              A("Focus", "Focus previous in stack", "yabai -m window --focus stack.prev || yabai -m window --focus stack.last")]
        for (d, y) in dirs { a.append(A("Move", "Swap with window \(d)", "yabai -m window --swap \(y)")) }
        for (d, y) in dirs { a.append(A("Move", "Move into split \(d)", "yabai -m window --warp \(y)")) }
        for (d, y) in dirs { a.append(A("Move", "Stack onto window \(d)", "yabai -m window --stack \(y)")) }
        for (d, y) in dirs { a.append(A("Move", "Next window opens \(d)", "yabai -m window --insert \(y)", sub: "Choose where the next window opens")) }
        a.append(A("Move", "Next window opens stacked", "yabai -m window --insert stack", sub: "Choose where the next window opens"))
        for d in ["left", "right", "up", "down"] { a.append(A("Size", "Grow \(d)", grow[d]!)) }
        a += [A("Size", "Make split bigger", "yabai -m window --ratio rel:0.05"),
              A("Size", "Make split smaller", "yabai -m window --ratio rel:-0.05"),
              A("Size", "Even out all windows", "yabai -m space --balance"),
              A("Size", "Reset split sizes", "yabai -m space --equalize"),
              A("Window", "Float or tile window", "yabai -m window --toggle float --grid 4:4:1:1:2:2"),
              A("Window", "Zoom to full screen", "yabai -m window --toggle zoom-fullscreen"),
              A("Window", "Zoom to fill its split", "yabai -m window --toggle zoom-parent"),
              A("Window", "Fill screen, keep menu bar", "yabai -m window --toggle windowed-fullscreen"),
              A("Window", "macOS full screen", "yabai -m window --toggle native-fullscreen"),
              A("Window", "Flip split direction", "yabai -m window --toggle split"),
              A("Window", "Show all its app's windows", "yabai -m window --toggle expose"),
              A("Window", "Minimise window", "yabai -m window --minimize"),
              A("Window", "Close window", "yabai -m window --close"),
              A("Window", "Show on all spaces", "yabai -m window --toggle sticky", extras: true),
              A("Window", "Picture in picture", "yabai -m window --toggle pip", extras: true),
              A("Window", "Shadow on or off", "yabai -m window --toggle shadow", extras: true)]
        for (t, g) in [("Left half", "1:2:0:0:1:1"), ("Right half", "1:2:1:0:1:1"), ("Top half", "2:1:0:0:1:1"),
                       ("Bottom half", "2:1:0:1:1:1"), ("Centre", "4:4:1:1:2:2"), ("Whole screen", "1:1:0:0:1:1")] {
            a.append(A("Window", "Float in \(t.lowercased())", "yabai -m window --grid \(g)", sub: "Place a floating window"))
        }
        a += [A("Layout", "Rotate layout", "yabai -m space --rotate 90"),
              A("Layout", "Mirror left and right", "yabai -m space --mirror y-axis"),
              A("Layout", "Mirror top and bottom", "yabai -m space --mirror x-axis"),
              A("Layout", "Tile windows", "yabai -m space --layout bsp"),
              A("Layout", "Stack windows", "yabai -m space --layout stack"),
              A("Layout", "Float windows", "yabai -m space --layout float"),
              A("Layout", "Gaps on or off", "yabai -m space --toggle gap; yabai -m space --toggle padding"),
              A("Layout", "Show desktop", "yabai -m space --toggle show-desktop"),
              A("Layout", "Mission Control", "yabai -m space --toggle mission-control")]
        // without extras YabaiBar presses macOS's own ⌃→ / ⌃← (Mission Control's "Move left/right a space")
        a += [A("Spaces", "Next space", "yabaibar:space next"),
              A("Spaces", "Previous space", "yabaibar:space prev"),
              A("Spaces", "Last used space", "yabai -m space --focus recent", extras: true),
              A("Spaces", "Send window to next space", "yabai -m window --space next || yabai -m window --space first"),
              A("Spaces", "Send window to previous space", "yabai -m window --space prev || yabai -m window --space last"),
              A("Spaces", "New space", "yabai -m space --create", extras: true),
              A("Spaces", "Remove this space", "yabai -m space --destroy", extras: true),
              A("Spaces", "Move space left", "yabai -m space --move prev", extras: true),
              A("Spaces", "Move space right", "yabai -m space --move next", extras: true),
              A("Spaces", "Send space to next display", "yabai -m space --display next || yabai -m space --display first", extras: true)]
        for n in 1...9 { a.append(A("Spaces", "Space \(n)", "yabai -m space --focus \(n)", extras: true, sub: "Go to space")) }
        for n in 1...9 { a.append(A("Spaces", "Space \(n) ", "yabai -m window --space \(n)", sub: "Send window to space")) }
        a += [A("Displays", "Focus next display", "yabai -m display --focus next || yabai -m display --focus first"),
              A("Displays", "Focus previous display", "yabai -m display --focus prev || yabai -m display --focus last"),
              A("Displays", "Send window to next display", "yabai -m window --display next --focus || yabai -m window --display first --focus"),
              A("Displays", "Send window to previous display", "yabai -m window --display prev --focus || yabai -m window --display last --focus")]
        for n in 1...4 { a.append(A("Displays", "Display \(n)", "yabai -m display --focus \(n)", sub: "Focus display")) }
        for n in 1...4 { a.append(A("Displays", "Display \(n) ", "yabai -m window --display \(n) --focus", sub: "Send window to display")) }
        a.append(A("YabaiBar", "Turn yabai off", "yabaibar:off"))
        return a
    }()
    static let groups = ["Focus", "Move", "Size", "Window", "Layout", "Spaces", "Displays", "YabaiBar"]

    /// title with its submenu, for places that show it alone ("Go to space: Space 3")
    var fullTitle: String { sub.map { "\($0): \(title.trimmingCharacters(in: .whitespaces))" } ?? title }
}

// MARK: keys

enum Keys {
    static let codes: [String: Int] = {
        let chars: [String: Int] = [   // US key positions (kVK_ANSI_*)
            "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12,
            "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23,
            "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34,
            "p": 35, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46,
            ".": 47, "`": 50,
            "return": 36, "tab": 48, "space": 49, "delete": 51, "escape": 53,
            "left": 123, "right": 124, "down": 125, "up": 126,
            "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100, "f9": 101, "f10": 109,
            "f11": 103, "f12": 111,
        ]
        return chars
    }()
    static let names: [Int: String] = Dictionary(codes.map { ($0.value, $0.key) }, uniquingKeysWith: { a, _ in a })
    static let order = ["ctrl", "alt", "shift", "cmd"]

    static func symbols(_ mods: [String]) -> String {
        order.filter(mods.contains).map { ["ctrl": "⌃", "alt": "⌥", "shift": "⇧", "cmd": "⌘"][$0]! }.joined()
    }
    static func display(_ key: String) -> String {
        ["left": "←", "right": "→", "up": "↑", "down": "↓", "return": "↩", "tab": "⇥", "space": "Space",
         "delete": "⌫", "escape": "⎋"][key] ?? key.uppercased()
    }
    /// the key as NSMenuItem wants it, so menus draw it the native way
    static func menuKey(_ key: String) -> String {
        let f: [String: Int] = ["left": NSLeftArrowFunctionKey, "right": NSRightArrowFunctionKey, "up": NSUpArrowFunctionKey,
                                "down": NSDownArrowFunctionKey, "f1": NSF1FunctionKey, "f2": NSF2FunctionKey, "f3": NSF3FunctionKey,
                                "f4": NSF4FunctionKey, "f5": NSF5FunctionKey, "f6": NSF6FunctionKey, "f7": NSF7FunctionKey,
                                "f8": NSF8FunctionKey, "f9": NSF9FunctionKey, "f10": NSF10FunctionKey, "f11": NSF11FunctionKey,
                                "f12": NSF12FunctionKey]
        if let c = f[key] { return String(UnicodeScalar(UInt16(c)).map(Character.init)!) }
        return ["return": "\r", "tab": "\t", "space": " ", "escape": "\u{1b}", "delete": "\u{8}"][key] ?? key
    }
    static func menuMods(_ mods: [String]) -> NSEvent.ModifierFlags {
        mods.reduce([]) { $0.union(["alt": .option, "shift": .shift, "cmd": .command, "ctrl": .control][$1] ?? []) }
    }
    static func mods(_ f: NSEvent.ModifierFlags) -> [String] {
        order.filter { ["ctrl": f.contains(.control), "alt": f.contains(.option), "shift": f.contains(.shift), "cmd": f.contains(.command)][$0]! }
    }
}

// MARK: the yabairc YabaiBar writes

func yabairc(_ s: Settings) -> String {
    var lines = ["#!/bin/sh", "# Written by YabaiBar from its settings. Changes here are overwritten.", ""]
    if s.extras { lines.append(saSignal) }
    lines += s.config.commands.map { "yabai -m config \($0.0) \($0.1)" }
    lines.append("yabai -m rule --add label=yabaibar app='^YabaiBar$' manage=off")   // YabaiBar's own windows always float
    lines.append("yabai -m rule --apply yabaibar")
    lines += spaceCommands(s)
    lines += s.rules.compactMap { $0.args.map { "yabai -m rule --add " + $0 } }
    if !s.rules.isEmpty { lines.append("yabai -m rule --apply") }
    return lines.joined(separator: "\n") + "\n"
}

/// reloads yabai's helper when the Dock restarts (extras); labelled so turning extras off can remove it
let saSignal = "yabai -m signal --add label=yabaibar-sa event=dock_did_restart action=\(q("sudo -n \(q(Paths.yabai.path)) --load-sa"))"

/// per-space settings; spaces set back to "like everywhere" get the global value again
func spaceCommands(_ s: Settings) -> [String] {
    s.spaces.flatMap { sp -> [String] in
        ["yabai -m space \(sp.index) --label" + (sp.label.isEmpty ? "" : " " + q(sp.label)),
         "yabai -m config --space \(sp.index) layout \(sp.layout.isEmpty ? s.config.layout : sp.layout)",
         "yabai -m config --space \(sp.index) window_gap \(sp.gap < 0 ? s.config.gap : sp.gap)"]
    }
}

func json<T: Encodable>(_ v: T) -> Any { try! JSONSerialization.jsonObject(with: JSONEncoder().encode(v)) }
/// stored values over defaults, so files from older versions (or other people) still read
func merge(_ stored: Any?, _ base: Any) -> Any {
    guard var b = base as? [String: Any], let st = stored as? [String: Any] else { return stored ?? base }
    for (k, v) in st where b[k] != nil { b[k] = b[k] is [String: Any] ? merge(v, b[k]!) : v }
    return b
}

/// Reads settings.json written by any version: keys it doesn't have yet get their defaults.
func loadSettings(_ data: Data) -> Settings? {
    guard var d = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
    d["rules"] = (d["rules"] as? [Any])?.map { merge($0, json(Rule())) }
    d["hotkeys"] = (d["hotkeys"] as? [Any])?.map { merge($0, json(Hotkey())) }
    d["spaces"] = (d["spaces"] as? [Any])?.map { merge($0, json(SpaceSetting())) }
    d["profiles"] = (d["profiles"] as? [Any])?.map { p -> Any in
        guard var p = p as? [String: Any] else { return p }
        p["rules"] = (p["rules"] as? [Any])?.map { merge($0, json(Rule())) }
        p["hotkeys"] = (p["hotkeys"] as? [Any])?.map { merge($0, json(Hotkey())) }
        p["spaces"] = (p["spaces"] as? [Any])?.map { merge($0, json(SpaceSetting())) }
        return merge(p, json(Profile()))
    }
    let merged = merge(d.compactMapValues { $0 }, json(Settings()))
    return (try? JSONSerialization.data(withJSONObject: merged)).flatMap { try? JSONDecoder().decode(Settings.self, from: $0) }
}

// MARK: SIP and the extras helper

struct ExtrasStatus: Equatable {
    enum SIP { case on, partlyOffEnough, partlyOffNotEnough, off, unknown }
    var sip = SIP.unknown
    var appleSilicon = false
    var bootArg = false            // Apple Silicon: nvram boot-args contains -arm64e_preview_abi
    var helperAllowed = false      // sudoers lets YabaiBar load the helper without a password
    var loaded = false
    var oclp = false               // OpenCore Legacy Patcher sets SIP itself

    var possible: Bool { (sip == .off || sip == .partlyOffEnough) && (!appleSilicon || bootArg) }

    static func check() -> ExtrasStatus {
        var e = ExtrasStatus()
        var sys = utsname(); uname(&sys)
        e.appleSilicon = withUnsafeBytes(of: &sys.machine) { String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self) }.hasPrefix("arm64")
            || sh("sysctl -n sysctl.proc_translated").out.hasPrefix("1")
        let out = sh("csrutil status").out
        if out.contains("status: enabled") { e.sip = .on }
        else if out.contains("status: disabled") { e.sip = .off }
        else if out.contains("Custom Configuration") {
            // yabai's helper needs filesystem protections and debugging restrictions off
            let fs = out.contains("Filesystem Protections: disabled"), dbg = out.contains("Debugging Restrictions: disabled")
            e.sip = fs && dbg ? .partlyOffEnough : .partlyOffNotEnough
        }
        if e.appleSilicon { e.bootArg = sh("nvram boot-args").out.contains("-arm64e_preview_abi") }
        e.oclp = sh("nvram 4D1FDA02-38C7-4A6A-9CC6-4BCCA8B30102:OCLP-Version").status == 0
        e.helperAllowed = sh("sudo -n -l \(q(Paths.yabai.path)) --load-sa").status == 0
        return e
    }
}
