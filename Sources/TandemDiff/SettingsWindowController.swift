import AppKit
import Observation
import SwiftUI

enum SettingsTab: String, CaseIterable, Sendable {
    case general
    case about

    var title: String {
        switch self {
        case .general: L("General", "通用")
        case .about: L("About", "关于")
        }
    }

    var symbolName: String {
        switch self {
        case .general: "gearshape"
        case .about: "info.circle"
        }
    }

    var toolbarIdentifier: NSToolbarItem.Identifier {
        NSToolbarItem.Identifier("TandemDiffSettingsTab.\(rawValue)")
    }

    init?(toolbarIdentifier: NSToolbarItem.Identifier) {
        guard let match = Self.allCases.first(where: { $0.toolbarIdentifier == toolbarIdentifier }) else {
            return nil
        }
        self = match
    }
}

@MainActor
@Observable
private final class SettingsTabSelection {
    var selectedTab: SettingsTab = .general
}

private struct SettingsWindowRootView: View {
    let tabSelection: SettingsTabSelection
    let updateChecker: UpdateChecker
    let updatePreferences: UpdatePreferences
    let onAppearanceChange: (AppAppearance) -> Void

    @AppStorage("appAppearance") private var appearance = AppAppearance.system

    var body: some View {
        let localization = AppLocalization.shared
        Group {
            switch tabSelection.selectedTab {
            case .general:
                GeneralSettingsPane()
            case .about:
                AboutPane(updateChecker: updateChecker, updatePreferences: updatePreferences)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.locale, localization.language.locale)
        .preferredColorScheme(appearance.colorScheme)
        .tint(TandemDiffStyle.accent)
        .onAppear { onAppearanceChange(appearance) }
        .onChange(of: appearance) { _, newValue in onAppearanceChange(newValue) }
    }
}

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate, NSToolbarDelegate {
    private static let toolbarIdentifier = NSToolbar.Identifier("TandemDiffSettingsToolbar")
    private static let autosaveName = NSWindow.FrameAutosaveName("TandemDiffSettingsWindow")
    private static let minimumContentSize = NSSize(width: 620, height: 560)
    private static let initialContentSize = NSSize(width: 680, height: 640)
    private static let tabIdentifiers = SettingsTab.allCases.map(\.toolbarIdentifier)

    private let updateChecker: UpdateChecker
    private let updatePreferences: UpdatePreferences
    private let tabSelection = SettingsTabSelection()

    private(set) var window: NSWindow?

    var selectedTab: SettingsTab {
        get { tabSelection.selectedTab }
        set {
            tabSelection.selectedTab = newValue
            syncToolbarSelection()
        }
    }

    init(updateChecker: UpdateChecker, updatePreferences: UpdatePreferences) {
        self.updateChecker = updateChecker
        self.updatePreferences = updatePreferences
        super.init()
        observeLocalization()
    }

    func show(tab: SettingsTab = .general) {
        let targetWindow = ensureWindow()
        selectedTab = tab
        targetWindow.title = Self.windowTitle
        targetWindow.appearance = Self.savedAppearance().nsAppearance
        NSApp.activate()
        targetWindow.makeKeyAndOrderFront(nil)
        targetWindow.orderFrontRegardless()
    }

    func showAboutAndCheckForUpdates() {
        show(tab: .about)
        Task { @MainActor [weak updateChecker] in
            await updateChecker?.checkNow()
        }
    }

    func windowWillClose(_ notification: Notification) {
        window?.makeFirstResponder(nil)
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { Self.tabIdentifiers }
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { Self.tabIdentifiers }
    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { Self.tabIdentifiers }

    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        guard let tab = SettingsTab(toolbarIdentifier: itemIdentifier) else { return nil }
        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        configureToolbarItem(item, for: tab)
        item.target = self
        item.action = #selector(handleToolbarTabSelection(_:))
        return item
    }

    @objc private func handleToolbarTabSelection(_ sender: NSToolbarItem) {
        guard let targetTab = SettingsTab(toolbarIdentifier: sender.itemIdentifier) else { return }
        selectedTab = targetTab
    }

    private func ensureWindow() -> NSWindow {
        if let existing = window { return existing }

        let newWindow = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.initialContentSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        newWindow.title = Self.windowTitle
        newWindow.appearance = Self.savedAppearance().nsAppearance
        newWindow.isReleasedWhenClosed = false
        newWindow.contentViewController = NSHostingController(
            rootView: SettingsWindowRootView(
                tabSelection: tabSelection,
                updateChecker: updateChecker,
                updatePreferences: updatePreferences,
                onAppearanceChange: { [weak self] appearance in
                    self?.window?.appearance = appearance.nsAppearance
                }
            )
        )
        newWindow.delegate = self

        let toolbar = NSToolbar(identifier: Self.toolbarIdentifier)
        toolbar.delegate = self
        toolbar.displayMode = .iconAndLabel
        toolbar.allowsUserCustomization = false
        toolbar.autosavesConfiguration = false
        toolbar.selectedItemIdentifier = selectedTab.toolbarIdentifier
        newWindow.toolbar = toolbar
        newWindow.toolbarStyle = .preference

        newWindow.contentMinSize = Self.minimumContentSize
        newWindow.setContentSize(Self.initialContentSize)
        newWindow.center()
        newWindow.setFrameAutosaveName(Self.autosaveName)
        enforceMinimumContentSize(on: newWindow)

        self.window = newWindow
        return newWindow
    }

    private func syncToolbarSelection() {
        let identifier = tabSelection.selectedTab.toolbarIdentifier
        if window?.toolbar?.selectedItemIdentifier != identifier {
            window?.toolbar?.selectedItemIdentifier = identifier
        }
    }

    private func enforceMinimumContentSize(on targetWindow: NSWindow) {
        let size = targetWindow.contentRect(forFrameRect: targetWindow.frame).size
        let clamped = NSSize(
            width: max(size.width, Self.minimumContentSize.width),
            height: max(size.height, Self.minimumContentSize.height)
        )
        if clamped != size { targetWindow.setContentSize(clamped) }
    }

    private func configureToolbarItem(_ item: NSToolbarItem, for tab: SettingsTab) {
        let label = tab.title
        item.label = label
        item.paletteLabel = label
        item.image = NSImage(systemSymbolName: tab.symbolName, accessibilityDescription: label)
    }

    private func updateLocalization() {
        window?.title = Self.windowTitle
        for item in window?.toolbar?.items ?? [] {
            if let tab = SettingsTab(toolbarIdentifier: item.itemIdentifier) {
                configureToolbarItem(item, for: tab)
            }
        }
    }

    private func observeLocalization() {
        withObservationTracking {
            _ = AppLocalization.shared.language
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.updateLocalization()
                self.observeLocalization()
            }
        }
    }

    private static var windowTitle: String {
        L("TandemDiff Settings", "TandemDiff 设置")
    }

    private static func savedAppearance() -> AppAppearance {
        UserDefaults.standard.string(forKey: "appAppearance").flatMap(AppAppearance.init(rawValue:)) ?? .system
    }
}
