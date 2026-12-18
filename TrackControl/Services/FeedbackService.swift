//
//  FeedbackService.swift
//  TrackControl
//

import AppKit
import Foundation
import SwiftUI

public struct FeedbackOverlayPayload: Equatable, Sendable {
    public let title: String
    public let subtitle: String?
    public let symbolName: String
    public let progressValue: Double?
    public let isError: Bool

    public init(
        title: String,
        subtitle: String? = nil,
        symbolName: String,
        progressValue: Double? = nil,
        isError: Bool = false
    ) {
        self.title = title
        self.subtitle = subtitle
        self.symbolName = symbolName
        self.progressValue = progressValue
        self.isError = isError
    }
}

private final class NonFocusingHUDPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
public final class FeedbackService {
    private var hudPanel: NonFocusingHUDPanel?
    private var dismissTask: Task<Void, Never>?

    public init() {}

    public func emitFeedback(
        payload: FeedbackOverlayPayload,
        preferences: FeedbackPreferences
    ) {
        if preferences.visualOverlayEnabled {
            showHUD(payload)
        }
        if preferences.hapticEnabled {
            // AppKit NSHapticFeedbackManager only performs reliable generic haptics when supported by hardware/session.
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        }
        if preferences.soundEnabled {
            let soundName = payload.isError ? NSSound.Name("Basso") : NSSound.Name("Tink")
            if let sound = NSSound(named: soundName) {
                sound.volume = 0.25
                sound.play()
            }
        }
    }

    public func dismissHUD() {
        dismissTask?.cancel()
        dismissTask = nil
        hudPanel?.orderOut(nil)
    }

    private func showHUD(_ payload: FeedbackOverlayPayload) {
        dismissTask?.cancel()

        let hudView = HUDOverlayContentView(payload: payload)
        let hosting = NSHostingView(rootView: hudView)
        let size = NSSize(width: 240, height: payload.progressValue != nil ? 76 : 60)
        hosting.frame = NSRect(origin: .zero, size: size)

        let panel: NonFocusingHUDPanel
        if let existing = hudPanel {
            panel = existing
        } else {
            panel = NonFocusingHUDPanel(
                contentRect: NSRect(origin: .zero, size: size),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.isFloatingPanel = true
            panel.level = .statusBar
            panel.backgroundColor = .clear
            panel.isOpaque = false
            panel.hasShadow = true
            panel.ignoresMouseEvents = true
            panel.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle, .transient]
            hudPanel = panel
        }

        panel.contentView = hosting
        panel.setContentSize(size)

        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let frame = screen.visibleFrame
            let x = frame.midX - size.width / 2
            let y = frame.minY + 72
            panel.setFrameOrigin(NSPoint(x: x, y: y))
        }

        panel.orderFrontRegardless()

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let duration: Duration = reduceMotion ? .milliseconds(1100) : .milliseconds(1400)
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            self?.hudPanel?.orderOut(nil)
        }
    }
}

private struct HUDOverlayContentView: View {
    let payload: FeedbackOverlayPayload

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: payload.symbolName)
                    .font(.title3)
                    .foregroundStyle(payload.isError ? Color.red : Color.accentColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text(payload.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    if let subtitle = payload.subtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            if let value = payload.progressValue {
                ProgressView(value: min(max(value, 0), 1))
                    .progressViewStyle(.linear)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.secondary.opacity(0.25))
        )
    }
}
