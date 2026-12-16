// Shortcuts, Rules, Extras and About tabs.
import SwiftUI
import AppKit

// MARK: Shortcuts

/// listens for the next key press in the Settings window
final class KeyRecorder: ObservableObject {
    @Published var target: UUID?
    private var monitor: Any?
    func start(_ id: UUID, _ m: Store, done: @escaping (String, [String]) -> Void) {
        stop(m)
        target = id; m.recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self = self else { return e }
            guard m.recording else { self.stop(m); return e }   // Settings was closed mid-recording
            if e.keyCode == 53 { self.stop(m); return nil }   // Escape cancels
            let mods = Keys.mods(e.modifierFlags)
            if let key = Keys.names[Int(e.keyCode)], Hotkey(key: key, mods: mods).typingSafe {
                done(key, mods); self.stop(m)
            } else { NSSound.beep() }   // a shortcut needs a modifier key, so it can't steal normal typing
            return nil
        }
    }
    func stop(_ m: Store) {
        if let mon = monitor { NSEvent.removeMonitor(mon) }
        monitor = nil; target = nil; m.recording = false
    }
}

struct ShortcutsPane: View {
    @ObservedObject var m: Store
    @StateObject var rec = KeyRecorder()
    @State var query = ""
    @FocusState var searching: Bool

    /// every word typed must appear in the name, group or keys ("alt h", "⌥H", "space 3", "grow")
    func matches(_ text: String) -> Bool {
        let hay = text.lowercased()
        return query.lowercased().split(separator: " ").allSatisfy { hay.contains($0) }
    }
    func words(_ h: Hotkey) -> String {
        let names = h.mods.map { ["alt": "alt option ⌥", "cmd": "cmd command ⌘", "ctrl": "ctrl control ⌃", "shift": "shift ⇧"][$0] ?? $0 }
        return "\(h.action?.fullTitle ?? h.title) \(h.group) \(h.combo) \(names.joined(separator: " ")) \(h.key)"
    }

    func clash(_ h: Hotkey) -> Hotkey? {
        m.s.hotkeys.first { $0.id != h.id && !h.key.isEmpty && $0.key == h.key && Set($0.mods) == Set(h.mods) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                TextField("Search shortcuts, like “grow” or “alt h”", text: $query)
                    .textFieldStyle(.plain).focused($searching)
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundColor(.secondary) }.buttonStyle(.borderless)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
            .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 2)
            .onAppear { if m.focusSearch { searching = true; m.focusSearch = false } }
            .onChange(of: m.focusSearch) { if $0 { searching = true; m.focusSearch = false } }
            Page {
                let unused = query.isEmpty ? [] : Action.all.filter { a in
                    !m.s.hotkeys.contains { $0.command == a.command } && matches("\(a.fullTitle) \(a.group)")
                }
                if !query.isEmpty && unused.isEmpty && !m.s.hotkeys.contains(where: { matches(words($0)) }) {
                    Text("Nothing matches “\(query)”.").foregroundColor(.secondary).frame(maxWidth: .infinity).padding(.vertical, 30)
                }
                ForEach(Action.groups + [""], id: \.self) { g in
                    let list = m.s.hotkeys.filter { $0.group == g && (query.isEmpty || matches(words($0))) }
                    if !list.isEmpty {
                        Group_(g.isEmpty ? "Not set" : g) {
                            ForEach(list) { h in row(h) }
                        }
                    }
                }
                if !unused.isEmpty {
                    Group_("Not set up yet") {
                        ForEach(unused) { a in
                            FormRow(a.fullTitle.trimmingCharacters(in: .whitespaces), a.extras ? "Needs extras" : nil) {
                                Button("Add") {
                                    let h = Hotkey(command: a.command)
                                    m.s.hotkeys.append(h)
                                    query = ""
                                    rec.start(h.id, m) { key, mods in binding(h).wrappedValue.key = key; binding(h).wrappedValue.mods = mods }
                                }
                                .help("Adds it, then waits for you to press its keys")
                            }
                        }
                    }
                }
            }
            Divider()
            HStack {
                Button { m.s.hotkeys.append(Hotkey()) } label: { Label("Add Shortcut", systemImage: "plus") }
                Spacer()
                Text("Keys work only while yabai is on.").font(.caption).foregroundColor(.secondary)
                Spacer()
                Button("Reset to Default") { m.s.hotkeys = Hotkey.standard }
                    .disabled(m.s.hotkeys == Hotkey.standard)
            }
            .padding(.horizontal, 20).padding(.vertical, 10)
        }
        .onDisappear { rec.stop(m) }
    }

    func binding(_ h: Hotkey) -> Binding<Hotkey> {
        Binding(get: { m.s.hotkeys.first { $0.id == h.id } ?? h },
                set: { v in if let i = m.s.hotkeys.firstIndex(where: { $0.id == h.id }) { m.s.hotkeys[i] = v } })
    }

    func row(_ h: Hotkey) -> some View {
        let note: String? = m.taken.contains(h.id) ? "Another app uses these keys"
            : clash(h).map { "Same keys as “\($0.title)”" }
            ?? (h.action?.extras == true && !m.extras.loaded ? "Needs extras" : nil)
        return ShortcutRow(h: h, note: note, recording: rec.target == h.id,
                           scratchpads: m.s.rules.map(\.scratchpad).filter { !$0.isEmpty },
                           pick: { binding(h).wrappedValue.command = $0 },
                           record: { rec.start(h.id, m) { key, mods in binding(h).wrappedValue.key = key; binding(h).wrappedValue.mods = mods } },
                           remove: { m.s.hotkeys.removeAll { $0.id == h.id } })
    }
}

