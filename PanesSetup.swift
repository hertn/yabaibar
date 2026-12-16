// General, Windows, Spacing, Mouse and Spaces tabs.
import SwiftUI
import AppKit

// MARK: shared bits of these panes

/// a segmented control for 2-3 short choices
private func Segments(_ b: Binding<String>, _ o: [(String, String)]) -> some View {
    Picker("", selection: b) { ForEach(o, id: \.0) { Text($0.1).tag($0.0) } }
        .labelsHidden().pickerStyle(.segmented).fixedSize()
}

// MARK: General

struct GeneralPane: View {
    @ObservedObject var m: Store
    var status: String {
        if m.running { return "On" }
        if let p = m.pausedUntil { return "Paused until \(DateFormatter.localizedString(from: p, dateStyle: .none, timeStyle: .short))" }
        if let e = m.error { return "Stopped: \(e)" }
        return "Off"
    }
    var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }

    var body: some View {
        Page {
            Group_("yabai") {
                FormRow("yabai", status) { Switch(Binding(get: { m.running }, set: { m.turn($0) })) }
                FormRow("Pause", "Turns back on by itself.") {
                    HStack(spacing: 6) {
                        Button("5 min") { m.pauseFor(5) }
                        Button("15 min") { m.pauseFor(15) }
                        Button("1 hour") { m.pauseFor(60) }
                    }
                    .disabled(!m.running)
                }
                FormRow("Restart", "If a window stops tiling.") { Button("Restart yabai") { m.restart() }.disabled(!m.running) }
            }
            Group_("Permissions") {
                FormRow("Accessibility", "Lets yabai move and resize windows.") {
                    if AXIsProcessTrusted() { Label("Allowed", systemImage: "checkmark.circle.fill").foregroundColor(.secondary) }
                    else {
                        Button("Allow…") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                        }
                    }
                }
            }
            Group_("Startup") {
                FormRow("Open at login") { Switch(Binding(get: { m.openAtLogin }, set: { m.setOpenAtLogin($0) })) }
                FormRow("Tidy up after login", "Re-tiles apps that reopen at login.") { Switch($m.s.restartAfterLogin) }
            }
            Group_("Updates") {
                FormRow("Check automatically") { Switch($m.s.checkUpdates) }
                FormRow("Version \(version)") { Button("Check Now") { m.checkForUpdates() } }
            }
        }
    }
}

// MARK: Windows

struct WindowsPane: View {
    @ObservedObject var m: Store
    var tiled: Bool { m.s.config.layout == "bsp" }
    var body: some View {
        Page {
            InlinePreview(m: m, caption: "Blue outline: the focused window.")
            Group_("Layout") {
                FormRow("Windows", ["bsp": "Side by side, never overlapping.", "stack": "Full size, stacked.",
                                    "float": "Left where you put them."][m.s.config.layout]) {
                    Segments($m.s.config.layout, [("bsp", "Tiled"), ("stack", "Stacked"), ("float", "Floating")])
                }
            }
            Group_("Splitting") {
                FormRow("New window goes") { Segments($m.s.config.windowPlacement, [("second_child", "Right / below"), ("first_child", "Left / above")]) }
                FormRow("Splits off from") {
                    Choice($m.s.config.insertionPoint, [("focused", "Focused window"), ("first", "First window"), ("last", "Last window")])
                }
                FormRow("Direction") { Segments($m.s.config.splitType, [("auto", "Auto"), ("vertical", "Side by side"), ("horizontal", "Top / bottom")]) }
                FormRow("Size", "Share the older window keeps.") { percent($m.s.config.splitRatio, 0.1) }
                FormRow("Keep even", "Same size for all windows.") {
                    Choice($m.s.config.autoBalance, [("off", "Off"), ("on", "Always"), ("x-axis", "Widths only"), ("y-axis", "Heights only")])
                }
                FormRow("Keep zoom", "Zoomed windows stay zoomed.") { Switch($m.s.config.zoomPersist) }
            }
            .disabled(!tiled)
            if !tiled { Text("Splitting only applies to tiled windows.").font(.caption).foregroundColor(.secondary) }
            SpacingGroups(m: m)
        }
    }
}

// MARK: Spacing

