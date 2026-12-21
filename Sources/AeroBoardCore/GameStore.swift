#if os(iOS)
    import Observation
    import StoreKit

    /// One non-consumable, owned by the local App Store account. The App Store's
    /// signed on-device entitlements are the only persistent source of access.
    @MainActor @Observable
    final class GameStore {
        nonisolated static let productID = "org.minifish.aeroboard.full"
        private(set) var access = GameAccess.free
        private(set) var product: Product?
        private(set) var loading = false
        private(set) var busy = false
        private(set) var message = ""
        @ObservationIgnored private var revision = 0
        @ObservationIgnored var onChange: ((GameAccess) -> Void)?

        /// The app root owns this task. Cancellation ends the sequence on teardown.
        /// Begin listening while reading the initial state, including Ask to Buy
        /// approvals, refunds and purchases on another device.
        func observe() async {
            async let initial: Void = refresh()
            for await result in Transaction.updates {
                guard !Task.isCancelled else { break }
                await receive(result)
            }
            await initial
        }

        func refresh() async {
            revision += 1
            let request = revision
            // There is exactly one permanent unlock. Look up its signed transaction
            // directly, including a revocation if the App Store refunded it.
            let result = await Transaction.latest(for: Self.productID)
            guard !Task.isCancelled, request == revision else { return }
            if case .verified(let transaction) = result, Self.isPack(transaction), transaction.revocationDate == nil {
                setAccess(.full)
            } else {
                setAccess(.free)
            }
        }

        private static func isPack(_ transaction: Transaction) -> Bool {
            transaction.productID == productID && transaction.productType == .nonConsumable
        }

        private func setAccess(_ value: GameAccess) {
            guard access != value else { return }
            access = value
            message = ""
            onChange?(value)
        }

        private func receive(_ result: VerificationResult<Transaction>) async {
            guard case .verified(let transaction) = result else {
                message = String(localized: "The App Store couldn’t verify this purchase. Try restoring purchases.")
                return
            }
            guard Self.isPack(transaction) else { return }
            // A stale opening scan must not overwrite a newer purchase or refund.
            revision += 1
            if transaction.revocationDate == nil {
                setAccess(.full)
            } else {
                await refresh()
            }
            await transaction.finish()
        }

        /// Only the purchase sheet requests a localized price. Reversi, joining a
        /// game and reopening a save never wait for the product catalog.
        func loadPrice() async {
            guard !loading, access == .free else { return }
            loading = true
            defer { loading = false }
            do {
                let products = try await Product.products(for: [Self.productID])
                guard !Task.isCancelled else { return }
                product = products.first { $0.id == Self.productID && $0.type == .nonConsumable }
            } catch {
                if !Task.isCancelled { product = nil }
            }
        }

        func buy(using purchase: @MainActor (Product) async throws -> Product.PurchaseResult) async {
            guard !busy, access == .free, let product else { return }
            guard AppStore.canMakePayments else {
                message = String(localized: "Purchases are restricted on this device.")
                return
            }
            busy = true
            message = ""
            defer { busy = false }
            do {
                switch try await purchase(product) {
                case .success(let result): await receive(result)
                case .pending: message = String(localized: "Waiting for approval. You can keep playing.")
                case .userCancelled: break
                @unknown default: message = String(localized: "Check your purchase with the App Store.")
                }
            } catch StoreKitError.userCancelled {
                return
            } catch {
                message = String(localized: "The purchase couldn’t be completed. Check your connection and try again.")
            }
        }

        /// Only a user-initiated restore may prompt for the App Store account.
        func restore() async {
            guard !busy else { return }
            busy = true
            message = ""
            defer { busy = false }
            do {
                try await AppStore.sync()
                await refresh()
                if access == .free { message = String(localized: "No purchase was found for this Apple Account.") }
            } catch StoreKitError.userCancelled {
                return
            } catch {
                message = String(localized: "Couldn’t restore purchases. Check your connection and try again.")
            }
        }
    }
#endif
