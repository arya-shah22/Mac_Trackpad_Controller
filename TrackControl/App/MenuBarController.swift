//
//  MenuBarController.swift
//  TrackControl
//

import AppKit
import Foundation

@MainActor
public final class MenuBarController: NSObject {
    private var statusItem: NSStatusItem?
    private weak var coordinator: EngineCoordinator?
    private var onOpenSection: ((SidebarSection) -> Void)?

    public func attach(
        coordinator: EngineCoordinator,
        onOpenSection: @escaping (SidebarSection) -> Void
    ) {
        self.coordinator = coordinator
        self.onOpenSection = onOpenSection
        coordinator.onWindowVisibilityPolicyUpdate = { [weak self] in
            self?.syncMenuBarVisibility()
            self?.updateActivationPolicy()
        }
        syncMenuBarVisibility()
        updateActivationPolicy()
    }

    public func syncMenuBarVisibility() {
        guard let coordinator else { return }
        if coordinator.configuration.globalSettings.showMenuBarIcon {
            if statusItem == nil {
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                item.button?.image = NSImage(systemSymbolName: "rectangle.and.hand.point.up.left.filled", accessibilityDescription: "TrackControl")
                item.button?.toolTip = "TrackControl"
                let menu = NSMenu()
                menu.delegate = self
                item.menu = menu
                statusItem = item
            }
        } else if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
            self.statusItem = nil
        }
    }

    public func updateActivationPolicy() {
        guard let coordinator, let app = NSApp else { return }
        let hasOpenWindow = app.windows.contains { win in
            win.isVisible && win.className != "NSStatusBarWindow" && win.level == .normal
        }
        let shouldShowDock = coordinator.configuration.globalSettings.alwaysShowDockIcon || hasOpenWindow
        coordinator.isLiveUIActive = hasOpenWindow
        let target: NSApplication.ActivationPolicy = shouldShowDock ? .regular : .accessory
        if app.activationPolicy() != target {
            app.setActivationPolicy(target)
        }
    }

    public func openMainWindow(section: SidebarSection = .overview) {
        onOpenSection?(section)
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        if let mainWin = NSApp.windows.first(where: { $0.canBecomeMain }) {
            mainWin.makeKeyAndOrderFront(nil)
        }
    }

    private func rebuildMenu(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let coordinator else { return }

        let statusTitle = "Engine: \(coordinator.engineState.rawValue)"
        let statusItem = NSMenuItem(title: statusTitle, action: nil, keyEquivalent: "")
        statusItem.isEnabled = false
        menu.addItem(statusItem)

        let activeProfTitle = "Profile: \(coordinator.activeProfileResolution.profile?.name ?? "None")"
        let profHeader = NSMenuItem(title: activeProfTitle, action: nil, keyEquivalent: "")
        profHeader.isEnabled = false
        menu.addItem(profHeader)

        menu.addItem(.separator())

        let toggleTitle = coordinator.configuration.globalSettings.isEngineEnabled ? "Disable Gestures" : "Enable Gestures"
        let toggleItem = NSMenuItem(title: toggleTitle, action: #selector(toggleEngine), keyEquivalent: "")
        toggleItem.target = self
        menu.addItem(toggleItem)

        if coordinator.engineState == .running {
            let pauseItem = NSMenuItem(title: "Temporarily Pause", action: #selector(pauseEngine), keyEquivalent: "")
            pauseItem.target = self
            menu.addItem(pauseItem)
        } else if coordinator.engineState == .paused || coordinator.engineState == .emergencyPaused {
            let resumeItem = NSMenuItem(title: "Resume Gestures", action: #selector(resumeEngine), keyEquivalent: "")
            resumeItem.target = self
            menu.addItem(resumeItem)
        }

        // Profile Switcher Submenu
        let profileMenu = NSMenu()
        let autoItem = NSMenuItem(title: "Automatic (By Foreground App)", action: #selector(selectProfile(_:)), keyEquivalent: "")
        autoItem.target = self
        autoItem.representedObject = nil
        autoItem.state = coordinator.configuration.globalSettings.manualProfileOverrideID == nil ? .on : .off
        profileMenu.addItem(autoItem)
        profileMenu.addItem(.separator())

        for profile in coordinator.configuration.profiles where profile.isEnabled {
            let item = NSMenuItem(title: profile.name, action: #selector(selectProfile(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = profile.id
            item.state = coordinator.configuration.globalSettings.manualProfileOverrideID == profile.id ? .on : .off
            profileMenu.addItem(item)
        }

        let switchItem = NSMenuItem(title: "Switch Profile", action: nil, keyEquivalent: "")
        switchItem.submenu = profileMenu
        menu.addItem(switchItem)

        menu.addItem(.separator())

        let openApp = NSMenuItem(title: "Open TrackControl", action: #selector(openOverview), keyEquivalent: "")
        openApp.target = self
        menu.addItem(openApp)

        let openMonitor = NSMenuItem(title: "Open Live Monitor", action: #selector(openLiveMonitor), keyEquivalent: "")
        openMonitor.target = self
        menu.addItem(openMonitor)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit TrackControl", action: #selector(quitSafely), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    @objc private func toggleEngine() {
        guard let coordinator else { return }
        coordinator.setGlobalEngineEnabled(!coordinator.configuration.globalSettings.isEngineEnabled)
    }

    @objc private func pauseEngine() {
        coordinator?.pauseEngine()
    }

    @objc private func resumeEngine() {
        coordinator?.resumeEngine()
    }

    @objc private func selectProfile(_ sender: NSMenuItem) {
        let id = sender.representedObject as? UUID
        coordinator?.mutateConfiguration(recordUndo: false) { $0.globalSettings.manualProfileOverrideID = id }
    }

    @objc private func openOverview() {
        openMainWindow(section: .overview)
    }

    @objc private func openLiveMonitor() {
        openMainWindow(section: .liveMonitor)
    }

    @objc private func quitSafely() {
        coordinator?.stopEngine()
        NSApp.terminate(nil)
    }
}

extension MenuBarController: NSMenuDelegate {
    public func menuNeedsUpdate(_ menu: NSMenu) {
        rebuildMenu(menu)
    }
}

@MainActor
public final class TrackControlAppDelegate: NSObject, NSApplicationDelegate {
    public var coordinator: EngineCoordinator?
    public let menuBarController = MenuBarController()
    private var windowObservers: [NSObjectProtocol] = []

    public func applicationDidFinishLaunching(_ notification: Notification) {
        let nc = NotificationCenter.default
        windowObservers.append(
            nc.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(50))
                    self?.menuBarController.updateActivationPolicy()
                }
            }
        )
        windowObservers.append(
            nc.addObserver(forName: NSWindow.didBecomeMainNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.menuBarController.updateActivationPolicy()
                }
            }
        )
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Closing the main window keeps the gesture engine running in the menu bar
        false
    }

    public func applicationWillTerminate(_ notification: Notification) {
        coordinator?.stopEngine()
    }
}