/// gaps, room for a bar and menu bar opacity: part of the Windows tab
struct SpacingGroups: View {
    @ObservedObject var m: Store
    @State var separate = false   // edit each edge on its own

    var same: Bool { let c = m.s.config; return c.top == c.bottom && c.top == c.left && c.top == c.right }
    /// one slider for all four edges
    var allEdges: Binding<Int> {
        Binding(get: { m.s.config.top }, set: { v in var c = m.s.config; c.top = v; c.bottom = v; c.left = v; c.right = v; m.s.config = c })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Group_("Gaps") {
                FormRow("Between windows") { pixels($m.s.config.gap) }
                FormRow("Screen edges") {
                    Picker("", selection: Binding(get: { separate || !same }, set: { separate = $0; if !$0 { allEdges.wrappedValue = m.s.config.top } })) {
                        Text("All the same").tag(false); Text("Each edge").tag(true)
                    }
                    .labelsHidden().pickerStyle(.segmented).fixedSize()
                }
                if separate || !same {
                    FormRow("Top") { pixels($m.s.config.top) }
                    FormRow("Bottom") { pixels($m.s.config.bottom) }
                    FormRow("Left") { pixels($m.s.config.left) }
                    FormRow("Right") { pixels($m.s.config.right) }
                } else {
                    FormRow("Edges") { pixels(allEdges) }
                }
            }
            Group_("Room for a bar") {
                FormRow("Leave room", "For bars like SketchyBar.") {
                    Choice($m.s.config.externalBar, [("off", "Off"), ("main", "Main display"), ("all", "All displays")])
                }
                if m.s.config.externalBar != "off" {
                    FormRow("Top") { pixels($m.s.config.barTop, 80) }
                    FormRow("Bottom") { pixels($m.s.config.barBottom, 80) }
                }
            }
            Group_("Menu bar") {
                FormRow("Opacity", "0% hides it, YabaiBar's icon too.") { percent($m.s.config.menubarOpacity) }
            }
        }
    }
}

// MARK: Mouse

struct MousePane: View {
    @ObservedObject var m: Store
    var color: Binding<Color> {
        Binding(get: {
            let v = UInt32(m.s.config.insertFeedbackColor.dropFirst(2), radix: 16) ?? 0xffd75f5f
            return Color(.sRGB, red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255, opacity: Double(v >> 24) / 255)
        }, set: { c in
            guard let n = NSColor(c).usingColorSpace(.sRGB) else { return }
            let p = [n.alphaComponent, n.redComponent, n.greenComponent, n.blueComponent].map { UInt32(($0 * 255).rounded()) }
            m.s.config.insertFeedbackColor = String(format: "0x%02x%02x%02x%02x", p[0], p[1], p[2], p[3])
        })
    }
    var body: some View {
        Page {
            Group_("Drag windows") {
                FormRow("Hold", "Then drag anywhere in a window.") {
                    Choice($m.s.config.mouseModifier, [("fn", "fn"), ("alt", "Option ⌥"), ("cmd", "Command ⌘"), ("ctrl", "Control ⌃"), ("shift", "Shift ⇧")])
                }
                FormRow("Left button") { Segments($m.s.config.mouseAction1, [("move", "Move"), ("resize", "Resize")]) }
                FormRow("Right button") { Segments($m.s.config.mouseAction2, [("move", "Move"), ("resize", "Resize")]) }
                FormRow("Drop on a window", "Near an edge it splits instead.") { Segments($m.s.config.mouseDropAction, [("swap", "Swap"), ("stack", "Stack")]) }
                FormRow("Drop highlight") { ColorPicker("", selection: color).labelsHidden() }
            }
            Group_("Focus") {
                FormRow("Focus follows mouse") {
                    Choice($m.s.config.focusFollowsMouse, [("off", "Off"), ("autofocus", "Focus"), ("autoraise", "Focus and raise")])
                }
                FormRow("Pointer follows focus", "Jumps to windows that shortcuts focus.") { Switch($m.s.config.mouseFollowsFocus) }
            }
            Group_("Displays") {
                FormRow("New windows open on") {
                    Choice($m.s.config.originDisplay, [("default", "Their own display"), ("focused", "Focused display"), ("cursor", "Display with the pointer")])
                }
                FormRow("Display order", "For next and previous display.") {
                    Choice($m.s.config.displayOrder, [("default", "Like macOS"), ("horizontal", "Left to right"), ("vertical", "Top to bottom")])
                }
                FormRow("Skip space animation", "Leave off when extras are on.") { Switch($m.s.config.skipFocusAnimation) }
            }
        }
    }
}