/// one shortcut: what it does (click to change) on the left, its keys as key caps on the right, remove on hover
private struct ShortcutRow: View {
    let h: Hotkey, note: String?, recording: Bool, scratchpads: [String]
    let pick: (String) -> Void, record: () -> Void, remove: () -> Void
    @State var hover = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                // keys first, in a fixed column, so they sit right next to what they do (a cheat sheet)
                Button(action: record) { caps }
                    .buttonStyle(.plain)
                    .help("Click, then press the keys. Escape cancels.")
                    .frame(width: max(84, CGFloat(Keys.symbols(h.mods).count + 1) * 25), alignment: .leading)   // 3 caps fit; more widen this row only
                VStack(alignment: .leading, spacing: 2) {
                    Menu { ActionMenu(scratchpads: scratchpads, pick: pick) } label: { Text(h.action?.fullTitle ?? h.title) }
                        .menuStyle(.borderlessButton).fixedSize()
                        .help("Choose what these keys do")
                    if let n = note {
                        Label(n, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundColor(.orange)
                    }
                }
                Spacer(minLength: 12)
                Button(action: remove) { Image(systemName: "minus.circle.fill").foregroundColor(.secondary) }
                    .buttonStyle(.borderless).help("Remove this shortcut")
                    .opacity(hover ? 1 : 0)
            }
            .padding(.horizontal, 12).frame(minHeight: 40)
            Divider().padding(.leading, 12)
        }
        .contentShape(Rectangle())
        .onHover { hover = $0 }
    }

    /// the keys drawn as separate key caps, or a prompt while recording
    @ViewBuilder var caps: some View {
        if recording || h.combo.isEmpty {
            Text(recording ? "Press keys…" : "Record Keys")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(recording ? .white : .accentColor)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(recording ? Color.accentColor : Color.accentColor.opacity(0.12)))
        } else {
            HStack(spacing: 3) {
                ForEach(Array((Keys.symbols(h.mods).map(String.init) + [Keys.display(h.key)]).enumerated()), id: \.offset) { _, k in
                    Text(k)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .frame(minWidth: 22, minHeight: 22)
                        .padding(.horizontal, k.count > 1 ? 4 : 0)
                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
                        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Color.primary.opacity(0.15)))
                        .shadow(color: .black.opacity(0.08), radius: 0, y: 1)
                }
            }
            .contentShape(Rectangle())
        }
    }
}

