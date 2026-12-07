import XCTest
@testable import Fridge

/// F0.2: when the one-time Sign in with Apple reminder is offered.
final class AppleNudgeTests: XCTestCase {
    func testOfferedOnceThereIsDataWorthKeeping() {
        XCTAssertFalse(AppleNudge.shouldOffer(linked: false, alreadyShown: false, pantryCount: 9, recipeSaved: false))
        XCTAssertTrue(AppleNudge.shouldOffer(linked: false, alreadyShown: false, pantryCount: 10, recipeSaved: false))
        XCTAssertTrue(AppleNudge.shouldOffer(linked: false, alreadyShown: false, pantryCount: 0, recipeSaved: true))
    }

    func testNeverOfferedTwiceOrWhenSignedIn() {
        XCTAssertFalse(AppleNudge.shouldOffer(linked: false, alreadyShown: true, pantryCount: 50, recipeSaved: true))
        XCTAssertFalse(AppleNudge.shouldOffer(linked: true, alreadyShown: false, pantryCount: 50, recipeSaved: true))
    }
}
