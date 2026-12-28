// YabaiBar: menu bar app that runs the bundled yabai and does its keyboard shortcuts itself, so a new Mac needs
// only this app. Every setting is in its Settings window and is applied to the running yabai straight away.
import AppKit
import Carbon.HIToolbox
import SwiftUI

// MARK: global hotkeys (Carbon: no extra permission, released while yabai is off)

final class Hotkeys {
    private var refs: [EventHotKeyRef] = []
    private static var actions: [() -> Void] = []

    init() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            if Int(id.id) < Hotkeys.actions.count { Hotkeys.actions[Int(id.id)]() }
            return noErr
        }, 1, &type, nil, nil)
    }

    /// Registers the shortcuts; returns the ids of the ones another app already owns.
    func register(_ list: [Hotkey], run: @escaping (Hotkey) -> Void) -> Set<UUID> {
        unregister()
        var taken = Set<UUID>()
        for h in list {
            guard let code = h.keyCode, !h.command.isEmpty else { continue }
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x5942_4152), id: UInt32(Hotkeys.actions.count)) // 'YBAR'
            if RegisterEventHotKey(UInt32(code), h.carbonMods, id, GetApplicationEventTarget(), 0, &ref) == noErr, let ref = ref {
                refs.append(ref); Hotkeys.actions.append { run(h) }
            } else { taken.insert(h.id) }
        }
        return taken
    }

    func unregister() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []; Hotkeys.actions = []
    }
}

// MARK: the yabai process

final class Yabai {
    private var proc: Process?
    private var startedAt = Date()
    private var expectingExit = false
    private(set) var wanted = false
    private(set) var error: String?
    var onChange: () -> Void = {}
    var running: Bool { proc != nil && wanted }

    func start() {
        wanted = true; error = nil
        if proc == nil { launch() } // still quitting: ended() starts it again
    }
    func stop() {
        wanted = false; expectingExit = proc != nil
        proc?.terminate()
    }
    func restart() {
        if proc == nil { start(); return }
        wanted = true; error = nil; expectingExit = true
        proc?.terminate()
    }
    func stopAndWait() {
        guard let p = proc else { return }
        stop(); p.waitUntilExit()
    }

    private func launch() {
        let p = Process()
        p.executableURL = Paths.yabai
        p.arguments = ["-c", Paths.yabairc.path]
        p.environment = shellEnv
        if !FileManager.default.fileExists(atPath: Paths.log.path) { FileManager.default.createFile(atPath: Paths.log.path, contents: nil) }
        if let h = try? FileHandle(forWritingTo: Paths.log) {
            if h.seekToEndOfFile() > 2_000_000 { h.truncateFile(atOffset: 0) }
            p.standardOutput = h; p.standardError = h
        }
        p.terminationHandler = { p in DispatchQueue.main.async { self.ended(p) } }
        do { try p.run(); proc = p; startedAt = Date() } catch { wanted = false; self.error = "Could not start yabai: \(error.localizedDescription)" }
        onChange()
    }

    private func ended(_ p: Process) {
        guard p === proc else { return }
        proc = nil
        let quick = Date().timeIntervalSince(startedAt) < 5 && !expectingExit
        expectingExit = false
        if wanted && !quick { launch(); return } // restart, or crashed after running a while
        if wanted { wanted = false; error = lastLogLine() ?? "yabai stopped right after starting." }
        onChange()
    }

    private func lastLogLine() -> String? {
        let text = (try? String(contentsOf: Paths.log)) ?? ""
        return text.split(separator: "\n").last(where: { $0.hasPrefix("yabai:") }).map { String($0.dropFirst(7)) }
    }
}

// MARK: state shared with the Settings window

final class Store: ObservableObject {
    @Published var s: Settings { didSet { if s != oldValue { save(); onSettings(oldValue, s) } } }
    @Published var running = false
    @Published var pausedUntil: Date?
    @Published var error: String?
    @Published var taken = Set<UUID>()
    @Published var extras = ExtrasStatus()
    @Published var openAtLogin = FileManager.default.fileExists(atPath: Paths.agent.path)
    @Published var spaces: [[String: Any]] = []   // yabai's own list: index, label, display, is-visible
    @Published var focusSearch = false   // Settings opens on Shortcuts with the search box ready
    @Published var recording = false { didSet { onRecording(recording) } }
    var persist = true   // off for --shots
    var onSettings: (Settings, Settings) -> Void = { _, _ in }
    var onRecording: (Bool) -> Void = { _ in }
    var turn: (Bool) -> Void = { _ in }
    var pauseFor: (Int) -> Void = { _ in }   // minutes
    var restart: () -> Void = {}
    var checkForUpdates: () -> Void = {}
    var setupExtras: () -> Void = {}

