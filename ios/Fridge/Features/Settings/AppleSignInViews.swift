import AuthenticationServices
import Observation
import SwiftUI

/// F0.2: the Sign in with Apple button, wired to AppleAccount.
///
/// When the Apple ID already has another account: `askBeforeSwitching` shows a confirmation
/// (this phone has data that would be deleted); otherwise it switches straight away
/// (onboarding, where the phone has no data yet).
struct AppleLinkButton: View {
    var askBeforeSwitching = true
    var onSignedIn: () -> Void = {}

    @State private var account = AppleAccount.shared
    @State private var nonce = AppleSignIn.newNonce()
    @State private var working = false
    @State private var pendingSwitch: AppleCredential?
    @State private var error: String?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        SignInWithAppleButton(.signIn) { request in
            nonce = AppleSignIn.newNonce()
            AppleSignIn.configure(request, nonce: nonce)
        } onCompletion: { result in
            Task { await completed(result) }
        }
        .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
        .frame(height: 44)
        .disabled(working)
        .overlay { if working { ProgressView() } }
        .needsInternet()
        // A bottom panel like iOS 18's confirmation dialog, on every iOS version (iOS 26 shows
        // confirmation dialogs as a small bubble on the button).
        .sheet(isPresented: Binding(get: { pendingSwitch != nil }, set: { if !$0 { pendingSwitch = nil } })) {
            ConfirmPanel(
                title: "Use your other account?",
                message: "This Apple ID already has a Spoil Not account. Switching signs in to it and deletes what's on this phone now: its pantry, recipes and shopping list.",
                action: "Switch accounts",
                onConfirm: { if let c = pendingSwitch { pendingSwitch = nil; Task { await switchTo(c) } } },
                onCancel: { pendingSwitch = nil })
        }
        .alert("Sign in with Apple", isPresented: .constant(error != nil)) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
    }

    private func completed(_ result: Result<ASAuthorization, Error>) async {
        working = true
        defer { working = false }
        do {
            let credential = try AppleSignIn.credential(from: try result.get(), nonce: nonce)
            switch try await account.link(credential) {
            case .linked:
                onSignedIn()
            case .belongsToAnotherAccount(let c):
                if askBeforeSwitching { pendingSwitch = c } else { try await account.switchTo(c); onSignedIn() }
            }
        } catch where AppleSignIn.isCancel(error) {
        } catch {
            self.error = "Couldn't sign in with Apple. Check your connection and try again."
        }
    }

    private func switchTo(_ c: AppleCredential) async {
        working = true
        defer { working = false }
        do { try await account.switchTo(c); onSignedIn() }
        catch { self.error = "Couldn't switch accounts. Nothing was changed. Try again." }
    }
}

/// Settings, at the top while the account is anonymous.
struct KeepDataBanner: View {
    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                Label {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Keep your data safe").font(.headline)
                        Text("Sign in with Apple so your pantry and recipes come back if you reinstall the app or switch phones.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "lock.shield").foregroundStyle(.tint)
                }
                AppleLinkButton()
            }
            .padding(.vertical, 4)
        }
    }
}

/// Settings, once signed in with Apple: who's signed in, and Sign out.
struct AccountSection: View {
    @State private var account = AppleAccount.shared
    @State private var confirmSignOut = false
    @State private var working = false
    @State private var error: String?

    var body: some View {
        Section {
            LabeledContent {
                if let email = account.email { Text(email).lineLimit(1).truncationMode(.middle) }
            } label: { SettingsRow("Signed in with Apple", icon: "apple.logo", color: .black) }
            Button { confirmSignOut = true } label: {
                SettingsRow("Sign out", icon: "rectangle.portrait.and.arrow.right", color: .gray)
            }
            .foregroundStyle(.primary)
            .disabled(working)
            .needsInternet()
        } header: {
            Text("Account")
        } footer: {
            Text("Your pantry, recipes and settings are saved to your Apple ID. Sign in with Apple on a new phone or after reinstalling to get them back.")
        }
        .confirmationDialog("Sign out?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign out") { Task { await signOut() } }
        } message: {
            Text("Your data stays saved to your Apple ID. This phone starts fresh until you sign in again.")
        }
        .alert("Couldn't sign out", isPresented: .constant(error != nil)) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
    }

    private func signOut() async {
        working = true
        defer { working = false }
        do { try await account.signOut() }
        catch { self.error = "Check your connection and try again." }
    }
}

/// F0.2: a one-time reminder to Sign in with Apple, once there's something worth keeping:
/// 10 pantry items, or a saved recipe. Shown when the app opens or the tab changes, never
/// over another screen.
@MainActor
@Observable
final class AppleNudge {
    static let shared = AppleNudge()
    static let pantryThreshold = 10
    private static let shownKey = "appleNudgeShown"

    var presented = false
    private var recipeSaved = false

    /// Call after a recipe is saved (any source).
    nonisolated static func noteRecipeSaved() async {
        await MainActor.run { shared.recipeSaved = true }
    }

    nonisolated static func shouldOffer(linked: Bool, alreadyShown: Bool, pantryCount: Int, recipeSaved: Bool) -> Bool {
        !linked && !alreadyShown && (pantryCount >= pantryThreshold || recipeSaved)
    }

    func check() {
        guard !presented, Self.shouldOffer(
            linked: AppleAccount.shared.isLinked,
            alreadyShown: UserDefaults.standard.bool(forKey: Self.shownKey),
            pantryCount: OfflineStore.shared.activePantry.count,
            recipeSaved: recipeSaved) else { return }
        presented = true
    }

    /// Recorded when the sheet actually appears, so a reminder that couldn't show comes back.
    func markShown() { UserDefaults.standard.set(true, forKey: Self.shownKey) }
}

struct KeepDataSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "lock.shield").font(.system(size: 44)).foregroundStyle(.tint)
            Text("Keep your pantry safe").font(.title2.bold())
            Text("Your pantry and recipes are only on this account for now. Sign in with Apple so they come back if you reinstall the app or switch phones.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            AppleLinkButton { dismiss() }
            Button("Not now") { dismiss() }
            Text("You can do this later in Settings.").font(.footnote).foregroundStyle(.secondary)
        }
        .padding(24)
        .presentationDetents([.medium])
        .onAppear { AppleNudge.shared.markShown() }
    }
}

/// A bottom panel with a title, an explanation, one destructive action and Cancel.
struct ConfirmPanel: View {
    let title: String
    let message: String
    let action: String
    var onConfirm: () -> Void
    var onCancel: () -> Void
    @State private var height: CGFloat = 300

    var body: some View {
        VStack(spacing: 12) {
            VStack(spacing: 8) {
                Text(title).font(.headline)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 18).padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(.secondarySystemBackground)))

            Button(role: .destructive, action: onConfirm) {
                Text(action).font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
            }
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(.secondarySystemBackground)))

            Button(action: onCancel) {
                Text("Cancel").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
            }
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(.secondarySystemBackground)))
        }
        .padding(.horizontal, 16)
        .padding(.top, 20)
        .padding(.bottom, 8)
        .background(GeometryReader { geo in Color.clear.onAppear { height = geo.size.height } })
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.hidden)
    }
}
