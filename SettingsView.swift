// Settings window: a sidebar of tabs with coloured icons and the tab's page on the right, drawn by hand in the style
// of macOS 13+ System Settings so it looks the same on macOS 12. Grouped rows, a small live sketch on top of the
// tabs it helps. Every change applies at once.
import SwiftUI
import AppKit

let windowSize = CGSize(width: 760, height: 560)
let sidebarWidth: CGFloat = 224
let titleHeight: CGFloat = 66
/// the page area each tab gets (the window minus sidebar and title)
let settingsSize = CGSize(width: windowSize.width - sidebarWidth - 1, height: windowSize.height - titleHeight)

// MARK: window

/// which tab is showing
final class SettingsNav: ObservableObject {
    @Published var selected = 0
    @Published var highlight: String?   // a setting found by search: its row scrolls into view and lights up
}

/// a setting the sidebar search can find: its tab, group, row title, and other words people might type
struct SettingHit: Hashable {
    let pane: String, group: String, title: String, words: String
    init(_ pane: String, _ group: String, _ title: String, _ words: String = "") { self.pane = pane; self.group = group; self.title = title; self.words = words }

    // shortcut: hand-kept list of rows, add a line here when adding a FormRow
    static let all = [
        SettingHit("General", "yabai", "yabai", "on off turn enable disable start stop"),
        SettingHit("General", "yabai", "Pause", "minutes break"),
        SettingHit("General", "yabai", "Restart", "reload"),
        SettingHit("General", "Permissions", "Accessibility", "permission privacy allow"),
        SettingHit("General", "Startup", "Open at login", "launch boot startup"),
        SettingHit("General", "Startup", "Tidy up after login", "retile"),
        SettingHit("General", "Updates", "Check automatically", "update version"),
        SettingHit("Profiles", "Profiles", "Built in", "profile preset default roomy stacked floating"),
        SettingHit("Profiles", "Profiles", "Yours", "profile save share import export file"),
        SettingHit("Windows", "Layout", "Windows", "layout bsp tile tiled tiling stack stacked float floating"),
        SettingHit("Windows", "Splitting", "New window goes", "placement child left right"),
        SettingHit("Windows", "Splitting", "Splits off from", "insertion point"),
        SettingHit("Windows", "Splitting", "Direction", "split vertical horizontal"),
        SettingHit("Windows", "Splitting", "Size", "split ratio percent"),
        SettingHit("Windows", "Splitting", "Keep even", "balance equal"),
        SettingHit("Windows", "Splitting", "Keep zoom", "zoom persist fullscreen"),
        SettingHit("Windows", "Gaps", "Between windows", "gap gaps spacing space"),
        SettingHit("Windows", "Gaps", "Screen edges", "padding margin gaps"),
        SettingHit("Windows", "Gaps", "Edges", "padding margin top bottom left right"),
        SettingHit("Windows", "Room for a bar", "Leave room", "external bar sketchybar status"),
        SettingHit("Windows", "Menu bar", "Opacity", "menubar hide transparent"),
        SettingHit("Spaces", "Your spaces", "Your spaces", "desktop desktops name label layout padding"),
        SettingHit("Spaces", "Shortcut sets", "Go to space 1–9", "desktop switch keys"),
        SettingHit("Spaces", "Shortcut sets", "Send window to space 1–9", "desktop move keys"),
        SettingHit("Rules", "Rules", "Rules", "app float manage ignore exclude per-app grid sticky scratchpad"),
        SettingHit("Shortcuts", "Shortcuts", "Shortcuts", "keys hotkey keyboard key combo record"),
        SettingHit("Mouse", "Drag windows", "Hold", "modifier key drag alt cmd"),
        SettingHit("Mouse", "Drag windows", "Left button", "move drag"),
        SettingHit("Mouse", "Drag windows", "Right button", "resize drag"),
        SettingHit("Mouse", "Drag windows", "Drop on a window", "swap stack drop action"),
        SettingHit("Mouse", "Drag windows", "Drop highlight", "colour color"),
        SettingHit("Mouse", "Focus", "Focus follows mouse", "autofocus autoraise hover"),
        SettingHit("Mouse", "Focus", "Pointer follows focus", "cursor mouse follows"),
        SettingHit("Mouse", "Displays", "New windows open on", "display monitor screen"),
        SettingHit("Mouse", "Displays", "Display order", "display monitor arrangement"),
        SettingHit("Mouse", "Displays", "Skip space animation", "animation desktop switch"),
        SettingHit("Extras", "This Mac", "System Integrity Protection", "sip csrutil security"),
        SettingHit("Extras", "This Mac", "Helper permission", "sudo password scripting addition"),
        SettingHit("Extras", "This Mac", "Use extras", "sip scripting addition"),
        SettingHit("Extras", "Extras settings", "Window shadows", "shadow"),
        SettingHit("Extras", "Extras settings", "Fade background windows", "opacity dim inactive transparency"),
        SettingHit("Extras", "Extras settings", "Fade time", "opacity duration"),
        SettingHit("Extras", "Extras settings", "Window animation", "animate duration"),
        SettingHit("About", "About", "About", "version support ko-fi github source"),
    ]

