import XCTest
@testable import Wait

/// N1: a tap on a friend's notification opens what it's about.
final class PushRouteTests: XCTestCase {
    private func route(group: String? = nil, ask: String? = nil, from: String? = nil,
                       lists: Set<String> = [], items: Set<String> = [], friends: Set<String> = []) -> PushRoute {
        PushRoute.route(groupId: group, askId: ask, fromId: from, lists: lists, items: items, friends: friends)
    }

    func testASharedListOpensTheList() {
        XCTAssertEqual(route(group: "groceries", from: "maya", lists: ["groceries"], friends: ["maya"]), .list("groceries"))
    }

    func testASharedEventOnMyPhoneOpensIt() {
        XCTAssertEqual(route(group: "date-night", from: "angel", items: ["date-night"]), .item("date-night"))
    }

    func testAnInviteIHaventAnsweredOpensTheInbox() {
        XCTAssertEqual(route(group: "posada", from: "angel", friends: ["angel"]), .inbox)
    }

    func testAToDoStraightOnMyListOpensIt_AndAnAskFirstOneOpensTheInbox() {
        XCTAssertEqual(route(ask: "ask-1", from: "cat", items: ["ask-1"], friends: ["cat"]), .item("ask-1"))
        XCTAssertEqual(route(ask: "ask-2", from: "cat", friends: ["cat"]), .inbox)
    }

    func testANewFriendOpensTheirPage_AndARequestOpensTheInbox() {
        XCTAssertEqual(route(from: "priya", friends: ["priya"]), .friend("priya"))
        XCTAssertEqual(route(from: "stranger"), .inbox)
    }

    @MainActor
    func testUnsentAnswersSayWhyInPlainWords() {
        XCTAssertEqual(NotificationSends.reason(URLError(.notConnectedToInternet)), "No internet right now.")
        XCTAssertEqual(NotificationSends.reason(URLError(.badServerResponse)), "wait. couldn't reach its server.")
    }
}
