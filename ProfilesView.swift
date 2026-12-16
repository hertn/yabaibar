// Profiles tab: built-in and own profiles, use one, save the current settings as one, share as .yabaibar files.
import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ProfilesPane: View {
    @ObservedObject var m: Store
    @State var picked: UUID?    // the own profile shown in the dropdown

    var chosen: Profile? { m.s.profiles.first { $0.id == (picked ?? m.s.profile) } ?? m.s.profiles.first }

    var body: some View {
        VStack(spacing: 0) {
            Page {
                Text("A profile holds your window settings, shortcuts and rules. Save your own or share them as files.")
                    .font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                Group_("Built in") { ForEach(Profile.builtIn) { row($0) } }
                Group_("Yours") {
                    if m.s.profiles.isEmpty {
                        Prose("None yet. Set things up, then save them as a profile.")
                    }
                    if let p = chosen { yours(p) }
                }
            }
            Divider()
            HStack {
                Button { saveCurrent() } label: { Label("Save Current Settings as Profile…", systemImage: "plus") }
                Spacer()
                Button("Import…") { importFile() }
            }
            .padding(.horizontal, 20).padding(.vertical, 10)
        }
    }

    /// what's in an own profile, in words
    func info(_ p: Profile) -> String {
        let layout = ["bsp": "Tiled", "stack": "Stacked", "float": "Floating"][p.config.layout] ?? p.config.layout
        let gaps = p.config.gap == 0 && p.config.top + p.config.bottom + p.config.left + p.config.right == 0 ? "no gaps" : "\(p.config.gap) px gaps"
        let named = p.spaces.filter { !$0.label.isEmpty || !$0.layout.isEmpty || $0.gap >= 0 }.count
        return (p.note.isEmpty ? "" : p.note + "\n") + "\(layout), \(gaps). " + summary(p)
            + (named > 0 ? ", settings for \(named) space\(named == 1 ? "" : "s")" : "") + "."
    }

    func summary(_ p: Profile) -> String {
        let n = p.hotkeys.count, r = p.rules.count
        return "\(n) shortcut\(n == 1 ? "" : "s")" + (r > 0 ? ", \(r) rule\(r == 1 ? "" : "s")" : "")
    }

    func row(_ p: Profile) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                LayoutMock(c: p.config).frame(width: 76)
                VStack(alignment: .leading, spacing: 3) {
                    Text(p.name)
                    Text(p.note.isEmpty ? summary(p) : p.note + " " + summary(p) + ".")
                        .font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
                status(p)
                actions(p)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            Divider().padding(.leading, 12)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(p.name)
    }

    /// own profiles: one dropdown, then the chosen one's picture, note, Use and actions
    func yours(_ p: Profile) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Picker("", selection: Binding(get: { p.id }, set: { picked = $0 })) {
                    ForEach(m.s.profiles) { Text($0.name + (m.s.profile == $0.id ? "  (in use)" : "")).tag($0.id) }
                }
                .labelsHidden().frame(width: 260)
                Spacer(minLength: 12)
                status(p)
                actions(p)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            Divider().padding(.leading, 12)
            VStack(alignment: .leading, spacing: 4) {
                Text(m.s.profile != p.id ? "Not loaded." : p.matches(m.s) ? "Loaded now." : "Loaded now, with changes you haven't saved to it.")
                    .font(.callout)
                Text(info(p)).font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12).padding(.vertical, 8)
        }
    }

    @ViewBuilder func status(_ p: Profile) -> some View {
        let current = m.s.profile == p.id
                if current && p.matches(m.s) {
                    Label("In use", systemImage: "checkmark").foregroundColor(.secondary)
                } else {
                    VStack(alignment: .trailing, spacing: 2) {
                        Button("Use") { use(p) }
                        if current { Text("In use, changed").font(.caption).foregroundColor(.secondary) }
                    }
                }
    }

    func actions(_ p: Profile) -> some View {
                Menu {
                    if !p.isBuiltIn {
                        Button("Update with Current Settings") { update(p) }
                        Button("Rename…") { rename(p) }
                    }
                    Button("Duplicate") { duplicate(p) }
                    Divider()
                    Button("Export…") { export(p) }
                    Button("Share…") { share(p) }
                    if !p.isBuiltIn {
                        Divider()
                        Button("Delete…") { delete(p) }
                    }
                } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .help("More")
    }

    // MARK: actions

    func use(_ p: Profile) {
        let saved = (Profile.builtIn + m.s.profiles).contains { $0.matches(m.s) }
        if !saved {
            let a = NSAlert()
            a.messageText = "Your current settings aren't saved in a profile"
            a.informativeText = "Switching to “\(p.name)” replaces them."
            a.addButton(withTitle: "Save First…"); a.addButton(withTitle: "Switch Anyway"); a.addButton(withTitle: "Cancel")
            switch a.runModal() {
            case .alertFirstButtonReturn: guard saveCurrent() else { return }
            case .alertSecondButtonReturn: break
            default: return
            }
        }
        var s = m.s; p.apply(to: &s); m.s = s
    }

    @discardableResult
    func saveCurrent() -> Bool {
        guard let name = ask("Save Current Settings as Profile", "Name", unique("My Profile")) else { return false }
        var s = m.s
        let p = Profile(name: unique(name), from: s)
        s.profiles.append(p); s.profile = p.id
        m.s = s; picked = p.id
        return true
    }

    func update(_ p: Profile) {
        var s = m.s
        guard let i = s.profiles.firstIndex(where: { $0.id == p.id }) else { return }
        s.profiles[i] = Profile(id: p.id, name: p.name, note: p.note, from: s); s.profile = p.id
        m.s = s
    }

    func rename(_ p: Profile) {
        guard let name = ask("Rename Profile", "Name", p.name), name != p.name,
              let i = m.s.profiles.firstIndex(where: { $0.id == p.id }) else { return }
        m.s.profiles[i].name = unique(name)
    }

    func duplicate(_ p: Profile) {
        var c = p; c.id = UUID(); c.name = unique(p.name + " Copy")
        m.s.profiles.append(c); picked = c.id
    }

    func delete(_ p: Profile) {
        let a = NSAlert()
        a.messageText = "Delete “\(p.name)”?"
        a.informativeText = "Your current settings stay as they are."
        a.addButton(withTitle: "Delete"); a.addButton(withTitle: "Cancel")
        a.buttons[0].hasDestructiveAction = true
        guard a.runModal() == .alertFirstButtonReturn else { return }
        m.s.profiles.removeAll { $0.id == p.id }; picked = nil
    }

    static let fileType = UTType(filenameExtension: Profile.fileExtension) ?? .json

    func export(_ p: Profile) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(p.name).\(Profile.fileExtension)"
        panel.allowedContentTypes = [ProfilesPane.fileType]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try p.fileData().write(to: url, options: .atomic) } catch { tell("Couldn't save the profile", error.localizedDescription) }
    }

    func share(_ p: Profile) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(p.name.replacingOccurrences(of: "/", with: "-")).\(Profile.fileExtension)")
        do { try p.fileData().write(to: url, options: .atomic) } catch { tell("Couldn't share the profile", error.localizedDescription); return }
        guard let view = NSApp.keyWindow?.contentView, let window = view.window else { return }
        let at = view.convert(window.mouseLocationOutsideOfEventStream, from: nil)
        NSSharingServicePicker(items: [url]).show(relativeTo: NSRect(origin: at, size: CGSize(width: 1, height: 1)), of: view, preferredEdge: .minY)
    }

    func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [ProfilesPane.fileType]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        tell("Import Profile", m.importProfile(url))
    }

    // MARK: helpers

    /// the name, or the name with " 2", " 3"… so no two profiles share one
    func unique(_ name: String) -> String {
        let taken = Set((Profile.builtIn + m.s.profiles).map { $0.name.lowercased() })
        let base = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "My Profile" : name.trimmingCharacters(in: .whitespacesAndNewlines)
        var n = 1, s = base
        while taken.contains(s.lowercased()) { n += 1; s = "\(base) \(n)" }
        return s
    }

    func ask(_ title: String, _ placeholder: String, _ value: String) -> String? {
        let a = NSAlert()
        a.messageText = title
        a.addButton(withTitle: "Save"); a.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.stringValue = value; field.placeholderString = placeholder
        a.accessoryView = field
        a.window.initialFirstResponder = field
        guard a.runModal() == .alertFirstButtonReturn else { return nil }
        let s = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? nil : String(s.prefix(60))
    }

    func tell(_ title: String, _ text: String) {
        let a = NSAlert(); a.messageText = title; a.informativeText = text; a.runModal()
    }
}
