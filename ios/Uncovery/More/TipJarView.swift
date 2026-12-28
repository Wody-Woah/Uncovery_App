import SwiftUI
import StoreKit

/// A tip jar using In-App Purchase. Tips are consumable, optional, and unlock nothing, which is what
/// App Review expects for tips to a developer.
struct TipJarView: View {
    @Environment(\.palette) private var palette
    @State private var thanked = false
    @State private var load: Load = .loading

    enum Load { case loading, unavailable, ready([Product]) }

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
                Text("The Uncovery is free, with no ads and no subscriptions. It\u{2019}s built and kept running by one developer. If it has helped you, a tip helps keep it going.")
                    .font(.body).foregroundStyle(palette.muted)

                if thanked {
                    HStack(spacing: 12) {
                        Image(systemName: "checkmark.seal.fill").font(.title2).foregroundStyle(palette.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Thank you.").font(.body.weight(.semibold)).foregroundStyle(palette.ink)
                            Text("Your tip means more than you know.").font(.subheadline).foregroundStyle(palette.muted)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(palette.accent.opacity(0.12), in: .rect(cornerRadius: 16))
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
                }

                VStack(spacing: 10) {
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
                    case .ready(let products):
                        ForEach(products) { product in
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
                }
                .padding(.top, 4)

                Text("Tips are optional and don\u{2019}t unlock anything. Every part of the app stays free for everyone. Payment is handled by Apple.")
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
                withAnimation { thanked = true }
            }
        }
        .sensoryFeedback(.success, trigger: thanked)
        .task { await fetch() }
    }

    /// Loads the three tips, cheapest first. No products (offline, or not set up in the store yet)
    /// shows a plain message instead of empty placeholders.
    private func fetch() async {
        load = .loading
        let products = (try? await Product.products(for: Self.tips.map(\.id))) ?? []
        load = products.isEmpty ? .unavailable : .ready(products.sorted { $0.price < $1.price })
    }

    /// Finishes purchases that complete outside this screen (Ask to Buy approvals, interrupted purchases).
    static func listenForTransactions() async {
        for await update in Transaction.updates {
            if case .verified(let transaction) = update { await transaction.finish() }
        }
    }
}