    init() {
        let data = try? Data(contentsOf: Paths.settings)
        s = data.flatMap(loadSettings) ?? Settings()
        // unreadable file: keep a copy before the next save overwrites it with defaults
        if let d = data, loadSettings(d) == nil { try? d.write(to: Paths.dir.appendingPathComponent("settings-unreadable-\(Int(Date().timeIntervalSince1970)).json")) }
    }
    func save() {
        guard persist else { return }
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? e.encode(s).write(to: Paths.settings, options: .atomic)
    }
    func setOpenAtLogin(_ on: Bool) {
        if on {
            let plist: [String: Any] = ["Label": "com.hertn.yabaibar", "RunAtLoad": true,
                                        "ProgramArguments": ["/usr/bin/open", "-b", "com.hertn.yabaibar"]]
            try? FileManager.default.createDirectory(at: Paths.agent.deletingLastPathComponent(), withIntermediateDirectories: true)
            (plist as NSDictionary).write(to: Paths.agent, atomically: true)
        } else { try? FileManager.default.removeItem(at: Paths.agent) }
        openAtLogin = on
    }
    /// adds a shared .yabaibar profile to the user's list (not applied); returns what to tell them
    func importProfile(_ url: URL) -> String {
        guard let data = try? Data(contentsOf: url), var (p, dropped) = Profile.read(data) else {
            return "“\(url.lastPathComponent)” isn't a YabaiBar profile."
        }
        let taken = Set((Profile.builtIn + s.profiles).map(\.name))
        let base = p.name
        var n = 2
        while taken.contains(p.name) { p.name = "\(base) \(n)"; n += 1 }
        s.profiles.append(p)
        var msg = "Added “\(p.name)” to your profiles."
        if dropped > 0 { msg += " \(dropped) shortcut\(dropped == 1 ? " was" : "s were") left out because \(dropped == 1 ? "it ran a command" : "they ran commands") YabaiBar doesn't know." }
        return msg
    }

    func refreshSpaces() {
        DispatchQueue.global().async {
            let out = sh("yabai -m query --spaces").out
            let list = (try? JSONSerialization.jsonObject(with: Data(out.utf8))) as? [[String: Any]] ?? []
            DispatchQueue.main.async { self.spaces = list }
        }
    }
    func refreshExtras() {
        DispatchQueue.global().async {
            let e = ExtrasStatus.check()
            DispatchQueue.main.async { let loaded = self.extras.loaded; self.extras = e; self.extras.loaded = loaded }
        }
    }
}

