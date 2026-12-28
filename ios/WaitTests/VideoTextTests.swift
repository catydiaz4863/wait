import XCTest
@testable import Wait

/// 🎬 Video to instructions: the 1:30 limit and the words read off the screen.
final class VideoTextTests: XCTestCase {
    func testLimitIsOneThirtyAsPhotosShowsIt() {
        XCTAssertFalse(VideoText.isTooLong(52))
        XCTAssertFalse(VideoText.isTooLong(90))
        XCTAssertFalse(VideoText.isTooLong(90.4))
        XCTAssertTrue(VideoText.isTooLong(90.6))
        XCTAssertTrue(VideoText.isTooLong(134))
    }

    func testLength() {
        XCTAssertEqual(VideoText.length(52.4), "0:52")
        XCTAssertEqual(VideoText.length(134), "2:14")
        XCTAssertEqual(VideoText.length(90), "1:30")
        XCTAssertEqual(VideoText.length(5), "0:05")
    }

    func testTooLongSaysHowToFixIt() {
        XCTAssertEqual(
            VideoText.tooLongMessage(seconds: 134),
            "This video is 2:14. Videos can be up to 1:30. Trim it in Photos (Edit, then drag the ends), then pick it again.")
        XCTAssertTrue(VideoText.tooLongMessage(seconds: 0).hasPrefix("This video is too long."))
    }

    func testBubble() {
        XCTAssertEqual(VideoText.bubble(seconds: 52, note: ""), "🎬 Video · 0:52")
        XCTAssertEqual(VideoText.bubble(seconds: 52, note: "for 2"), "🎬 Video · 0:52\nfor 2")
    }

    func testReadTimesStayInsideAndCapped() {
        let short = VideoText.readTimes(seconds: 10)
        XCTAssertEqual(short.count, 10)  // once a second
        XCTAssertEqual(short.first, 0.5)
        let long = VideoText.readTimes(seconds: 90)
        XCTAssertLessThanOrEqual(long.count, VideoText.framesToRead)
        XCTAssertTrue(long.allSatisfy { $0 < 90 })
        XCTAssertEqual(VideoText.readTimes(seconds: 0), [])
        XCTAssertEqual(VideoText.sendTimes(seconds: 60).map { $0.rounded() }, [9, 30, 51])
    }

    func testMergeKeepsEachCaptionOnce() {
        let merged = VideoText.merge([
            ["TINGA DE POLLO", "1 lb pechuga"],
            ["Tinga  de pollo", "1 lb pechuga", "•"],
            ["2 jitomates", "|"],
        ])
        XCTAssertEqual(merged, "TINGA DE POLLO\n1 lb pechuga\n2 jitomates")
    }

    func testMergeStopsAtTheLimit() {
        let merged = VideoText.merge([["aaaa", "bbbb", "cccc"]], limit: 10)
        XCTAssertEqual(merged, "aaaa\nbbbb")
    }
}
