import StoreKit
import SwiftUI

// "Support Centre" (Apple requires tips that unlock extras to be in-app
// purchases, so this is never called "Donate").
struct SupportCentreView: View {
    // Off for Launch 1: payments are on hold for legal reasons. Hides every
    // way in (Control panel row, card colours); the code stays.
    static let isAvailable = false

    @Environment(SupporterStore.self)
    private var store

    @State private var chosenID = SupporterStore.tiers[1].id
    @State private var justSupported = false

    private static let extras: [(icon: String, name: String)] = [
        ("app.badge", "Alternate app icons"),
        ("square.grid.2x2", "Extra widget styles"),
        ("paintpalette", "Themes and ring colours"),
        ("sparkles", "Early access features")
    ]

    private var chosen: SupporterStore.Tier {
        SupporterStore.tiers.first { $0.id == chosenID } ?? SupporterStore.tiers[1]
    }

    var body: some View {
        Group {
            if let transaction = store.supportedWith {
                thanks(transaction)
            } else {
                offer
            }
        }
        .navigationTitle("Support Centre")
        .navigationBarTitleDisplayMode(.inline)
        .task { await store.load() }
        .onChange(of: store.isSupporter) { _, isSupporter in
            justSupported = isSupporter
        }
        .alert(
            "Purchase didn't go through",
            isPresented: Binding(
                get: { if case .failed = store.state { true } else { false } },
                set: { if !$0 { store.clearError() } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            if case .failed(let message) = store.state { Text(message) }
        }
    }

    // MARK: - Before supporting

    private var offer: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    Text("Centre is free, and stays free")
                        .font(.title2.bold())
                    Text("If it helps you, chip in once. You'll get a few extras as a thank-you.")
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }

            Section {
                HStack(spacing: 10) {
                    ForEach(SupporterStore.tiers) { tier in
                        tierButton(tier)
                    }
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            } header: {
                Text("Pay what you like")
            } footer: {
                Text("All three unlock the same extras. Pay what feels right.")
            }

            Section {
                ForEach(Self.extras, id: \.name) { extra in
                    LabeledContent {
                        Text("Coming soon").font(.caption).foregroundStyle(.secondary)
                    } label: {
                        Label(extra.name, systemImage: extra.icon)
                    }
                }
                Label("Supporter badge", systemImage: "heart.fill")
            } header: {
                Text("Supporter extras")
            } footer: {
                Text("Recording, budgets, the widget, Capture Log and export stay free for everyone.")
            }

            Section {
                Button {
                    Task { await store.purchase(chosen) }
                } label: {
                    HStack {
                        Spacer()
                        if store.state == .purchasing {
                            ProgressView()
                        } else {
                            Text("Support with \(store.price(for: chosen))").bold()
                        }
                        Spacer()
                    }
                }
                .disabled(store.state == .purchasing)

                Button("Restore Purchases") {
                    Task { await store.restore() }
                }
            } footer: {
                Text(store.state == .pending
                     ? "Waiting for approval. Your extras unlock once it's approved."
                     : "One-time purchase through your Apple Account. No subscription.")
            }
        }
    }

    private func tierButton(_ tier: SupporterStore.Tier) -> some View {
        let isChosen = tier.id == chosenID
        return Button {
            chosenID = tier.id
        } label: {
            VStack(spacing: 6) {
                Text(store.price(for: tier)).font(.headline)
                Text(tier.name).font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 72)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(isChosen ? Color.accentColor.opacity(0.12) : Color(.secondarySystemGroupedBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(isChosen ? Color.accentColor : .clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    // MARK: - After supporting

    private func thanks(_ transaction: StoreKit.Transaction) -> some View {
        List {
            Section {
                VStack(spacing: 12) {
                    RingToHeart(animate: justSupported)
                        .frame(width: 120, height: 120)
                    Text("Thank you!").font(.title.bold())
                    Text("You're a Centre Supporter.")
                        .foregroundStyle(.secondary)
                    Text("SUPPORTER")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.accentColor.opacity(0.15)))
                        .foregroundStyle(.tint)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }

            Section {
                ForEach(Self.extras, id: \.name) { extra in
                    LabeledContent {
                        Text("Coming soon").font(.caption).foregroundStyle(.secondary)
                    } label: {
                        Label(extra.name, systemImage: extra.icon)
                    }
                }
            } header: {
                Text("Your extras")
            } footer: {
                let tier = SupporterStore.tiers.first { $0.id == transaction.productID }
                Text(
                    "Supported with \(tier.map(store.price(for:)) ?? "a purchase") on "
                    + transaction.purchaseDate.formatted(date: .abbreviated, time: .omitted)
                    + ". Extras unlock here as they're released, and come back on a new iPhone with Restore Purchases."
                )
            }
        }
    }
}

// The icon's ring closes, then turns into a heart (about 3 seconds,
// plays once, a haptic on the beat). Reduce Motion shows the heart.
private struct RingToHeart: View {
    let animate: Bool

    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    @State private var ringProgress: CGFloat = 0.85
    @State private var showHeart = true
    @State private var beat = 0

    var body: some View {
        ZStack {
            Circle()
                .trim(from: 0, to: ringProgress)
                .stroke(Color.centreGreen, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                .rotationEffect(.degrees(20))
                .opacity(showHeart ? 0 : 1)
                .scaleEffect(showHeart ? 0.6 : 1)
            Image(systemName: "heart.fill")
                .resizable()
                .scaledToFit()
                .foregroundStyle(.tint)
                .padding(18)
                .opacity(showHeart ? 1 : 0)
                .scaleEffect(showHeart ? 1 : 0.4)
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: beat)
        .accessibilityHidden(true)
        .task(id: animate) {
            guard animate, !reduceMotion else { return }
            showHeart = false
            ringProgress = 0
            withAnimation(.easeInOut(duration: 1.2)) { ringProgress = 1 }
            try? await Task.sleep(for: .seconds(1.4))
            withAnimation(.spring(response: 0.45, dampingFraction: 0.55)) { showHeart = true }
            beat += 1
        }
    }
}
