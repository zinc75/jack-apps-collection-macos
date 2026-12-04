// SPDX-License-Identifier: MIT

import XCTest
@testable import MeterKit

@MainActor
final class MeterBarsTests: XCTestCase {
    func testTheColumnsFollowTheNumberOfChannels() {
        let table = [(1, 1), (2, 1), (16, 1), (17, 2), (32, 2), (33, 4), (64, 4), (128, 4)]
        for (channels, columns) in table {
            XCTAssertEqual(MeterBars.automaticColumns(channels: channels), columns, "\(channels) channels")
        }
    }

    func testEveryFigureIsWrittenWhenThereIsRoom() {
        XCTAssertEqual(MeterBars.marksWithFigure(centres: [10, 40, 70], widths: [15, 15, 15]), [0, 1, 2])
    }

    func testAFigureTooCloseToTheOneOnItsRightIsLeftOut() {
        // 90 would touch 100: left out, and 70 is then measured against 100.
        XCTAssertEqual(MeterBars.marksWithFigure(centres: [70, 90, 100], widths: [10, 10, 6]), [0, 2])
    }

    func testTheLastFigureIsAlwaysWritten() {
        XCTAssertEqual(MeterBars.marksWithFigure(centres: [1, 2, 3], widths: [15, 15, 6]), [2])
        XCTAssertEqual(MeterBars.marksWithFigure(centres: [], widths: []), [])
    }
}