    static func find(_ query: String) -> [SettingHit] {
        let words = query.lowercased().split(separator: " ")
        guard !words.isEmpty else { return [] }
        return all.filter { h in
            let hay = "\(h.title) \(h.group) \(h.words)".lowercased()
            return words.allSatisfy { hay.contains($0) }
        }
    }
}

struct HighlightKey: EnvironmentKey { static let defaultValue: String? = nil }
extension EnvironmentValues {
    var highlight: String? { get { self[HighlightKey.self] } set { self[HighlightKey.self] = newValue } }
}

enum SettingsWindow {
    private static var window: NSWindow?
    private static let nav = SettingsNav()
    static let panes = ["General", "Profiles", "Windows", "Spaces", "Rules", "Shortcuts", "Mouse", "Extras", "About"]
    static var aboutPane: Int { panes.count - 1 }
    /// sidebar sections, as in System Settings: a little gap between them
    static let sections = [[0, 1], [2, 3, 4], [5, 6], [7], [8]]   // app · windows · input · extras · about
    static let sectionTitles = ["YabaiBar", "Windows", "Keyboard & Mouse", "Advanced", "Info"]
    /// what each tab holds, shown under its name and searched by the sidebar's search field
    static let subtitles = ["On/off, login, updates", "Save and share setups", "Layout, splits, gaps", "Desktops", "Per-app windows",
                            "Keys", "Drag and focus", "Needs SIP off", "Version, support"]

    static func pane(_ i: Int, _ m: Store) -> AnyView {
        switch i {
        case 0: return AnyView(GeneralPane(m: m))
        case 1: return AnyView(ProfilesPane(m: m))
        case 2: return AnyView(WindowsPane(m: m))
        case 3: return AnyView(SpacesPane(m: m))
        case 4: return AnyView(RulesPane(m: m))
        case 5: return AnyView(ShortcutsPane(m: m))
        case 6: return AnyView(MousePane(m: m))
        case 7: return AnyView(ExtrasPane(m: m))
        default: return AnyView(AboutPane(m: m))
        }
    }
    static let symbols = ["gearshape.fill", "person.crop.rectangle.stack.fill", "rectangle.split.2x1.fill", "square.on.square.fill",
                          "list.bullet", "keyboard.fill", "cursorarrow.motionlines", "puzzlepiece.extension.fill", "info.circle.fill"]
    static let colors: [Color] = [.gray, .purple, .blue, .cyan, .green, .orange, .indigo, .red, .gray]

    /// the whole window's content: sidebar, title, page (also used to draw it offscreen)
    static func root(_ m: Store, selected: Int? = nil) -> some View {
        if let s = selected { nav.selected = s }
        return SettingsRoot(m: m, nav: nav)
    }

