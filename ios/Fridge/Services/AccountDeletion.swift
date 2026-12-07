import Foundation
import Supabase

/// F5.3 / F0.2: Delete account. The server deletes everything at once (`app.delete_my_account`);
/// then the device is cleared like a fresh install and a new anonymous account starts
/// (SessionStore restarts on sign-out).
@MainActor
enum AccountDeletion {
    /// `appleAuthorizationCode`: a fresh code when the account uses Sign in with Apple. Apple's
    /// tokens are revoked first (App Review 5.1.1(v)); a failed revoke doesn't block deleting.
    static func deleteEverything(appleAuthorizationCode: String? = nil) async throws {
        if let code = appleAuthorizationCode {
            _ = try? await supabase.functions.invoke("apple-revoke", options: .init(body: ["authorization_code": code]))
        }
        try await supabase.schema("app").rpc("delete_my_account").execute()
        clearLocalData(keepDeviceSettings: false)
        await ExpiryReminders.cancelAll()
        try? await supabase.auth.signOut(scope: .local)
        await AppleAccount.shared.refresh()
    }

    /// Removes the account's data from this phone. `keepDeviceSettings` (sign out, switching
    /// accounts) keeps the person's own choices: AI consent and reminder settings.
    static func clearLocalData(keepDeviceSettings: Bool) {
        Events.discardPending()
        OfflineStore.shared.wipe()
        RecipeSession.clear()
        RecipeCreator.discardDraft()
        ScanReview.clearDraft()
        SharedLinkRouter.shared.pending = nil
        SubscriptionStore.shared.reset()
        guard !keepDeviceSettings else { return }
        // Settings held in memory go back to a fresh install's, then the stored ones are removed.
        ExpiryReminders.shared.enabled = false
        AIConsent.shared.granted = false
        if let domain = Bundle.main.bundleIdentifier { UserDefaults.standard.removePersistentDomain(forName: domain) }
    }
}