// MARK: app

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    lazy var item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)   // lazy: --shots never shows one
    let yabai = Yabai()
    let hotkeys = Hotkeys()
    let store: Store
    var pauseTimer: Timer?
    let work = DispatchQueue(label: "yabai commands") // keeps live changes in order
    let updater = Updater()

    override init() {
        try? FileManager.default.createDirectory(at: Paths.dir, withIntermediateDirectories: true)
        store = Store()
        super.init()
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        if !FileManager.default.fileExists(atPath: Paths.settings.path) { store.save(); store.setOpenAtLogin(true) } // first run
        let menu = NSMenu(); menu.delegate = self; item.menu = menu
        yabai.onChange = { [weak self] in self?.registerHotkeys(); self?.update() }   // yabai can stop by itself: free the keys
        store.onSettings = { [weak self] in self?.changed($0, $1) }
        store.onRecording = { [weak self] rec in rec ? self?.hotkeys.unregister() : self?.registerHotkeys() }
        store.turn = { [weak self] on in on ? self?.turnOn() : self?.turnOff() }
        store.pauseFor = { [weak self] in self?.pause(minutes: $0) }
        store.restart = { [weak self] in self?.yabai.restart() }
        store.checkForUpdates = { [weak self] in self?.updater.run(quiet: false) }
        updater.allowed = { [weak self] in self?.store.s.checkUpdates ?? false }
        updater.start()
        store.setupExtras = { [weak self] in self?.setupExtras() }
        store.refreshExtras()
        // yabai runs as part of this app, so the Accessibility permission is this app's: ask once
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
        turnOn()
        // apps restored at login can be half-ready when yabai first sees them (phantom windows): restart once after login
        if store.s.restartAfterLogin, ProcessInfo.processInfo.systemUptime < 300 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in if self?.yabai.running == true { self?.yabai.restart() } }
        }
        if ProcessInfo.processInfo.environment["YABAIBAR_OPEN_SETTINGS"] != nil { openSettings() }
        // test hook for the self-install: YABAIBAR_TEST_UPDATE=<dmg>:<version>
        if let t = ProcessInfo.processInfo.environment["YABAIBAR_TEST_UPDATE"], let i = t.lastIndex(of: ":") {
            unsetenv("YABAIBAR_TEST_UPDATE")   // or the relaunched copy (open inherits it) installs again, forever
            if let problem = updater.install(URL(fileURLWithPath: String(t[..<i])), String(t[t.index(after: i)...])) { NSLog("update test: \(problem)") }
        }
    }

    func applicationWillTerminate(_ n: Notification) { yabai.stopAndWait() }
    /// double-clicked or dropped .yabaibar files
    func application(_ application: NSApplication, open urls: [URL]) {
        let msgs = urls.map { store.importProfile($0) }
        SettingsWindow.show(store, pane: SettingsWindow.panes.firstIndex(of: "Profiles") ?? 0)
        let a = NSAlert()
        a.messageText = urls.count == 1 ? "Profile" : "Profiles"
        a.informativeText = msgs.joined(separator: "\n\n")
        a.runModal()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool { openSettings(); return false }

    func run(_ h: Hotkey) {
        if h.command == "yabaibar:off" { turnOff(); return }
        if h.command.hasPrefix("yabaibar:space ") {
            let next = h.command.hasSuffix("next")
            if store.extras.loaded {
                work.async { sh(next ? "yabai -m space --focus next || yabai -m space --focus first" : "yabai -m space --focus prev || yabai -m space --focus last") }
            } else { pressMacSpaceKey(next: next) }
            return
        }
        work.async { sh(h.command) }
    }

    /// ⌃→ or ⌃←, macOS's own switch to the next or previous space (works with SIP on)
    func pressMacSpaceKey(next: Bool) {
        let src = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: next ? 124 : 123, keyDown: down)
            e?.flags = [.maskControl, .maskSecondaryFn, .maskNumericPad]   // arrow keys carry fn + numeric pad flags
            e?.post(tap: .cghidEventTap)
        }
    }

    func registerHotkeys() {
        store.taken = yabai.wanted && !store.recording ? hotkeys.register(store.s.hotkeys) { [weak self] in self?.run($0) } : []
        if !yabai.wanted || store.recording { hotkeys.unregister() }
    }

    func writeConfig() { try? yabairc(store.s).write(to: Paths.yabairc, atomically: true, encoding: .utf8) }

    /// a setting changed in the Settings window: tell the running yabai only what changed
    func changed(_ old: Settings, _ new: Settings) {
        writeConfig()
        if old.hotkeys != new.hotkeys { registerHotkeys() }
        guard yabai.running else { return }
        let before = Dictionary(old.config.commands, uniquingKeysWith: { a, _ in a })
        let cmds = new.config.commands.filter { before[$0.0] != $0.1 }.map { "yabai -m config \($0.0) \($0.1)" }
        var ruleCmds: [String] = []
        if old.rules != new.rules {
            ruleCmds = old.rules.map { "yabai -m rule --remove \($0.label)" }
                + new.rules.compactMap { $0.args.map { "yabai -m rule --add " + $0 } } + ["yabai -m rule --apply"]
        }
        if new.extras && !old.extras { loadExtras(); work.async { sh(saSignal) } }
        // the helper lives in the Dock until it restarts; drop the signal first or it loads the helper straight back
        if !new.extras && old.extras { store.extras.loaded = false; work.async { sh("yabai -m signal --remove yabaibar-sa"); sh("killall Dock") } }
        var reset = new; reset.spaces = old.spaces.filter { o in !new.spaces.contains { $0.index == o.index } }.map { SpaceSetting(index: $0.index) }
        let spaceCmds = old.spaces != new.spaces || !cmds.isEmpty ? spaceCommands(new) + spaceCommands(reset) : []
        let all = cmds + spaceCmds + ruleCmds
        if !all.isEmpty { work.async { all.forEach { sh($0) }; DispatchQueue.main.async { self.store.refreshSpaces() } } }
    }

    func loadExtras() {
        work.async {
            let ok = sh("sudo -n \(q(Paths.yabai.path)) --load-sa").status == 0
            DispatchQueue.main.async { self.store.extras.loaded = ok }
        }
    }

    /// One password prompt: allow YabaiBar to load yabai's helper (only this exact yabai file) without asking again.
    func setupExtras() {
        let hash = sh("shasum -a 256 \(q(Paths.yabai.path))").out.split(separator: " ").first.map(String.init) ?? ""
        let path = Paths.yabai.path.replacingOccurrences(of: #"([\\,:= ])"#, with: #"\\$1"#, options: .regularExpression)   // sudoers escaping
        let rule = "\(NSUserName()) ALL=(root) NOPASSWD: sha256:\(hash) \(path) --load-sa"
        let script = "t=$(mktemp) && echo \(q(rule)) > $t && /usr/sbin/visudo -cf $t && install -m 0440 -o root -g wheel $t /private/etc/sudoers.d/yabaibar; r=$?; rm -f $t; exit $r"
        let apple = "do shell script \"\(script.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\""))\" with administrator privileges"
        var err: NSDictionary?
        NSAppleScript(source: apple)?.executeAndReturnError(&err)
        store.refreshExtras()
        if err == nil { var s = store.s; s.extras = true; store.s = s; loadExtras() }
    }

    func update() {
        store.running = yabai.running
        store.error = yabai.error
        let paused = store.pausedUntil != nil
        if let b = item.button {
            b.image = Mark.menuBar(on: yabai.running, paused: paused)
            b.toolTip = yabai.running ? "yabai is on" : paused ? "yabai is paused" : "yabai is off"
        }
        if yabai.running, store.s.extras { loadExtras() }
    }

    // MARK: on / off

    @objc func turnOn() {
        pauseTimer?.invalidate(); store.pausedUntil = nil
        writeConfig()
        yabai.start()
        registerHotkeys()
        update()
    }
    @objc func turnOff() {
        pauseTimer?.invalidate(); store.pausedUntil = nil
        yabai.stop(); registerHotkeys() // shortcut keys type normally again while off
        update()
    }
    @objc func pause(_ sender: NSMenuItem) { pause(minutes: sender.tag) }
    func pause(minutes: Int) {
        turnOff()
        store.pausedUntil = Date().addingTimeInterval(TimeInterval(minutes * 60))
        pauseTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(minutes * 60), repeats: false) { [weak self] _ in self?.turnOn() }
        update()
    }
    @objc func runShortcut(_ sender: NSMenuItem) { if let h = sender.representedObject as? Hotkey { run(h) } }
    @objc func grid() { work.async { makeGrid() } }
    @objc func openSettings() { SettingsWindow.show(store) }
    @objc func searchShortcuts() {
        store.focusSearch = true
        SettingsWindow.show(store, pane: SettingsWindow.panes.firstIndex(of: "Shortcuts")!)
    }
    @objc func checkUpdates() { updater.run(quiet: false) }
    @objc func about() { SettingsWindow.show(store, pane: SettingsWindow.aboutPane) }

    // MARK: menu (native NSMenu: fast, native corners and submenus)

    @objc func toggleYabai(_ sender: NSSwitch) { sender.state == .on ? turnOn() : turnOff() }
    @objc func resume() { turnOn() }
    @objc func support() { NSWorkspace.shared.open(URL(string: "https://ko-fi.com/hertn")!) }

    /// "yabai" with a switch, as the menu's first row
    func switchRow() -> NSView {
        let v = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 30))
        let label = NSTextField(labelWithString: "yabai")
        label.font = .menuFont(ofSize: 0).withWeight(.semibold)
        let sw = NSSwitch()
        sw.controlSize = .small
        sw.state = yabai.running ? .on : .off
        sw.target = self; sw.action = #selector(toggleYabai(_:))
        sw.setAccessibilityLabel("yabai")
        for c in [label, sw] { c.translatesAutoresizingMaskIntoConstraints = false; v.addSubview(c) }
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 14), label.centerYAnchor.constraint(equalTo: v.centerYAnchor),
            sw.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -14), sw.centerYAnchor.constraint(equalTo: v.centerYAnchor),
        ])
        return v
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.autoenablesItems = false   // items set isEnabled themselves (a submenu item can only grey out this way)
        func add(_ title: String, _ action: Selector?, key: String = "", to m: NSMenu? = nil) -> NSMenuItem {
            let i = (m ?? menu).addItem(withTitle: title, action: action, keyEquivalent: key)
            i.target = self
            return i
        }
        let top = NSMenuItem(); top.view = switchRow(); menu.addItem(top)
        if !yabai.running, let e = yabai.error { add("Stopped: \(e)", nil).isEnabled = false }

        let pause = add("Pause", nil), pm = NSMenu()
        pm.autoenablesItems = false
        if let p = store.pausedUntil {
            add("Paused until \(DateFormatter.localizedString(from: p, dateStyle: .none, timeStyle: .short))", nil, to: pm).isEnabled = false
            add("Resume Now", #selector(resume), to: pm)
        } else {
            for m in [5, 15, 60] { add(m < 60 ? "For \(m) Minutes" : "For 1 Hour", #selector(self.pause(_:)), to: pm).tag = m }
        }
        pause.submenu = pm
        pause.isEnabled = yabai.running || store.pausedUntil != nil

        let keys = add("Shortcuts", nil), km = NSMenu()
        km.autoenablesItems = false
        add("Search Shortcuts…", #selector(searchShortcuts), key: "f", to: km)
        km.addItem(.separator())
        let list = store.s.hotkeys.filter { $0.keyCode != nil && !$0.command.isEmpty }
            .sorted { (Action.groups.firstIndex(of: $0.group) ?? 99) < (Action.groups.firstIndex(of: $1.group) ?? 99) }
        for h in list {
            let i = add(h.action?.fullTitle ?? h.title, #selector(runShortcut(_:)), key: Keys.menuKey(h.key), to: km)
            i.isEnabled = yabai.running
            i.keyEquivalentModifierMask = Keys.menuMods(h.mods)
            i.representedObject = h
        }
        keys.submenu = km
        add("Make 2×2 Grid", #selector(grid)).isEnabled = yabai.running

        menu.addItem(.separator())
        add("Settings…", #selector(openSettings), key: ",")
        add("Check for Updates…", #selector(checkUpdates))
        let s = add("Support YabaiBar", #selector(support))
        s.image = NSImage(systemSymbolName: "heart.fill", accessibilityDescription: nil)
        add("About YabaiBar", #selector(about))
        menu.addItem(.separator())
        add("Quit YabaiBar", #selector(NSApplication.terminate(_:)), key: "q").target = NSApp
    }

}

/// 4 tiled windows on this space: rebuild the bsp tree as 2×2 (balance alone keeps an uneven nesting); otherwise just even out
func makeGrid() {
    let all = (try? JSONSerialization.jsonObject(with: Data(sh("yabai -m query --windows --space").out.utf8))) as? [[String: Any]] ?? []
    let ids = all.filter { $0["is-visible"] as? Bool == true && $0["is-floating"] as? Bool == false }.compactMap { $0["id"] as? Int }
    guard ids.count == 4 else { sh("yabai -m space --balance"); return }
    let (a, b, c, d) = (ids[0], ids[1], ids[2], ids[3])
    sh(ids.map { "yabai -m window \($0) --toggle float" }.joined(separator: "; "))
    for cmd in ["yabai -m window \(a) --toggle float",
                "yabai -m window \(a) --insert east; yabai -m window \(b) --toggle float",
                "yabai -m window \(a) --insert south; yabai -m window \(c) --toggle float",
                "yabai -m window \(b) --insert south; yabai -m window \(d) --toggle float",
                "yabai -m space --balance"] { usleep(150_000); sh(cmd) }
}

extension NSFont {
    func withWeight(_ w: NSFont.Weight) -> NSFont { .systemFont(ofSize: pointSize, weight: w) }
}

// MARK: start

if CommandLine.arguments.count > 1, CommandLine.arguments[1] == "--selftest" { selftest(); exit(0) }
if CommandLine.arguments.count > 2, CommandLine.arguments[1] == "--shots" { Shots.run(CommandLine.arguments[2]); exit(0) }

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