    /// While Settings is open YabaiBar is a normal app (Dock icon, own menu bar), so ⌘C/⌘V/⌘W/⌘Q work.
    private static func becomeRegular() {
        if NSApp.mainMenu == nil {
            let bar = NSMenu()
            func sub(_ title: String, _ items: [NSMenuItem]) { let i = NSMenuItem(), m = NSMenu(title: title); items.forEach(m.addItem); i.submenu = m; bar.addItem(i) }
            func item(_ t: String, _ a: Selector, _ k: String, _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem {
                let i = NSMenuItem(title: t, action: a, keyEquivalent: k); i.keyEquivalentModifierMask = mods; return i
            }
            sub("YabaiBar", [item("Hide YabaiBar", #selector(NSApplication.hide(_:)), "h"),
                             item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
                             item("Show All", #selector(NSApplication.unhideAllApplications(_:)), ""), .separator(),
                             item("Quit YabaiBar", #selector(NSApplication.terminate(_:)), "q")])
            sub("Edit", [item("Undo", Selector(("undo:")), "z"), item("Redo", Selector(("redo:")), "z", [.command, .shift]), .separator(),
                         item("Cut", #selector(NSText.cut(_:)), "x"), item("Copy", #selector(NSText.copy(_:)), "c"),
                         item("Paste", #selector(NSText.paste(_:)), "v"), item("Select All", #selector(NSText.selectAll(_:)), "a")])
            sub("Window", [item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
                           item("Close", #selector(NSWindow.performClose(_:)), "w")])
            NSApp.mainMenu = bar
        }
        NSApp.setActivationPolicy(.regular)
    }

    /// switch tabs from inside a pane
    static func select(_ name: String) {
        if let i = panes.firstIndex(of: name) { nav.selected = i }
    }

    static func show(_ m: Store, pane open: Int? = nil) {
        m.refreshExtras()
        if window == nil {
            let w = NSWindow(contentRect: CGRect(origin: .zero, size: windowSize),
                             styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = "YabaiBar Settings"
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isReleasedWhenClosed = false
            // a plain hosting view filling the window: on macOS 12 a hosting controller keeps a title-bar strip of
            // safe area and the page ends up short, leaving a bar along the bottom
            let host = NSHostingView(rootView: root(m))
            w.contentView = host
            w.setContentSize(windowSize)
            w.center()
            window = w
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { _ in
                m.recording = false
                NSApp.setActivationPolicy(.accessory)
            }
        }
        nav.selected = open ?? 0   // always the first tab unless asked
        becomeRegular()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        DispatchQueue.main.async { window?.makeFirstResponder(nil) }
    }
}

struct SettingsRoot: View {
    @ObservedObject var m: Store
    @ObservedObject var nav: SettingsNav
    @State var query = ""

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                Text(SettingsWindow.panes[nav.selected])
                    .font(.system(size: 22, weight: .bold))
                    .padding(.horizontal, 24).padding(.top, 30)
                    .frame(height: titleHeight, alignment: .bottomLeading)
                SettingsWindow.pane(nav.selected, m).id(nav.selected).environment(\.highlight, nav.highlight)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(nsColor: .textBackgroundColor))
        }
        .frame(minWidth: windowSize.width, maxWidth: .infinity, minHeight: windowSize.height, maxHeight: .infinity)
        .ignoresSafeArea()
    }

    /// settings matching the search; a click opens the tab and lights the row up
    var results: some View {
        let hits = SettingHit.find(query)
        return VStack(alignment: .leading, spacing: 0) {
            Text(hits.isEmpty ? "No settings found" : "Settings").font(.system(size: 11, weight: .semibold)).foregroundColor(.white.opacity(0.5))
                .padding(.leading, 8).padding(.top, 9).padding(.bottom, 3)
            if !hits.isEmpty {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(hits.enumerated()), id: \.element) { k, h in
                            if k > 0 { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1).padding(.leading, 38) }
                            ResultRow(hit: h) { open(h) }
                        }
                    }
                }
                .frame(maxHeight: 420)
                .fixedSize(horizontal: false, vertical: true)
                .background(Color.white.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.1)))
            }
        }
    }

    func open(_ h: SettingHit) {
        guard let i = SettingsWindow.panes.firstIndex(of: h.pane) else { return }
        nav.highlight = h.title
        nav.selected = i
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { if nav.highlight == h.title { nav.highlight = nil } }
    }

    // dark sidebar: graphite into navy, groups as cards, two-line rows, search on top
    var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer().frame(height: 36)   // under the window buttons
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundColor(.white.opacity(0.5))
                TextField("Search", text: $query).textFieldStyle(.plain).font(.system(size: 13)).foregroundColor(.white)
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundColor(.white.opacity(0.5)) }.buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8).frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.white.opacity(0.1)))
            if !query.isEmpty { results } else {
            ForEach(Array(SettingsWindow.sections.enumerated()), id: \.offset) { n, section in
                let rows = section
                if !rows.isEmpty {
                    Text(SettingsWindow.sectionTitles[n]).font(.system(size: 11, weight: .semibold)).foregroundColor(.white.opacity(0.5))
                        .padding(.leading, 8).padding(.top, 9).padding(.bottom, 3)
                    VStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.element) { k, i in
                            if k > 0 { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1).padding(.leading, 38) }
                            SidebarRow(index: i, selected: nav.selected == i) { nav.selected = i }
                        }
                    }
                    .background(Color.white.opacity(0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.1)))
                }
            }
            }
            Spacer(minLength: 8)
            // the app's name sits quietly at the bottom: it isn't a setting
            HStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 20, height: 20).accessibilityHidden(true)
                Text("YabaiBar \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")")
                    .font(.system(size: 11)).foregroundColor(.white.opacity(0.6))
                Spacer()
            }
            .padding(.horizontal, 8).padding(.bottom, 10)
        }
        .padding(.horizontal, 12)
        .frame(width: sidebarWidth)
        .frame(maxHeight: .infinity)
        .background(LinearGradient(colors: [Color(red: 0.16, green: 0.17, blue: 0.20), Color(red: 0.09, green: 0.11, blue: 0.18)],
                                   startPoint: .top, endPoint: .bottom))
        .environment(\.colorScheme, .dark)
    }
}

