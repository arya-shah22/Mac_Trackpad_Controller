//
//  Logger.swift
//  TrackControl
//

import Foundation
import OSLog

public enum TCLog {
    private static let subsystem = "com.trackcontrol.TrackControl"

    public static let hardware = Logger(subsystem: subsystem, category: "Hardware")
    public static let zones = Logger(subsystem: subsystem, category: "ZoneEngine")
    public static let gestures = Logger(subsystem: subsystem, category: "GestureEngine")
    public static let events = Logger(subsystem: subsystem, category: "EventEngine")
    public static let actions = Logger(subsystem: subsystem, category: "Actions")
    public static let config = Logger(subsystem: subsystem, category: "Configuration")
    public static let ui = Logger(subsystem: subsystem, category: "UI")
    public static let security = Logger(subsystem: subsystem, category: "Security")
}