// MARK: Spaces

struct SpacesPane: View {
    @ObservedObject var m: Store

    func setting(_ index: Int) -> Binding<SpaceSetting> {
        Binding(get: { m.s.spaces.first { $0.index == index } ?? SpaceSetting(index: index) },
                set: { v in
                    m.s.spaces.removeAll { $0.index == index }
                    if v != SpaceSetting(index: index) { m.s.spaces.append(v); m.s.spaces.sort { $0.index < $1.index } }
                })
    }

    func addPack(_ mods: [String], _ make: (Int) -> String) {
        for n in 1...9 where !m.s.hotkeys.contains(where: { $0.key == "\(n)" && Set($0.mods) == Set(mods) }) {
            m.s.hotkeys.append(Hotkey(key: "\(n)", mods: mods, command: make(n)))
        }
    }
    func hasPack(_ make: (Int) -> String) -> Bool { (1...9).allSatisfy { n in m.s.hotkeys.contains { $0.command == make(n) } } }

    var body: some View {
        Page {
            Text("Spaces are your Mission Control desktops. Give each one its own name, layout and gaps.")
                .foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            Group_("Your spaces") {
                if !m.running {
                    Prose("Turn yabai on to see your spaces.")
                } else if m.spaces.isEmpty {
                    Prose("Looking for spaces…")
                }
                ForEach(Array(m.spaces.enumerated()), id: \.offset) { _, sp in
                    let i = sp["index"] as? Int ?? 0
                    let b = setting(i)
                    let showing = sp["is-visible"] as? Bool == true
                    FormRow("Space \(i)", "Display \(sp["display"] as? Int ?? 1)" + (showing ? " · showing" : "")) {
                        HStack(spacing: 8) {
                            TextField("Name", text: b.label).frame(width: 100)
                            Choice(b.layout, [("", "Usual layout"), ("bsp", "Tiled"), ("stack", "Stacked"), ("float", "Floating")])
                            Picker("", selection: b.gap) {
                                Text("Usual gaps").tag(-1)
                                ForEach([0, 4, 8, 12, 16, 24], id: \.self) { Text("\($0) px").tag($0) }
                            }
                            .labelsHidden().fixedSize()
                            Button {
                                // later spaces move down one: their settings follow them
                                if sh("yabai -m space \(i) --destroy").status == 0 {
                                    m.s.spaces = m.s.spaces.filter { $0.index != i }.map { var s = $0; if s.index > i { s.index -= 1 }; return s }
                                }
                                m.refreshSpaces()
                            } label: { Image(systemName: "minus.circle") }
                                .buttonStyle(.borderless).help("Remove this space (needs extras)")
                                .disabled(!m.extras.loaded || m.spaces.count < 2)
                        }
                    }
                }
                if m.running {
                    HStack {
                        Button { sh("yabai -m space --create"); m.refreshSpaces() } label: { Label("Add Space", systemImage: "plus") }
                            .disabled(!m.extras.loaded)
                        if !m.extras.loaded { Text("Needs extras.").font(.caption).foregroundColor(.secondary) }
                        Spacer()
                        Button { m.refreshSpaces() } label: { Image(systemName: "arrow.clockwise") }.buttonStyle(.borderless).help("Refresh")
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                }
            }
            Group_("Shortcut sets") {
                FormRow("Go to space 1–9", "⌃1 to ⌃9. Needs extras.") {
                    Button("Add") { addPack(["ctrl"]) { "yabai -m space --focus \($0)" } }
                        .disabled(hasPack { "yabai -m space --focus \($0)" })
                }
                FormRow("Send window to space 1–9", "⌃⇧1 to ⌃⇧9.") {
                    Button("Add") { addPack(["ctrl", "shift"]) { "yabai -m window --space \($0)" } }
                        .disabled(hasPack { "yabai -m window --space \($0)" })
                }
            }
        }
        .onAppear { m.refreshSpaces() }
    }
}