/// a search result: the setting, and where it lives
struct ResultRow: View {
    let hit: SettingHit, action: () -> Void
    @State var hover = false
    var body: some View {
        let i = SettingsWindow.panes.firstIndex(of: hit.pane) ?? 0
        Button(action: action) {
            HStack(spacing: 9) {
                IconTile(symbol: SettingsWindow.symbols[i], color: SettingsWindow.colors[i], size: 22)
                VStack(alignment: .leading, spacing: 0) {
                    Text(hit.title).font(.system(size: 12.5, weight: .medium)).foregroundColor(.white).lineLimit(1)
                    Text(hit.group == hit.pane || hit.group == hit.title ? hit.pane : "\(hit.pane) › \(hit.group)")
                        .font(.system(size: 10.5)).foregroundColor(.white.opacity(0.55)).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).frame(height: 33)
            .background(hover ? Color.white.opacity(0.1) : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

/// a sidebar tab: coloured icon tile, name and what it holds; soft white highlight when chosen
struct SidebarRow: View {
    let index: Int, selected: Bool, action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                IconTile(symbol: SettingsWindow.symbols[index], color: SettingsWindow.colors[index], size: 22)
                VStack(alignment: .leading, spacing: 0) {
                    Text(SettingsWindow.panes[index]).font(.system(size: 12.5, weight: .medium)).foregroundColor(.white)
                    Text(SettingsWindow.subtitles[index]).font(.system(size: 10.5)).foregroundColor(.white.opacity(0.55)).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).frame(height: 33)
            .background(selected ? Color.white.opacity(0.15) : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(SettingsWindow.panes[index])
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

/// a white symbol on a rounded coloured square, as System Settings draws its icons
struct IconTile: View {
    let symbol: String, color: Color
    var size: CGFloat = 22
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
            .fill(LinearGradient(colors: [color.opacity(0.85), color], startPoint: .top, endPoint: .bottom))
            .frame(width: size, height: size)
            .overlay(Image(systemName: symbol).font(.system(size: size * 0.5, weight: .semibold)).foregroundColor(.white))
            .accessibilityHidden(true)
    }
}

/// the frosted sidebar background
struct VisualEffect: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView(); v.material = material; v.blendingMode = .behindWindow; v.state = .followsWindowActiveState
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) { v.material = material }
}

// MARK: building blocks

/// a titled group of rows on a rounded panel, as in System Settings
struct Group_<C: View>: View {
    let title: String, content: C
    init(_ t: String, @ViewBuilder _ c: () -> C) { title = t; content = c() }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !title.isEmpty { Heading(title).padding(.leading, 2) }
            VStack(spacing: 0) { content }
                .padding(.bottom, -1)   // hides the hairline under the last row
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.035)))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.07)))
        }
    }
}

/// a hairline between rows, inset like System Settings
struct RowLine: View {
    var body: some View { Rectangle().fill(Color.primary.opacity(0.07)).frame(height: 1).padding(.leading, 14) }
}

