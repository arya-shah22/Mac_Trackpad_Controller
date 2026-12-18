//
//  TrackControlApp.swift
//  TrackControl
//

import SwiftUI

@main
struct TrackControlApp: App {
    @NSApplicationDelegateAdaptor(TrackControlAppDelegate.self) private var appDelegate
    @State private var coordinator = EngineCoordinator()
    @State private var selectedSection: SidebarSection = .overview

    var body: some Scene {
        WindowGroup("TrackControl", id: "main") {
            AppShellView(coordinator: coordinator, selectedSection: $selectedSection)
                .frame(minWidth: 960, minHeight: 680)
                .onAppear {
                    appDelegate.coordinator = coordinator
                    appDelegate.menuBarController.attach(coordinator: coordinator) { section in
                        selectedSection = section
                    }
                    if coordinator.configuration.globalSettings.isEngineEnabled &&
                        coordinator.engineState == .stopped &&
                        !coordinator.showOnboarding {
                        coordinator.startEngine()
                    }
                }
        }
        .defaultSize(width: 1080, height: 740)
    }
}
