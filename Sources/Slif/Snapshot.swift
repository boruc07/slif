// Developer tool: `Slif --snapshot <folder>` saves pictures of the windows, to check the design.
import SwiftUI
import SlifCore

@MainActor
enum Snapshot {
    static func write(to folder: String) {
        NSApplication.shared.setActivationPolicy(.accessory)
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)

        let window = SettingsWindow.make(Settings(readKey: false))
        let tabs = window.contentViewController as! NSTabViewController
        window.orderFrontRegardless()
        for (index, name) in ["general", "prompt", "ai"].enumerated() {
            tabs.selectedTabViewItemIndex = index
            save(window.contentView!.superview ?? window.contentView!, to: "\(folder)/\(name).png")
        }
        window.orderOut(nil)

        let guide = NSHostingView(rootView: GuideView(settings: Settings(readKey: false), done: {})
            .background(Color(nsColor: .windowBackgroundColor)))
        guide.frame.size = guide.fittingSize
        save(guide, to: "\(folder)/guide.png")

        loading(to: folder)
        let typed = PanelModel()
        typed.reset(scope: "Whole message")
        typed.instruction = "Friendlier"
        let menu = NSHostingView(rootView: PanelView(model: typed, choose: { _ in }))
        menu.appearance = NSAppearance(named: .aqua)
        menu.frame.size = menu.fittingSize
        save(menu, to: "\(folder)/panel-instruction.png")
        let bar = NSImageView(image: MenuIcon.loop())
        bar.frame.size = NSSize(width: 24, height: 16)
        bar.appearance = NSAppearance(named: .aqua)
        save(bar, to: "\(folder)/menubar.png")

        // One type's page, in memory only.
        let types = NSHostingView(rootView: PromptTab(settings: Settings(readKey: false), page: .mode("fix"))
            .frame(width: 740, height: 700).background(Color(nsColor: .windowBackgroundColor)))
        types.frame.size = NSSize(width: 740, height: 700)
        save(types, to: "\(folder)/type.png")
        for (name, appearance) in [("panel", NSAppearance.Name.aqua), ("panel-dark", .darkAqua)] {
            let model = PanelModel()
            model.reset(scope: "Whole message")
            let light = appearance == .aqua
            let view = NSHostingView(rootView: PanelView(model: model, choose: { _ in })
                .background(Color(white: light ? 0.93 : 0.16)))
            view.appearance = NSAppearance(named: appearance)
            view.frame.size = view.fittingSize
            save(view, to: "\(folder)/\(name).png")
        }
        for (name, appearance) in [("labels", NSAppearance.Name.aqua), ("labels-dark", .darkAqua)] {
            let labels = HStack(spacing: 0) {
                LabelView(state: .working(.fix))
                LabelView(state: .done(.fix, "3 fixes"))
                LabelView(state: .done(.flow, "Already good"))
                LabelView(state: .message("Select some text first", button: nil, action: {}))
            }
            .padding(6)
            .background(appearance == .aqua ? Color.white : Color(white: 0.12))
            let view = NSHostingView(rootView: labels)
            view.appearance = NSAppearance(named: appearance)
            view.frame.size = view.fittingSize
            save(view, to: "\(folder)/\(name).png")
        }
    }

    /// Frozen moments of each loading animation.
    private static func loading(to folder: String) {
        let rows = VStack(alignment: .leading, spacing: 0) {
            ForEach(Array([LoadingStyle.loops, .squiggle, .wave].enumerated()), id: \.offset) { _, style in
                HStack(spacing: 0) {
                    ForEach([0.12, 0.3, 0.5, 0.75, 0.93], id: \.self) { part in
                        LabelView(state: .working(.fix), started: Date().addingTimeInterval(-part * style.cycle), style: style)
                    }
                }
            }
        }
        .padding(6)
        .background(Color.white)
        let view = NSHostingView(rootView: rows)
        view.appearance = NSAppearance(named: .aqua)
        view.frame.size = view.fittingSize
        save(view, to: "\(folder)/loading.png")
    }

    private static func save(_ view: NSView, to path: String) {
        view.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        guard let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: image)
        try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
