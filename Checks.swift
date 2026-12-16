// ./YabaiBar --selftest      checks the Default profile, keys, rules and shared profile files
// ./YabaiBar --shots <dir>   draws every Settings pane, light and dark, to PNGs (for checking layouts)
import AppKit
import SwiftUI

func selftest() {
    // Default = the maker's yabairc and skhdrc this app replaced
    let hert: [String: String] = [
        "external_bar": "off:40:0", "mouse_follows_focus": "off", "focus_follows_mouse": "off", "window_placement": "second_child",
        "window_insertion_point": "focused", "window_zoom_persist": "on", "window_shadow": "on", "window_opacity": "off",
        "normal_window_opacity": "0.90", "split_ratio": "0.50", "split_type": "auto", "auto_balance": "off", "window_gap": "0",
        "layout": "bsp", "mouse_modifier": "fn", "mouse_action1": "move", "mouse_action2": "resize", "mouse_drop_action": "swap",
        "insert_feedback_color": "0xffd75f5f", "window_animation_duration": "0.00",
    ]
    let cmds = Dictionary(Config().commands, uniquingKeysWith: { a, _ in a })
    for (k, v) in hert { precondition(cmds[k] == v, "\(k): \(cmds[k] ?? "nil") != \(v)") }
    precondition(Set(Config().commands.map(\.0)).count == Config().commands.count, "duplicate config key")

    let keys = Hotkey.standard
    precondition(keys.count == 24)
    precondition(keys.allSatisfy { $0.keyCode != nil && $0.action != nil }, "a default shortcut has no key code or action")
    precondition(Set(keys.map { $0.combo }).count == 24, "Default shortcuts clash")
    precondition(keys[0].combo == "⌥H" && keys[0].title == "Focus window left" && keys[0].group == "Focus")
    precondition(keys[4].combo == "⌥⇧H" && keys[12].title == "Grow left")
    precondition(keys.first { $0.key == "t" }?.title == "Float or tile window")
    precondition(Set(Action.all.map(\.command)).count == Action.all.count, "duplicate action")
    precondition(Action.all.allSatisfy { Action.groups.contains($0.group) })
    for (name, code) in Keys.codes { precondition(Keys.names[code] == name, "key \(name)") }
    precondition(Keys.mods([.command, .option, .shift]) == ["alt", "shift", "cmd"])

    var r = Rule(app: "System Settings"); r.title = "Wi-Fi (beta)"
    precondition(r.args!.contains("app='^System Settings$'") && r.args!.contains("title='Wi-Fi \\(beta\\)'") && r.args!.contains("manage=off"), r.args!)
    precondition(Rule().args == nil)
    precondition(q("it's") == "'it'\\''s'")

    let rc = yabairc(Settings())
    precondition(rc.contains("yabai -m config layout bsp") && !rc.contains("load-sa") && !rc.contains("rule --add label=yb-") && rc.contains("label=yabaibar app='^YabaiBar$' manage=off"))
    var s = Settings(); s.extras = true; s.rules = [r]
    let rc2 = yabairc(s)
    precondition(rc2.contains("dock_did_restart") && rc2.contains("rule --add label=yb-") && rc2.contains("rule --apply"))
    precondition(sh("sh -n -c \(q(rc2))").status == 0, "yabairc isn't valid sh")
    // settings from an older version: missing keys get defaults, nothing is lost
    let old = #"{"config":{"window_gap_typo":1,"gap":7},"rules":[{"id":"\#(UUID().uuidString)","app":"Calculator","title":"","float":true,"display":0,"space":0,"sticky":false,"opacity":0}],"hotkeys":[],"preset":"Old","restartAfterLogin":false,"extras":false}"#
    let loaded = loadSettings(Data(old.utf8))
    precondition(loaded?.config.gap == 7 && loaded?.config.layout == "bsp" && loaded?.rules.first?.app == "Calculator"
                 && loaded?.rules.first?.grid == "" && loaded?.spaces == [] && loaded?.restartAfterLogin == false, "old settings")
    var sp = Settings(); sp.spaces = [SpaceSetting(index: 2, label: "Mail", layout: "float", gap: -1)]
    precondition(spaceCommands(sp) == ["yabai -m space 2 --label 'Mail'", "yabai -m config --space 2 layout float", "yabai -m config --space 2 window_gap 0"])
    // profiles: built-ins, sharing, and files from strangers
    precondition(Profile.builtIn[0].matches(Settings()), "Default profile != fresh settings")
    precondition(Set(Profile.builtIn.map(\.id)).count == Profile.builtIn.count && Profile.builtIn.allSatisfy(\.isBuiltIn))
    var mine = Profile(name: "Mine", from: s); mine.config.gap = 9; mine.hotkeys.append(Hotkey(key: "x", mods: ["alt"], command: "yabai -m window --toggle 'notes'"))
    let (back, dropped0) = Profile.read(mine.fileData())!
    precondition(dropped0 == 0 && back.name == "Mine" && back.config == mine.config && back.hotkeys == mine.hotkeys
                 && back.rules.map(\.app) == mine.rules.map(\.app) && back.id != mine.id && back.rules.first?.id != mine.rules.first?.id, "round trip")
    let evil = #"{"format":"YabaiBar profile","version":1,"profile":{"name":"Evil","config":{"layout":"bsp; rm -rf ~","insertFeedbackColor":"x","gap":-5},"hotkeys":[{"key":"h","mods":["alt"],"command":"rm -rf ~"},{"key":"j","mods":["alt"],"command":"yabai -m window --focus south"},{"key":"k","mods":["alt"],"command":"yabai -m window --toggle 'a'; rm -rf ~'"}],"spaces":[{"index":1,"layout":"x; reboot"}]}}"#
    let (bad, dropped) = Profile.read(Data(evil.utf8))!
    precondition(dropped == 2 && bad.hotkeys.count == 1 && bad.config.layout == "bsp" && bad.config.insertFeedbackColor == Config().insertFeedbackColor
                 && bad.config.gap == 0 && bad.spaces.first?.layout == "", "sanitize")
    var bs = Settings(); bs.config = bad.config; bs.spaces = bad.spaces
    precondition(sh("sh -n -c \(q(yabairc(bs)))").status == 0)
    let bare = #"{"format":"YabaiBar profile","version":1,"profile":{"hotkeys":[{"key":"return","mods":["shift"],"command":"yabai -m window --focus south"}]}}"#
    precondition(Profile.read(Data(bare.utf8))!.0.hotkeys.first?.key == "", "no-modifier keys from a file come in unbound")
    precondition(rc2.contains("label=yabaibar-sa"), "extras signal has a label to remove it by")
    precondition(SettingHit.all.allSatisfy { SettingsWindow.panes.contains($0.pane) }, "search hits point at real tabs")
    precondition(SettingHit.find("gap").contains { $0.title == "Between windows" } && SettingHit.find("zzz").isEmpty, "settings search")
    precondition(Profile.read(Data(#"{"config":{}}"#.utf8)) == nil && Profile.read(Data("nope".utf8)) == nil, "not a profile")
    print("selftest ok: \(cmds.count) settings, \(keys.count) shortcuts, \(Action.all.count) actions")
}

enum Shots {
    static func run(_ dir: String) {
        _ = NSApplication.shared
        let m = Store()
        m.persist = false
        m.s.rules = [Rule(app: "Calculator"), Rule(app: "System Preferences")]
        m.s.profiles = [Profile(name: "Work", note: "Gaps for the big screen.", from: m.s), Profile(name: "Laptop", from: m.s)]
        m.s.profile = m.s.profiles[0].id
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for dark in [false, true] {
            for (i, name) in SettingsWindow.panes.enumerated() {
                let v = NSHostingView(rootView: SettingsWindow.root(m, selected: i).frame(width: windowSize.width, height: windowSize.height))
                v.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                v.frame = CGRect(origin: .zero, size: windowSize)
                let w = NSWindow(contentRect: v.frame, styleMask: [.titled], backing: .buffered, defer: false)
                w.contentView = v; w.appearance = v.appearance
                v.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.3))
                let rep = retina(v)
                v.cacheDisplay(in: v.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(i)-\(name)\(dark ? "-dark" : "").png"))
            }
        }
        // the update windows
        let u = Updater()
        u.state.update = Update(version: "1.1", dmg: URL(string: "https://github.com/hertn/yabaibar/x.dmg")!,
                                notes: "**New:** Profiles you can share.\n- Settings is higher up in the menu\n- Updates install themselves")
        for (name, phase, done) in [("offer", UpdateState.Phase.offer, Int64(0)), ("downloading", .downloading, Int64(1_300_000)), ("ready", .ready, Int64(0))] {
            u.state.phase = phase; u.state.done = done; u.state.total = 3_400_000
            let v = NSHostingView(rootView: UpdateView(state: u.state, updater: u))
            v.appearance = NSAppearance(named: .aqua)
            v.frame = CGRect(origin: .zero, size: v.fittingSize)
            let w = NSWindow(contentRect: v.frame, styleMask: [.titled], backing: .buffered, defer: false)
            w.contentView = v; w.appearance = v.appearance
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            let rep = retina(v)
            v.cacheDisplay(in: v.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/update-\(name).png"))
        }
        print("shots in \(dir)")
    }
}

/// a 2x bitmap of a view, so screenshots stay sharp on Retina screens and in the README
func retina(_ v: NSView) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(v.bounds.width * 2), pixelsHigh: Int(v.bounds.height * 2),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = v.bounds.size
    return rep
}
