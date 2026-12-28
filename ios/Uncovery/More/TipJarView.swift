import SwiftUI
import StoreKit

/// Whether this Apple Account has an active monthly supporter subscription. Read from StoreKit, so it
/// follows the person across reinstalls and devices without a server.
@MainActor @Observable
final class SupporterStatus {
    static let shared = SupporterStatus()
    static let monthlyID = "com.uncoverydevotional.app.supporter.monthly"
    private(set) var isSupporter = false

    func refresh() async {
        var active = false
        for await entitlement in Transaction.currentEntitlements {
            if case .verified(let t) = entitlement, t.productID == Self.monthlyID, t.revocationDate == nil { active = true }
        }
        isSupporter = active
    }
}

/// The tip jar: three one-time tips and an optional monthly supporter subscription, all through
/// In-App Purchase. Nothing in the app is locked; supporters get a thank-you heart on their profile.
struct TipJarView: View {
    @Environment(\.palette) private var palette
    @State private var thanked = false
    @State private var load: Load = .loading
    @State private var manage = false
    @State private var restoring = false
    private var supporter: SupporterStatus { .shared }

    enum Load { case loading, unavailable, ready(tips: [Product], monthly: Product?) }

    static let tips: [(id: String, icon: String)] = [
        ("com.uncoverydevotional.app.tip.small", "heart"),
        ("com.uncoverydevotional.app.tip.medium", "heart.fill"),
        ("com.uncoverydevotional.app.tip.large", "sparkles"),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Image(systemName: "heart.circle.fill")
                    .font(.system(size: 44)).foregroundStyle(palette.sunrise)
                Text("Support the developer").font(.serif(30)).foregroundStyle(palette.ink)
                Text("The Uncovery is free, with no ads, and every part of it stays free for everyone. It\u{2019}s built and kept running by one developer. If it has helped you, your support helps keep it going.")
                    .font(.body).foregroundStyle(palette.muted)

                if thanked {
                    HStack(spacing: 12) {
                        Image(systemName: "checkmark.seal.fill").font(.title2).foregroundStyle(palette.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Thank you.").font(.body.weight(.semibold)).foregroundStyle(palette.ink)
                            Text("Your support means more than you know.").font(.subheadline).foregroundStyle(palette.muted)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(palette.accent.opacity(0.12), in: .rect(cornerRadius: 16))
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
                }

                switch load {
                case .loading:
                    ProgressView().frame(maxWidth: .infinity, minHeight: 120)
                case .unavailable:
                    VStack(spacing: 8) {
                        Text("Tips aren\u{2019}t available right now.").font(.body.weight(.semibold)).foregroundStyle(palette.ink)
                        Text("Check your connection and try again in a moment.").font(.subheadline).foregroundStyle(palette.muted)
                        Button("Try again") { Task { await fetch() } }.buttonStyle(.glass).padding(.top, 4)
                    }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(20)
                    .background(palette.card, in: .rect(cornerRadius: 16))
                case .ready(let tips, let monthly):
                    if let monthly { monthlyCard(monthly) }
                    Text("One-time tip").font(.headline).foregroundStyle(palette.ink).padding(.top, 6)
                    ForEach(tips) { product in
                        ProductView(product) {
                            Image(systemName: Self.tips.first { $0.id == product.id }?.icon ?? "heart")
                                .font(.title2).foregroundStyle(palette.sunrise)
                        }
                        .productViewStyle(.compact)
                        .padding(14)
                        .background(palette.card, in: .rect(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(palette.lineStrong))
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Tips and the monthly supporter option don\u{2019}t unlock any features. Monthly supporters get a heart on their profile as a thank-you. The monthly option renews automatically each month at the price shown until you cancel, at least 24 hours before the end of the period, in your Apple Account settings. Payment is charged to your Apple Account.")
                    HStack(spacing: 16) {
                        Link("Terms of Use", destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                        Link("Privacy Policy", destination: URL(string: "https://uncoverydevotional.com/privacy")!)
                        Button(restoring ? "Restoring\u{2026}" : "Restore") {
                            Task { restoring = true; try? await AppStore.sync(); await supporter.refresh(); restoring = false }
                        }
                        .disabled(restoring)
                    }
                    .font(.caption.weight(.semibold))
                }
                .font(.caption).foregroundStyle(palette.muted)
            }
            .padding(20)
        }
        .background { AppBackground(forText: true) }
        .navigationTitle("Leave a tip")
        .navigationBarTitleDisplayMode(.inline)
        .onInAppPurchaseCompletion { _, result in
            if case .success(.success(let verification)) = result, case .verified(let transaction) = verification {
                await transaction.finish()
                await supporter.refresh()
                withAnimation { thanked = true }
            }
        }
        .manageSubscriptionsSheet(isPresented: $manage)
        .sensoryFeedback(.success, trigger: thanked)
        .task { await fetch(); await supporter.refresh() }
    }

    @ViewBuilder private func monthlyCard(_ product: Product) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Monthly supporter", systemImage: "heart.circle.fill")
                .font(.headline).foregroundStyle(palette.ink)
            if supporter.isSupporter {
                Text("You\u{2019}re a monthly supporter. Thank you for helping keep The Uncovery free for everyone.")
                    .font(.subheadline).foregroundStyle(palette.muted)
                Button("Manage subscription") { manage = true }
                    .buttonStyle(.glass)
            } else {
                Text("Steady support that keeps the app running. Cancel any time.")
                    .font(.subheadline).foregroundStyle(palette.muted)
                ProductView(product) {
                    Image(systemName: "calendar.badge.plus").font(.title2).foregroundStyle(palette.sunrise)
                }
                .productViewStyle(.compact)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.card, in: .rect(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(palette.sunrise.opacity(0.6), lineWidth: 1.5))
    }

    /// Loads the tips (cheapest first) and the monthly option. No products (offline, or not set up in
    /// the store yet) shows a plain message instead of empty placeholders.
    private func fetch() async {
        load = .loading
        let ids = Self.tips.map(\.id) + [SupporterStatus.monthlyID]
        let products = (try? await Product.products(for: ids)) ?? []
        let tips = products.filter { $0.type == .consumable }.sorted { $0.price < $1.price }
        let monthly = products.first { $0.id == SupporterStatus.monthlyID }
        load = products.isEmpty ? .unavailable : .ready(tips: tips, monthly: monthly)
    }

    /// Finishes purchases that complete outside this screen (Ask to Buy approvals, renewals,
    /// interrupted purchases) and keeps the supporter heart current.
    static func listenForTransactions() async {
        await SupporterStatus.shared.refresh()
        for await update in Transaction.updates {
            if case .verified(let transaction) = update { await transaction.finish() }
            await SupporterStatus.shared.refresh()
        }
    }
}
