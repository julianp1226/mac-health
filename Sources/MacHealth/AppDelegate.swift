import AppKit
import Combine
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let model = HealthModel()
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var subscriptions = Set<AnyCancellable>()
    private var snapshotWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let arguments = CommandLine.arguments
        if let flag = arguments.firstIndex(of: "--snapshot"), arguments.count > flag + 1 {
            renderSnapshot(to: arguments[flag + 1], dark: arguments.contains("--dark"))
            return
        }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(togglePopover(_:))
        statusItem = item
        updateIcon(for: .good)

        popover.behavior = .transient
        popover.delegate = self
        let hosting = NSHostingController(rootView: DashboardView(model: model))
        // A popover sized by its SwiftUI content resizes after opening and grows past the top of the screen.
        hosting.sizingOptions = []
        popover.contentViewController = hosting
        popover.contentSize = Layout.popoverSize

        model.$issues
            .receive(on: RunLoop.main)
            .sink { [weak self] issues in self?.updateIcon(for: issues.map(\.level).max() ?? .good) }
            .store(in: &subscriptions)
        model.start()

        if arguments.contains("--open") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.togglePopover(nil) }
        }
    }

    private func updateIcon(for level: Level) {
        let symbol: String
        let description: String
        switch level {
        case .bad:
            symbol = "exclamationmark.triangle.fill"
            description = "Mac Health: needs attention"
        case .warn:
            symbol = "exclamationmark.triangle"
            description = "Mac Health: worth a look"
        default:
            symbol = "waveform.path.ecg"
            description = "Mac Health: healthy"
        }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: description)
        image?.isTemplate = true
        statusItem?.button?.image = image
        statusItem?.button?.toolTip = description
    }

    @objc private func togglePopover(_ sender: Any?) {
        guard let button = statusItem?.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            model.setVisible(true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    func popoverDidClose(_ notification: Notification) {
        model.setVisible(false)
    }

    private func renderSnapshot(to path: String, dark: Bool) {
        NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        Layout.useGlass = false
        Layout.expandFindings = CommandLine.arguments.contains("--detail")
        let dashboard = VStack(spacing: 0) {
            DashboardContent(model: model).padding(12)
            FooterView(model: model)
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
        }
        .frame(width: 380)
        .background(Color(nsColor: .windowBackgroundColor))

        let hosting = NSHostingView(rootView: dashboard)
        let window = NSWindow(contentRect: NSRect(x: 40, y: 40, width: 380, height: 900),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = hosting
        window.orderFrontRegardless()
        snapshotWindow = window

        model.start()
        model.setVisible(true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
            window.setContentSize(hosting.fittingSize)
            hosting.layoutSubtreeIfNeeded()
            guard let bitmap = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { exit(1) }
            hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
            let png = bitmap.representation(using: .png, properties: [:])
            do {
                try png?.write(to: URL(fileURLWithPath: path))
                exit(0)
            } catch {
                exit(1)
            }
        }
    }
}
