import SwiftUI

/// F0.6: shown instead of the camera or the recipe options when the account isn't subscribed,
/// so people learn it's a Premium feature before they start, not after.
struct PremiumGateView: View {
    enum Feature {
        case scan, recipes

        var title: String {
            switch self {
            case .scan: "Scanning is part of Premium"
            case .recipes: "Recipe ideas are part of Premium"
            }
        }

        var icon: String {
            switch self {
            case .scan: "camera.viewfinder"
            case .recipes: "fork.knife"
            }
        }
    }

    let feature: Feature
    var onNotNow: () -> Void

    @State private var store = SubscriptionStore.shared

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Image(systemName: feature.icon)
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 88, height: 88)
                    .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.accentColor))
                    .padding(.top, 32)
                VStack(spacing: 8) {
                    Text(feature.title).font(.title2.bold()).multilineTextAlignment(.center)
                    Text("Subscribe to Spoil Not Premium to scan your fridge and get recipe ideas from what you have.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 14) {
                    point("camera.viewfinder", "Scan a shelf and your food is listed for you")
                    point("fork.knife", "Recipes from what you already have")
                    point("chart.bar", "Nutrition for any ingredient")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(RoundedRectangle(cornerRadius: 14).fill(Color(.secondarySystemBackground)))
                Text("Your pantry, recipes, shopping list and reminders stay free.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding(.horizontal, 24)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 10) {
                Button { store.showPaywall = true } label: {
                    Text("See plans").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                Button("Not now", action: onNotNow)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .background(.bar)
        }
        .background(Color(.systemBackground))
        .sheet(isPresented: Binding(get: { store.showPaywall }, set: { store.showPaywall = $0 })) { PaywallView() }
    }

    private func point(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Color.accentColor).frame(width: 24)
            Text(text)
        }
    }
}
