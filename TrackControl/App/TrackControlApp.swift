//
//  TrackControlApp.swift
//  TrackControl
//

import SwiftUI

@main
struct TrackControlApp: App {
    @State private var coordinator = EngineCoordinator()

    var body: some Scene {
        WindowGroup("TrackControl") {
            LiveDiagnosticView(coordinator: coordinator)
        }
        .defaultSize(width: 960, height: 680)
    }
}
