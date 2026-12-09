import Foundation
import Observation
import Supabase

/// Owns the user's session (F0.2).
///
/// - First launch: signs in anonymously; the `on_auth_user_created` trigger creates the
///   household, `app.users` row and default prefs.
/// - Later launches: the SDK restores the session from the Keychain and refreshes it.
/// - A session the server no longer accepts (e.g. the account was deleted) goes back to first launch.
/// - Network failures never create a new account; they show the offline screen instead,
///   so a flaky connection can't orphan the user's data.
@MainActor
@Observable
final class SessionStore {
    enum State: Equatable {
        case loading
        case offline(String)
        case ready(AppUser)
    }

    private(set) var state: State = .loading
    private var isStarting = false

    func start() async {
        guard !isStarting else { return }
        isStarting = true
        defer { isStarting = false }

        state = .loading
        do {
            var session = try await currentOrNewSession()
            var user = try await profile(for: session.user.id)
            if user == nil {
                // The stored session belongs to an account that was deleted (its access token
                // stays valid for up to an hour, and the Keychain outlives a reinstall): start over.
                try? await supabase.auth.signOut(scope: .local)
                session = try await supabase.auth.signInAnonymously()
                user = try await profile(for: session.user.id)
            }
            guard let user else { throw SessionError.noProfile }
            state = .ready(user)
            await AppleAccount.shared.refresh()
            await saveTimeZone(userId: user.id)
        } catch {
            state = .offline(SessionErrorPolicy.message(for: error))
        }
    }

    enum SessionError: LocalizedError {
        case noProfile
        var errorDescription: String? { "Your account couldn't be set up." }
    }

    /// The account's app.users row; nil when there's none (a deleted account).
    private func profile(for id: UUID) async throws -> AppUser? {
        let rows: [AppUser] = try await supabase.schema("app")
            .from("users")
            .select("id, household_id, created_at")
            .eq("id", value: id)
            .limit(1)
            .execute()
            .value
        return rows.first
    }

    /// Expiry dates are end-of-day in the user's timezone (F1.6), so the server needs it.
    /// Only writes when it changed. Best effort: a failure keeps the previous value.
    private func saveTimeZone(userId: UUID) async {
        let tz = TimeZone.current.identifier
        _ = try? await supabase.schema("app")
            .from("user_prefs")
            .update(["timezone": tz])
            .eq("user_id", value: userId)
            .neq("timezone", value: tz)
            .execute()
    }

    /// Restarts from first launch if the session ends (e.g. deleted on another device), and
    /// reloads when a different account signs in (Sign in with Apple on a reinstall).
    func observeAuthChanges() async {
        for await (event, session) in supabase.auth.authStateChanges {
            switch event {
            case .signedOut:
                await start()
            case .signedIn where !isStarting && session?.user.id != currentUserId:
                await start()
            default:
                break
            }
        }
    }

    private var currentUserId: UUID? {
        if case .ready(let user) = state { return user.id }
        return nil
    }

    private func currentOrNewSession() async throws -> Session {
        if supabase.auth.currentSession != nil {
            do {
                return try await supabase.auth.session   // refreshes if expired
            } catch where SessionErrorPolicy.action(forRestoreError: error) == .startOver {
                try? await supabase.auth.signOut(scope: .local)
            }
        }
        return try await supabase.auth.signInAnonymously()
    }
}