/// one row: name (and a note under it) on the left, its control on the right, a hairline between rows
struct FormRow<C: View>: View {
    let title: String, note: String?, control: C
    @Environment(\.highlight) var highlight
    init(_ t: String, _ n: String? = nil, @ViewBuilder _ c: () -> C) { title = t; note = n; control = c() }
    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13))
                    if let n = note {
                        Text(n).font(.system(size: 11)).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 12)
                control
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .frame(minHeight: 40)
            .background(Color.accentColor.opacity(highlight == title ? 0.18 : 0).animation(.easeOut(duration: 0.4)))
            RowLine()
        }
        .id(title)
    }
}

/// a paragraph on a group panel
struct Prose: View {
    let text: String
    init(_ t: String) { text = t }
    var body: some View {
        VStack(spacing: 0) {
            Text(text).font(.system(size: 13)).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14).padding(.vertical, 11)
            RowLine()
        }
    }
}

struct Heading: View {
    let text: String
    init(_ t: String) { text = t }
    var body: some View { Text(text).font(.system(size: 13, weight: .semibold)) }
}

/// a scrolling column of groups (the shell draws the tab title above it)
struct Page<C: View>: View {
    let content: C
    init(@ViewBuilder _ c: () -> C) { content = c() }
    @Environment(\.highlight) var highlight
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 22) { content }
                    .padding(.horizontal, 24).padding(.top, 10).padding(.bottom, 24)
            }
            .onAppear {   // opened from search: bring the setting into view
                guard let h = highlight else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { withAnimation { proxy.scrollTo(h, anchor: .center) } }
            }
            .onChange(of: highlight) { h in if let h = h { withAnimation { proxy.scrollTo(h, anchor: .center) } } }
        }
    }
}

/// the live sketch as one small strip on top of the page
struct InlinePreview: View {
    @ObservedObject var m: Store
    let caption: String
    var body: some View {
        HStack(spacing: 14) {
            LayoutMock(c: m.s.config).frame(width: 128, height: 84)
            Text(caption).font(.system(size: 11)).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.035)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.07)))
    }
}

struct Choice: View {
    let selection: Binding<String>
    let options: [(String, String)]   // (yabai value, what people see)
    init(_ s: Binding<String>, _ o: [(String, String)]) { selection = s; options = o }
    var body: some View {
        Picker("", selection: selection) { ForEach(options, id: \.0) { Text($0.1).tag($0.0) } }
            .labelsHidden().pickerStyle(.menu).fixedSize()
    }
}

struct Switch: View {
    let on: Binding<Bool>
    init(_ b: Binding<Bool>) { on = b }
    var body: some View { Toggle("", isOn: on).labelsHidden().toggleStyle(.switch).controlSize(.small) }
}

struct NumberSlider: View {
    let value: Binding<Double>, range: ClosedRange<Double>, step: Double, text: (Double) -> String
    var body: some View {
        HStack(spacing: 10) {
            Slider(value: Binding(get: { value.wrappedValue }, set: { value.wrappedValue = ($0 / step).rounded() * step }), in: range)
                .controlSize(.small).frame(width: 150)
            Text(text(value.wrappedValue)).font(.system(size: 12)).monospacedDigit().foregroundColor(.secondary)
                .frame(width: 44, alignment: .trailing)
        }
    }
}

func ints(_ b: Binding<Int>) -> Binding<Double> { Binding(get: { Double(b.wrappedValue) }, set: { b.wrappedValue = Int($0.rounded()) }) }
func pixels(_ b: Binding<Int>, _ max: Double = 40) -> NumberSlider { NumberSlider(value: ints(b), range: 0...max, step: 1) { "\(Int($0)) px" } }
func percent(_ b: Binding<Double>, _ min: Double = 0) -> NumberSlider { NumberSlider(value: b, range: min...1, step: 0.05) { "\(Int(($0 * 100).rounded()))%" } }
func seconds(_ b: Binding<Double>) -> NumberSlider { NumberSlider(value: b, range: 0...1, step: 0.05) { $0 == 0 ? "Off" : String(format: "%.2f s", $0) } }
func onOff(_ b: Binding<String>) -> Binding<Bool> { Binding(get: { b.wrappedValue == "on" }, set: { b.wrappedValue = $0 ? "on" : "off" }) }