/// every action, one submenu per group, some groups with their own submenus
struct ActionMenu: View {
    let scratchpads: [String]
    let pick: (String) -> Void
    func button(_ a: Action) -> some View {
        Button(a.title.trimmingCharacters(in: .whitespaces) + (a.extras ? " (needs extras)" : "")) { pick(a.command) }
    }
    var body: some View {
        ForEach(Action.groups, id: \.self) { g in
            let list = Action.all.filter { $0.group == g }
            Menu(g) {
                ForEach(list.filter { $0.sub == nil }) { button($0) }
                let subs = list.compactMap(\.sub).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
                ForEach(subs, id: \.self) { sub in
                    Menu(sub) { ForEach(list.filter { $0.sub == sub }) { button($0) } }
                }
                if g == "Window" && !scratchpads.isEmpty {
                    Menu("Show or hide a scratchpad (needs extras)") {
                        ForEach(scratchpads, id: \.self) { n in Button(n) { pick(Hotkey.scratchPrefix + q(n)) } }
                    }
                }
            }
        }
    }
}

// MARK: Rules

struct RulesPane: View {
    @ObservedObject var m: Store
    @State var open = Set<UUID>()
    static let suggested = ["System Preferences", "System Settings", "Calculator", "Archive Utility", "Software Update", "Installer", "Activity Monitor"]

    var runningApps: [String] {
        Array(Set(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap(\.localizedName))).sorted()
    }

    /// the app's own icon when it's installed, a plain window otherwise
    func icon(_ app: String) -> NSImage {
        let path = ["/Applications", "/System/Applications", "/System/Applications/Utilities", "/Applications/Utilities",
                    NSHomeDirectory() + "/Applications"].map { "\($0)/\(app).app" }.first { FileManager.default.fileExists(atPath: $0) }
        return path.map { NSWorkspace.shared.icon(forFile: $0) } ?? NSImage(systemSymbolName: "macwindow", accessibilityDescription: nil)!
    }

    func binding(_ r: Rule) -> Binding<Rule> {
        Binding(get: { m.s.rules.first { $0.id == r.id } ?? r },
                set: { v in if let i = m.s.rules.firstIndex(where: { $0.id == r.id }) { m.s.rules[i] = v } })
    }

    var body: some View {
        VStack(spacing: 0) {
            Page {
                Text("Choose apps whose windows float instead of tiling, or open somewhere special.")
                    .font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                if m.s.rules.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "macwindow.on.rectangle").font(.system(size: 30)).foregroundColor(.secondary)
                        Text("No rules yet").font(.headline)
                        Text("Every app's windows are tiled.").foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 40)
                }
                ForEach(m.s.rules) { r in card(r) }
            }
            Divider()
            HStack {
                Button { m.s.rules.append(Rule()) } label: { Label("Add Rule", systemImage: "plus") }
                Spacer()
                Button("Add Common Apps") {
                    let have = Set(m.s.rules.map(\.app))
                    m.s.rules += RulesPane.suggested.filter { !have.contains($0) }.map { Rule(app: $0) }
                }
                .help(RulesPane.suggested.joined(separator: ", "))
            }
            .padding(.horizontal, 20).padding(.vertical, 10)
        }
    }

    func card(_ r: Rule) -> some View {
        let b = binding(r)
        return Group_("") {
            HStack(spacing: 10) {
                Image(nsImage: icon(r.app)).resizable().frame(width: 26, height: 26)
                TextField("App name", text: b.app).textFieldStyle(.plain).font(.body.weight(.medium))
                Menu {
                    ForEach(runningApps, id: \.self) { a in Button(a) { b.wrappedValue.app = a } }
                } label: { Image(systemName: "chevron.up.chevron.down") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Pick an open app")
                Spacer(minLength: 8)
                Picker("", selection: b.float) { Text("Float").tag(true); Text("Tile").tag(false) }
                    .labelsHidden().pickerStyle(.segmented).fixedSize()
                Button { open.formSymmetricDifference([r.id]) } label: {
                    Image(systemName: "chevron.right").rotationEffect(.degrees(open.contains(r.id) ? 90 : 0))
                }
                .buttonStyle(.borderless).help("More options")
                Button { m.s.rules.removeAll { $0.id == r.id } } label: { Image(systemName: "minus.circle.fill").foregroundColor(.secondary) }
                    .buttonStyle(.borderless).help("Remove this rule")
            }
            .padding(.horizontal, 12).frame(minHeight: 46)
            if open.contains(r.id) { Divider().padding(.leading, 12); more(r, b) }
        }
    }

    @ViewBuilder func more(_ r: Rule, _ b: Binding<Rule>) -> some View {
            FormRow("Only windows titled", "Leave empty for all its windows") {
                TextField("Any title", text: b.title).frame(width: 170)
            }
            FormRow("Open on display") {
                Picker("", selection: b.display) { Text("Any").tag(0); ForEach(1...4, id: \.self) { Text("Display \($0)").tag($0) } }
                    .labelsHidden().fixedSize()
            }
            FormRow("Open on space") {
                Picker("", selection: b.space) { Text("Any").tag(0); ForEach(1...9, id: \.self) { Text("Space \($0)").tag($0) } }
                    .labelsHidden().fixedSize()
            }
            FormRow("Place it", "Where floating windows appear") {
                Choice(b.grid, [("", "Where it opens"), ("1:2:0:0:1:1", "Left half"), ("1:2:1:0:1:1", "Right half"), ("2:1:0:0:1:1", "Top half"),
                                ("2:1:0:1:1:1", "Bottom half"), ("4:4:1:1:2:2", "Centre"), ("1:1:0:0:1:1", "Whole screen")])
            }
            FormRow("Show on all spaces", m.extras.loaded ? nil : "Needs extras") { Switch(b.sticky) }.disabled(!m.extras.loaded)
            FormRow("Scratchpad name", m.extras.loaded ? "A shortcut can then pop it in and out" : "Needs extras") {
                TextField("Name", text: b.scratchpad).frame(width: 140)
            }
            .disabled(!m.extras.loaded)
            FormRow("Opacity", m.extras.loaded ? "0% means normal" : "Needs extras") { percent(b.opacity) }.disabled(!m.extras.loaded)
    }
}

