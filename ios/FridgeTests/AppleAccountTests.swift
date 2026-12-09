import Auth
import XCTest
@testable import Fridge

/// F0.2: switching accounts never deletes a signed-in account (2026-12-09 bug).
final class AppleAccountTests: XCTestCase {
    private func user(_ id: UUID = UUID(), anonymous: Bool, apple: Bool = false) -> User {
        User(
            id: id, appMetadata: [:], userMetadata: [:], aud: "authenticated", createdAt: Date(), updatedAt: Date(),
            identities: apple ? [UserIdentity(id: "a", identityId: UUID(), userId: id, identityData: [:], provider: "apple",
                                              createdAt: Date(), lastSignInAt: Date(), updatedAt: Date())] : [],
            isAnonymous: anonymous
        )
    }

    func testOnlyADifferentAnonymousAccountIsDeleted() {
        let apple = user(anonymous: false, apple: true)
        XCTAssertTrue(AppleAccount.shouldDeleteReplaced(previous: user(anonymous: true), now: apple))
        XCTAssertFalse(AppleAccount.shouldDeleteReplaced(previous: apple, now: apple), "the account being signed in to")
        XCTAssertFalse(AppleAccount.shouldDeleteReplaced(previous: user(anonymous: false), now: apple), "a signed-in account")
    }

    func testASessionWithoutIdentitiesStillCountsAsSignedIn() {
        XCTAssertTrue(AppleAccount.isSignedIn(user(anonymous: false)))
        XCTAssertTrue(AppleAccount.isSignedIn(user(anonymous: true, apple: true)))
        XCTAssertFalse(AppleAccount.isSignedIn(user(anonymous: true)))
    }
}