struct ExtrasNote: View {
    @ObservedObject var m: Store
    var body: some View {
        if !m.extras.loaded {
            Label("These need extras, which are off. See Extras in the sidebar.", systemImage: "puzzlepiece.extension")
                .font(.system(size: 11)).foregroundColor(.secondary)
        }
    }
}

// MARK: the layout sketch

/// A drawn screen showing how the current settings arrange three windows: gaps, padding, bar room, split, opacity.
/// Sizes are exaggerated a little so small gaps still show.
struct LayoutMock: View {
    let c: Config
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height, k = w / 700
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 6).fill(LinearGradient(colors: [Color(red: 0.42, green: 0.5, blue: 0.95), Color(red: 0.3, green: 0.2, blue: 0.6)],
                                                                      startPoint: .top, endPoint: .bottom))
                Rectangle().fill(Color.white.opacity(0.25 + 0.55 * c.menubarOpacity)).frame(height: 7)
                ForEach(Array(frames(w: w, h: h, k: k).enumerated()), id: \.offset) { i, r in
                    window(focused: i == 0)
                        .frame(width: r.width, height: r.height)
                        .offset(x: r.minX, y: r.minY)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .aspectRatio(16 / 10, contentMode: .fit)
        .animation(.easeOut(duration: 0.2), value: c)
        .accessibilityLabel("Sketch of the window layout")
    }

    func window(focused: Bool) -> some View {
        let fade = c.opacity && !focused ? c.normalOpacity : 1
        return VStack(spacing: 0) {
            HStack(spacing: 2) { ForEach(0..<3) { _ in Circle().fill(Color.black.opacity(0.2)).frame(width: 3, height: 3) } ; Spacer() }
                .padding(.horizontal, 3).frame(height: 7).background(Color(white: 0.9))
            Color(white: 0.98)
        }
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(focused ? Color.accentColor : Color.black.opacity(0.1), lineWidth: focused ? 1.5 : 0.5))
        .shadow(color: .black.opacity(c.shadow == "off" ? 0 : 0.25), radius: 2, y: 1)
        .opacity(fade)
    }

    func frames(w: CGFloat, h: CGFloat, k: CGFloat) -> [CGRect] {
        let bar = c.externalBar == "off" ? 0 : CGFloat(c.barTop) * k * 2
        let barB = c.externalBar == "off" ? 0 : CGFloat(c.barBottom) * k * 2
        let area = CGRect(x: CGFloat(c.left) * k * 2, y: 7 + bar + CGFloat(c.top) * k * 2,
                          width: w - CGFloat(c.left + c.right) * k * 2,
                          height: h - 7 - bar - barB - CGFloat(c.top + c.bottom) * k * 2)
        let gap = CGFloat(c.gap) * k * 2
        switch c.layout {
        case "float":
            return [CGRect(x: w * 0.22, y: h * 0.3, width: w * 0.5, height: h * 0.55),
                    CGRect(x: w * 0.08, y: h * 0.18, width: w * 0.42, height: h * 0.45),
                    CGRect(x: w * 0.5, y: h * 0.14, width: w * 0.42, height: h * 0.5)].reversed()
        case "stack":
            return [area, area.offsetBy(dx: 0, dy: 0)]
        default:
            let r = CGFloat(c.splitRatio)
            let sideBySide = c.splitType == "vertical" || (c.splitType == "auto" && area.width >= area.height)
            let first = c.windowPlacement == "first_child"
            func split(_ a: CGRect, _ vertical: Bool, _ ratio: CGFloat) -> (CGRect, CGRect) {
                if vertical {
                    let lw = (a.width - gap) * ratio
                    return (CGRect(x: a.minX, y: a.minY, width: lw, height: a.height),
                            CGRect(x: a.minX + lw + gap, y: a.minY, width: a.width - lw - gap, height: a.height))
                }
                let th = (a.height - gap) * ratio
                return (CGRect(x: a.minX, y: a.minY, width: a.width, height: th),
                        CGRect(x: a.minX, y: a.minY + th + gap, width: a.width, height: a.height - th - gap))
            }
            let (a, b) = split(area, sideBySide, first ? 1 - r : r)
            let (old, new) = first ? (b, a) : (a, b)
            let ratio2 = c.autoBalance == "off" ? r : 0.5
            let (b1, b2) = split(new, !sideBySide, ratio2)
            return [old, b1, b2]
        }
    }
}