// MARK: Extras

struct ExtrasPane: View {
    @ObservedObject var m: Store
    static let easings = ["sine", "quad", "cubic", "quart", "quint", "expo", "circ"].flatMap { n in
        ["in", "out", "in_out"].map { ("ease_\($0)_\(n)", "\($0.replacingOccurrences(of: "_", with: "-").capitalized) \(n)") }
    }

    var sipText: String {
        switch m.extras.sip {
        case .on: return "On (normal)"
        case .off: return "Off"
        case .partlyOffEnough: return "Partly off"
        case .partlyOffNotEnough: return "Partly off, not enough"
        case .unknown: return "Unknown"
        }
    }

    var steps: String {
        if m.extras.oclp {
            return """
            This Mac uses OpenCore Legacy Patcher, which sets SIP itself.
            1. Open OpenCore-Patcher, then Settings, then the Security tab.
            2. Lower the SIP setting so “Filesystem Protections” and “Debugging Restrictions” are off.
            3. Click Build and Install OpenCore, then restart.
            """
        }
        var s = """
        1. Shut down the Mac.
        2. \(m.extras.appleSilicon ? "Hold the power button until “Loading startup options” shows, click Options, then Continue." : "Turn it on while holding ⌘R until the Apple logo shows (Recovery).")
        3. In the menu bar choose Utilities, then Terminal.
        4. Type: csrutil disable --with kext --with dtrace --with basesystem\(m.extras.appleSilicon ? "" : " --with nvram")
        5. Press Return, confirm, then restart from the Apple menu.
        """
        if m.extras.appleSilicon {
            s += "\n6. Back in macOS, open Terminal and type: sudo nvram boot-args=-arm64e_preview_abi\n7. Restart once more."
        }
        return s + "\nTo undo it later: the same steps with csrutil enable."
    }

    var sipOK: Bool { m.extras.possible }

    func status(_ text: String, ok: Bool) -> some View {
        HStack(spacing: 6) {
            Circle().fill(ok ? Color.green : Color.orange).frame(width: 8, height: 8)
            Text(text).foregroundColor(.secondary)
        }
    }

