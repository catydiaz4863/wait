import XCTest
@testable import Wait

/// 🖼 Pictures on lists (64): kept on this phone, tidied, and pictures from the chat.
final class ListPhotosTests: XCTestCase {
    private func list(photos: Bool) -> ItemList {
        var list = ItemList(name: "Outfit ideas", kind: .ideas)
        list.addOns = ListAddOns().with(photos: photos)
        return list
    }

    func testPicturesIsAnAddOnThatStartsOff() {
        XCTAssertFalse(ListAddOns().photos)
        XCTAssertTrue(ListAddOns.AddOn.offered.contains(.photos))
        var addOns = ListAddOns()
        addOns.set(.photos, true)
        XCTAssertTrue(addOns.has(.photos))
        XCTAssertEqual(ListAddOns.AddOn.photos.chip, "🖼 Pictures")
        // Lists saved before pictures read as off.
        let old = try! JSONDecoder().decode(ListAddOns.self, from: Data(#"{"link":true}"#.utf8))
        XCTAssertFalse(old.photos)
        let again = try! JSONDecoder().decode(ListAddOns.self, from: JSONEncoder().encode(addOns))
        XCTAssertTrue(again.photos)
    }

    func testTemplatesWithPictures() {
        let on = ListStarter.all.filter(\.addOns.photos).map(\.name)
        XCTAssertEqual(Set(on), ["Gifts", "Wish list", "Outfits", "Outfit of the day", "Plant care"])
    }

    func testAListThatHasPicturesKeepsThemOn() {
        var entry = ListEntry(listId: "l", text: "Brunch look")
        entry.photo = "ABC-123"
        XCTAssertTrue(ListAddOns.used(by: [entry], in: list(photos: false)).photos)
        XCTAssertFalse(ListAddOns.used(by: [ListEntry(listId: "l", text: "Plain")], in: list(photos: false)).photos)
    }

    func testOnlyIdsWaitMadeCanBeFiles() {
        XCTAssertTrue(ListPhotos.isValid(UUID().uuidString))
        XCTAssertFalse(ListPhotos.isValid("../secrets"))
        XCTAssertFalse(ListPhotos.isValid("a/b"))
        XCTAssertFalse(ListPhotos.isValid(""))
        XCTAssertNil(ListPhotos.url("../x"))
        XCTAssertFalse(ListPhotos.isHere("../x"))
        XCTAssertFalse(ListPhotos.isHere(nil))
    }

    func testDeletedThingsKeepTheirPictureForADay() {
        let now = Date()
        var live = ListEntry(listId: "l", text: "A")
        live.photo = "a"
        var justGone = ListEntry(listId: "l", text: "B")
        justGone.photo = "b"
        justGone.deletedAt = now.addingTimeInterval(-60)
        var longGone = ListEntry(listId: "l", text: "C")
        longGone.photo = "c"
        longGone.deletedAt = now.addingTimeInterval(-2 * 24 * 60 * 60)
        let none = ListEntry(listId: "l", text: "D")
        XCTAssertEqual(ListPhotos.kept([live, justGone, longGone, none], now: now), ["a", "b"])
    }

    func testWhichPictureGoesOnWhichNewThing() {
        XCTAssertTrue(ListPhotos.pairs(images: 0, added: [0]).isEmpty)
        XCTAssertTrue(ListPhotos.pairs(images: 1, added: []).isEmpty)
        XCTAssertEqual(ListPhotos.pairs(images: 2, added: [3]).map(\.image), [0])
        XCTAssertEqual(ListPhotos.pairs(images: 2, added: [1, 4]).map(\.entry), [1, 4])
        XCTAssertEqual(ListPhotos.pairs(images: 2, added: [1, 4]).map(\.image), [0, 1])
        // Unclear: one picture, three things.
        XCTAssertTrue(ListPhotos.pairs(images: 1, added: [0, 1, 2]).isEmpty)
    }

    func testAChatPictureLandsOnlyOnListsWithPictures() {
        let outfits = list(photos: true)
        let groceries = list(photos: false)
        var result = CaptureResult(created: [], changes: [], summary: nil, question: nil, listChanges: [
            ListChange(kind: .added, list: groceries, before: nil, after: ListEntry(listId: groceries.id, text: "Eggs")),
            ListChange(kind: .added, list: outfits, before: nil, after: ListEntry(listId: outfits.id, text: "Navy blazer")),
        ])
        var saved = 0
        ListPhotos.attach([Data([1, 2, 3])], to: &result) { _ in
            saved += 1
            return "photo-1"
        }
        XCTAssertEqual(saved, 1)
        XCTAssertNil(result.listChanges[0].after.photo)
        XCTAssertEqual(result.listChanges[1].after.photo, "photo-1")

        // Nothing added (a check-off): nothing saved.
        var checked = CaptureResult(created: [], changes: [], summary: nil, question: nil, listChanges: [
            ListChange(kind: .checked, list: outfits, before: nil, after: ListEntry(listId: outfits.id, text: "Old")),
        ])
        ListPhotos.attach([Data([1])], to: &checked) { _ in
            XCTFail("nothing to put it on")
            return nil
        }
    }

    func testSavingAndRemovingAPicture() throws {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 3000, height: 2000)).image { context in
            UIColor.systemPink.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 3000, height: 2000))
        }
        let id = try XCTUnwrap(ListPhotos.save(image))
        XCTAssertTrue(ListPhotos.isHere(id))
        let saved = try XCTUnwrap(ListPhotos.image(id))
        XCTAssertLessThanOrEqual(max(saved.size.width * saved.scale, saved.size.height * saved.scale), ListPhotos.maxSide)
        XCTAssertNotNil(ListPhotos.thumbnail(id, side: 56))
        ListPhotos.remove(id)
        XCTAssertFalse(ListPhotos.isHere(id))
    }
}
