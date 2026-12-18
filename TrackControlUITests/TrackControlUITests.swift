//
//  TrackControlUITests.swift
//  TrackControlUITests
//

import XCTest

final class TrackControlUITests: XCTestCase {
    @MainActor
    func testDiagnosticWindowLaunches() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 5))
    }
}
