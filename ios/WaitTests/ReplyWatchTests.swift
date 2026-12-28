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
}
