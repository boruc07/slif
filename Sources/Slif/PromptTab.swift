// The types editor: your habits, each type of edit (built-in and your own), and a box to try them.
import SwiftUI
import SlifCore

enum TypesPage: Hashable { case style, mode(String), rules }

struct PromptTab: View {
    @ObservedObject var settings: Settings
    @State var page = TypesPage.style
    @State private var tryID = "fix"
    @State private var sample = "i think its ready but we should of tested it first"
    @State private var result = ""
    @State private var running = false
    @State private var showingFull = false
    @State private var confirmingDelete = false

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 184)
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                content.frame(maxHeight: .infinity, alignment: .top)
                Divider()
                tryIt
            }
            .padding(18)
        }
        .onChange(of: page) { if case .mode(let id) = page { tryID = id }; result = "" }
        .sheet(isPresented: $showingFull) { FullPrompt(settings: settings, id: tryID) }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            row(.style) { Image(systemName: "person.crop.circle").frame(width: 16); Text("Your style") }
            section("Types")
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(settings.prompts.modes) { mode in
                        row(.mode(mode.id)) {
                            Glyph(kind: mode.glyph, size: 15).foregroundStyle(mode.color).frame(width: 16)
                            Text(mode.name).lineLimit(1)
                            Spacer(minLength: 4)
                            if mode.inMenu {
                                Image(systemName: "menubar.rectangle").font(.caption).foregroundStyle(.secondary)
                                    .help("Shown in the quick menu")
                            }
                        }
                    }
                    Button {
                        page = .mode(settings.prompts.add(id: UUID().uuidString).id)
                    } label: {
                        Label("New type", systemImage: "plus").padding(.horizontal, 8).padding(.vertical, 6)
                    }
                    .buttonStyle(.plain).foregroundStyle(Color.accentColor)
                }
            }
            section("Advanced")
            row(.rules) { Image(systemName: "list.bullet").frame(width: 16); Text("Shared rules") }
            Button("Show full prompt") { showingFull = true }
                .buttonStyle(.link).font(.callout).padding(.leading, 8).padding(.top, 8)
        }
        .padding(10)
    }

    private func section(_ title: String) -> some View {
        Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            .padding(EdgeInsets(top: 12, leading: 8, bottom: 2, trailing: 0))
    }

    private func row(_ target: TypesPage, @ViewBuilder _ label: () -> some View) -> some View {
        Button { page = target } label: {
            HStack(spacing: 8) { label() }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background(page == target ? Color.primary.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Pages

    @ViewBuilder private var content: some View {
        switch page {
        case .style: style
        case .rules: rules
        case .mode(let id):
            if let mode = settings.prompts.mode(id) { modePage(mode).id(id) }
        }
    }

    private func title(_ text: String, _ explanation: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(text).font(.title3.weight(.semibold))
            Text(explanation).font(.callout).foregroundStyle(.secondary)
        }
    }

    private var style: some View {
        VStack(alignment: .leading, spacing: 12) {
            title("Your style", "Habits every type should respect")
            ForEach(Habit.allCases, id: \.self) { habit in
                Toggle(isOn: Binding(
                    get: { settings.prompts.habits.contains(habit) },
                    set: { on in
                        if on { settings.prompts.habits.insert(habit) } else { settings.prompts.habits.remove(habit) }
                    })) {
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(habit.title)
                            Text(habit.explanation).font(.callout).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                }
                .toggleStyle(.switch)
            }
        }
    }

    private var rules: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                title("Shared rules", "Sent with every type. Most people never need to edit these")
                Spacer()
                if settings.prompts.rules != Prompts.standard.rules {
                    Button("Reset to default") { settings.prompts.rules = Prompts.standard.rules }
                }
            }
            editor($settings.prompts.rules)
        }
    }

    private func field(_ mode: Mode, _ path: WritableKeyPath<Mode, String>) -> Binding<String> {
        Binding(get: { settings.prompts.mode(mode.id)?[keyPath: path] ?? "" },
                set: { value in
                    guard var changed = settings.prompts.mode(mode.id) else { return }
                    changed[keyPath: path] = value
                    settings.prompts.update(changed)
                })
    }

    private func modePage(_ mode: Mode) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                TextField("Name", text: field(mode, \.name)).font(.title3.weight(.semibold)).textFieldStyle(.roundedBorder)
                if mode.isBuiltIn {
                    Button("Reset") { settings.prompts.reset(mode.id) }
                        .help("Back to the default name, colour and instructions")
                } else {
                    Button("Delete") { confirmingDelete = true }
                }
            }
            TextField("Short description for the menu", text: field(mode, \.summary)).textFieldStyle(.roundedBorder)

            HStack(spacing: 9) {
                Text("Colour").frame(width: 62, alignment: .leading)
                ForEach(Mode.Tint.allCases, id: \.self) { tint in
                    Button {
                        var changed = mode
                        changed.tint = tint
                        settings.prompts.update(changed)
                    } label: {
                        Circle().fill(tint.color).frame(width: 18, height: 18)
                            .padding(3)
                            .overlay(Circle().strokeBorder(.primary.opacity(mode.tint == tint ? 0.8 : 0), lineWidth: 1.5))
                    }
                    .buttonStyle(.plain)
                    .help(tint.title)
                }
            }
            HStack(spacing: 8) {
                Text("Shortcut").frame(width: 62, alignment: .leading)
                if let shortcut = mode.shortcut { Text(shortcut.display) } else { Text("None").foregroundStyle(.secondary) }
                Button("Change in General") { settings.showGeneral?() }.buttonStyle(.link)
            }
            Toggle(isOn: Binding(get: { mode.inMenu }, set: { settings.prompts.setInMenu(mode.id, $0) })) {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Show in quick menu")
                        Text(settings.prompts.menuProblem(mode.id)
                             ?? "\(settings.prompts.menuModes.count) of \(Prompts.menuLimit) places used")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            }
            .toggleStyle(.switch)
            .disabled(settings.prompts.menuProblem(mode.id) != nil)

            Text("Instructions")
            editor(field(mode, \.instructions))
                .overlay(alignment: .topLeading) {
                    if mode.instructions.isEmpty {
                        Text("What should this type do? For example: translate to English and keep my tone")
                            .foregroundStyle(.tertiary).padding(EdgeInsets(top: 8, leading: 14, bottom: 0, trailing: 14))
                            .allowsHitTesting(false)
                    }
                }
        }
        .confirmationDialog("Delete “\(mode.name)”?", isPresented: $confirmingDelete) {
            Button("Delete", role: .destructive) {
                page = .style
                tryID = "fix"
                settings.prompts.remove(mode.id)
            }
        }
    }

    private func editor(_ text: Binding<String>) -> some View {
        TextEditor(text: text)
            .font(.system(size: 13))
            .lineSpacing(3)
            .scrollContentBackground(.hidden)
            .padding(8)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.primary.opacity(0.12)))
    }

    // MARK: Try it

    private var tryIt: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("Try it").font(.headline)
                Picker("", selection: $tryID) {
                    ForEach(settings.prompts.modes) { Text($0.name).tag($0.id) }
                }
                .labelsHidden().fixedSize()
                Spacer()
                Button(running ? "Working…" : "Run") { run() }
                    .disabled(running || sample.isEmpty || settings.apiKey.isEmpty)
            }
            TextField("Sample text", text: $sample, axis: .vertical).lineLimit(2).textFieldStyle(.roundedBorder)
            ScrollView {
                Text(result.isEmpty ? (settings.apiKey.isEmpty ? "Add your API key under AI to try this" : "The result appears here") : result)
                    .foregroundStyle(result.isEmpty ? .secondary : .primary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 40)
        }
    }

    private func run() {
        guard let mode = settings.prompts.mode(tryID) else { return }
        running = true
        result = ""
        Task {
            defer { running = false }
            do {
                let job = try Job(text: sample, requested: mode, prompts: settings.prompts)
                let claude = settings.claude
                let outcome = try await job.perform(ask: { try await claude.edit(system: $0, message: job.message) })
                result = outcome?.edited.plain ?? "Already good, nothing to change"
            } catch { result = error.localizedDescription }
        }
    }
}

private struct FullPrompt: View {
    @ObservedObject var settings: Settings
    @State var id: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("What the AI is told").font(.headline)
                Spacer()
                Picker("", selection: $id) {
                    ForEach(settings.prompts.modes) { Text($0.name).tag($0.id) }
                }
                .labelsHidden().fixedSize()
            }
            ScrollView {
                Text(settings.prompts.system(for: settings.prompts.mode(id) ?? .fix, protected: false))
                    .font(.system(size: 12)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack { Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.defaultAction) }
        }
        .padding(18)
        .frame(width: 520, height: 460)
    }
}