    var body: some View {
        Page {
            Text("Extras add window transparency, no shadows, animations and instant space switching. Everything else works without them.")
                .font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            Group_("This Mac") {
                FormRow("System Integrity Protection", "Must be partly off for extras") { status(sipText, ok: sipOK) }
                if m.extras.appleSilicon {
                    FormRow("Apple Silicon boot setting") { status(m.extras.bootArg ? "Done" : "Not set", ok: m.extras.bootArg) }
                }
                FormRow("Helper permission", "One password, then never again") {
                    if m.extras.helperAllowed { status("Allowed", ok: true) }
                    else { Button("Allow…") { m.setupExtras() }.disabled(!sipOK) }
                }
                FormRow("Use extras", m.s.extras ? (m.extras.loaded ? "Loaded" : "Not loaded yet") : nil) {
                    Switch($m.s.extras)
                }
                .disabled(!m.s.extras && (!sipOK || !m.extras.helperAllowed))   // can always be turned off
            }
            Group_("What is SIP?") {
                Prose("A safety lock in macOS. It stops any app from changing macOS or reaching inside other apps, like the Dock, where yabai's helper lives. Turning parts of it off makes malware a little easier, so only do it if you want the extras. It can be turned back on any time.")
            }
            if !sipOK {
                Group_(m.extras.oclp ? "Turn SIP partly off (OpenCore Legacy Patcher)" : "Turn SIP partly off") {
                    Prose(steps).textSelection(.enabled)
                }
            }
            Group_("Extras settings") {
                FormRow("Window shadows") {
                    Choice($m.s.config.shadow, [("on", "All windows"), ("float", "Only floating windows"), ("off", "No windows")])
                }
                FormRow("Fade background windows") { Switch($m.s.config.opacity) }
                FormRow("Focused window") { percent($m.s.config.activeOpacity, 0.1) }.disabled(!m.s.config.opacity)
                FormRow("Other windows") { percent($m.s.config.normalOpacity, 0.1) }.disabled(!m.s.config.opacity)
                FormRow("Fade time") { seconds($m.s.config.opacityDuration) }.disabled(!m.s.config.opacity)
                FormRow("Window animation", "Needs Screen Recording permission") { seconds($m.s.config.animationDuration) }
                FormRow("Animation style") { Choice($m.s.config.animationEasing, ExtrasPane.easings) }.disabled(m.s.config.animationDuration == 0)
            }
            .disabled(!m.extras.loaded)
            ExtrasNote(m: m)
        }
    }
}

// MARK: About

let repoURL = "https://github.com/hertn/yabaibar"

struct AboutPane: View {
    @ObservedObject var m: Store
    let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    @State var yabaiVersion = ""

    func link(_ title: String, _ url: String) -> some View {
        Link(title, destination: URL(string: url)!).foregroundColor(.accentColor).help(url)
    }
    var dot: some View { Text("·").foregroundColor(.secondary) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("YabaiBar").font(.system(size: 20, weight: .semibold))
                        Text("Version \(version)").foregroundColor(.secondary).textSelection(.enabled)
                    }
                }
                Text("A friendly app for the yabai tiling window manager: every setting and shortcut in one place, and an on/off switch in your menu bar.")
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    link("GitHub", "https://github.com/hertn"); dot
                    link("Source Code", repoURL)
                }
                KofiButton()
                Text("Made by hertn with Claude. Free and open source, MIT License.")
                    .foregroundColor(.secondary)
                // yabai: credited in small print only
                VStack(alignment: .leading, spacing: 3) {
                    Divider().padding(.bottom, 6)
                    HStack(spacing: 4) {
                        Text("Tiling by yabai \(yabaiVersion)by Åsmund Vikane, MIT License.")
                        link("GitHub", "https://github.com/asmvik/yabai")
                        Text("·")
                        link("Wiki", "https://github.com/asmvik/yabai/wiki")
                    }
                    Text("YabaiBar isn't made by or affiliated with the yabai project.")
                }
                .font(.system(size: 11)).foregroundColor(.secondary)
                .padding(.top, 10)
            }
            .font(.system(size: 13))
            .padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear {
            let out = sh(q(Paths.yabai.path) + " --version").out.trimmingCharacters(in: .whitespacesAndNewlines)
            yabaiVersion = out.hasPrefix("yabai-v") ? String(out.dropFirst(7)) + " " : ""
        }
    }
}

/// Ko-fi's own blue capsule, a little brighter under the pointer
struct KofiButton: View {
    @State var hover = false
    var body: some View {
        Button { NSWorkspace.shared.open(URL(string: "https://ko-fi.com/hertn")!) } label: {
            Label("Support me on Ko-fi", systemImage: "cup.and.saucer.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 16).padding(.vertical, 8)
                .background(Capsule().fill(Color(red: 0.16, green: 0.67, blue: 0.88).opacity(hover ? 0.85 : 1)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help("https://ko-fi.com/hertn")
    }
}
