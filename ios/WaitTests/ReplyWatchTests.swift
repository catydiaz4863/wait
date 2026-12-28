import XCTest
@testable import Wait

/// Chat replies that keep going when I leave the app (ReplyWatch, backend/src/replies.ts).
final class ReplyWatchTests: XCTestCase {
    func testReadsAFinishedReplyAsCaptureWouldHaveAnswered() throws {
        let data = Data(#"{"status":"done","code":200,"reply":{"actions":[],"summary":"Added it.","question":""}}"#.utf8)
        guard case .done(let code, let body) = ReplyWatch.parse(data) else { return XCTFail("not done") }
        XCTAssertEqual(code, 200)
        let reply = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(reply["summary"] as? String, "Added it.")
    }

    func testAnErrorReplyKeepsItsCode() {
        let data = Data(#"{"status":"done","code":503,"reply":{"error":"ai_busy"}}"#.utf8)
        guard case .done(let code, _) = ReplyWatch.parse(data) else { return XCTFail("not done") }
        XCTAssertEqual(code, 503)
    }

    func testStillWorking() {
        guard case .working = ReplyWatch.parse(Data(#"{"status":"working"}"#.utf8)) else { return XCTFail("not working") }
        guard case .working = ReplyWatch.parse(Data("oops".utf8)) else { return XCTFail("garbage isn't done") }
    }

    func testOnlyOfflineMeansTheMessageNeverLeft() {
        XCTAssertTrue(ReplyWatch.neverSent(URLError(.notConnectedToInternet)))
        XCTAssertTrue(ReplyWatch.neverSent(URLError(.cannotFindHost)))
        // The app went to the background mid-reply, or a long one timed out: ask for it.
        XCTAssertFalse(ReplyWatch.neverSent(URLError(.networkConnectionLost)))
        XCTAssertFalse(ReplyWatch.neverSent(URLError(.timedOut)))
    }

    // MARK: - After the app was closed

    func testLooksMyThingsUpAgainByIdAsTheyAreNow() throws {
        var dentist = Item(title: "Dentist")
        let gym = Item(title: "Gym")
        let refs = ReplySnapshot.ids(["i1": dentist, "i2": gym])
        XCTAssertEqual(refs, ["i1": dentist.id, "i2": gym.id])

        // Renamed since, and the gym is gone: i1 is the new dentist, i2 is left out.
        dentist.title = "Dentist (moved)"
        let found = ReplySnapshot.find(refs, in: [dentist])
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found["i1"]?.title, "Dentist (moved)")
    }

    func testASnapshotSurvivesBeingSaved() throws {
        let snapshot = ReplySnapshot(
            id: "r-1", said: "move the dentist to friday", sentAt: Date(timeIntervalSince1970: 1_800_000_000),
            items: ["i1": "a"], lists: ["l1": "b"], entries: ["e1": "c"], memories: ["m1": "d"])
        let data = try JSONEncoder().encode(snapshot)
        XCTAssertEqual(try JSONDecoder().decode(ReplySnapshot.self, from: data), snapshot)
    }
}
