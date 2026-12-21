#if os(iOS)
    import StoreKit
    import SwiftUI

    struct UnlockSheet: View {
        @Environment(\.dismiss) private var dismiss
        @Environment(\.purchase) private var purchase
        let shop: GameStore

        var body: some View {
            VStack(spacing: 12) {
                HStack {
                    Text(
                        shop.access == .full
                            ? String(localized: "All games unlocked") : String(localized: "Unlock both games")
                    )
                    .font(.display(25)).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 5)
                    Button {
                        dismiss()
                    } label: {
                        Text("Done").frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(Press()).font(.label(17)).foregroundStyle(Color.pine)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("Close purchase")
                }
                ScrollView {
                    VStack(spacing: 18) {
                        HStack(spacing: 10) {
                            Cover(kind: .fleet).aspectRatio(1.5, contentMode: .fit)
                            Cover(kind: .route).aspectRatio(1.5, contentMode: .fit)
                        }
                        .allowsHitTesting(false)
                        VStack(alignment: .leading, spacing: 12) {
                            benefit(
                                "person.3.fill",
                                String(localized: "Invite friends to Fleet Duel and AeroRoute. They join for free."))
                            benefit("ipad", String(localized: "Play AeroRoute with 2–4 people on one device."))
                        }
                        if shop.access == .full {
                            ActionButton(title: String(localized: "Start playing"), symbol: "checkmark") { dismiss() }
                        } else {
                            actions
                        }
                    }
                    .padding(.bottom, 12)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .padding(20)
            .foregroundStyle(Color.ink)
            .background(Color.paper.ignoresSafeArea())
            .preferredColorScheme(.light)
            .presentationDetents([.height(540), .large])
            .task { await shop.loadPrice() }
        }

        private func benefit(_ icon: String, _ text: String) -> some View {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: icon).foregroundStyle(Color.pine)
                    .font(.label(18)).frame(width: 26).accessibilityHidden(true)
                Text(text).font(.system(size: 16, weight: .medium))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }

        private var actions: some View {
            VStack(spacing: 9) {
                if !shop.message.isEmpty {
                    Text(shop.message).font(.label(14)).multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if shop.busy || shop.loading {
                    ProgressView(
                        shop.busy ? String(localized: "Checking purchase…") : String(localized: "Getting price…")
                    )
                    .frame(minHeight: 48)
                } else if let product = shop.product {
                    ActionButton(title: String(localized: "Buy once · \(product.displayPrice)"), symbol: "lock.open") {
                        Task { await shop.buy { try await purchase($0) } }
                    }
                } else {
                    Text("The App Store is unavailable. Reversi and invitations still work.")
                        .multilineTextAlignment(.center).font(.label(14))
                        .fixedSize(horizontal: false, vertical: true)
                    ActionButton(title: String(localized: "Try again"), symbol: "arrow.clockwise") {
                        Task { await shop.loadPrice() }
                    }
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 20) { links }
                    VStack(spacing: 0) { links }
                }
            }
        }

        @ViewBuilder private var links: some View {
            Button {
                Task { await shop.restore() }
            } label: {
                Text("Restore purchases").font(.label(15)).frame(minHeight: 44)
            }
            .buttonStyle(Press()).foregroundStyle(Color.pine).disabled(shop.busy)
            .accessibilityIdentifier("Restore purchases")
            PrivacyButton()
        }
    }
#endif
