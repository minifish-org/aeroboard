#if os(iOS) && canImport(StoreKitTest) && !SWIFT_PACKAGE
    import StoreKit
    import StoreKitTest
    import XCTest

    /// Xcode's local StoreKit session uses the checked-in test catalog. No
    /// account, sandbox credentials or App Store Connect product is required.
    @MainActor
    final class GameStoreTests: XCTestCase {
        private func session(keepHistory: Bool = false) throws -> SKTestSession {
            try XCTSkipUnless(
                Bundle.main.bundleIdentifier == "org.minifish.aeroboard.testing",
                "Use scripts/test-ios.sh purchase with the isolated app host.")
            let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "AeroBoard", withExtension: "storekit"))
            let session = try SKTestSession(contentsOf: url)
            session.resetToDefaultState()
            session.disableDialogs = true
            if !keepHistory { session.clearTransactions() }
            return session
        }

        private func wait(_ shop: GameStore, for access: GameAccess) async throws {
            for _ in 0..<100 {
                if shop.access == access { return }
                try await Task.sleep(for: .milliseconds(80))
            }
            XCTAssertEqual(shop.access, access)
        }

        private func purchase(_ product: Product) async throws -> Product.PurchaseResult {
            do {
                return try await product.purchase()
            } catch {
                XCTFail("Local purchase failed: \(error) / \(error as NSError)")
                throw error
            }
        }

        func testLocalCatalog() async throws {
            let session = try session()
            defer { session.clearTransactions() }
            let shop = GameStore()
            await shop.loadPrice()
            let product = try XCTUnwrap(shop.product)
            XCTAssertEqual(product.id, GameStore.productID)
            XCTAssertEqual(product.type, .nonConsumable)
            XCTAssertEqual(product.price, Decimal(299) / 100)
            XCTAssertTrue((2...30).contains(product.displayName.count))
            XCTAssertTrue((1...45).contains(product.description.count))
            XCTAssertFalse(product.displayPrice.isEmpty)
            XCTAssertTrue(session.allTransactions().isEmpty)
        }

        func testBuyReopenRestoreAndRefund() async throws {
            let session = try session()
            defer { session.clearTransactions() }
            let shop = GameStore()
            let listener = Task { await shop.observe() }
            defer { listener.cancel() }
            await shop.refresh()
            XCTAssertEqual(shop.access, .free)
            await shop.loadPrice()
            _ = try XCTUnwrap(shop.product)
            await shop.buy { _ in .userCancelled }
            XCTAssertEqual(shop.access, .free)
            XCTAssertTrue(shop.message.isEmpty)
            await shop.buy { _ in throw StoreKitError.networkError(URLError(.notConnectedToInternet)) }
            XCTAssertEqual(shop.access, .free)
            XCTAssertFalse(shop.message.isEmpty)
            await shop.buy(using: purchase)
            XCTAssertEqual(shop.access, .full, shop.message)
            XCTAssertFalse(shop.busy)
            await shop.buy { _ in
                XCTFail("Already owns the game")
                return .userCancelled
            }
            let reopened = GameStore()
            guard case .verified(let saved) = await Transaction.latest(for: GameStore.productID) else {
                return XCTFail("Local StoreKit session did not return a signed transaction.")
            }
            XCTAssertNil(saved.revocationDate)
            XCTAssertEqual(saved.environment, .xcode)
            await reopened.refresh()
            XCTAssertEqual(reopened.access, .full)
            let restored = GameStore()
            await restored.restore()
            XCTAssertEqual(restored.access, .full, restored.message)
            let purchases = session.allTransactions()
            XCTAssertEqual(purchases.count, 1)
            let item = try XCTUnwrap(purchases.first)
            try session.refundTransaction(identifier: item.identifier)
            try await wait(shop, for: .free)
            await reopened.refresh()
            XCTAssertEqual(reopened.access, .free)
        }

        func testPendingPurchaseRequiresApproval() async throws {
            let session = try session()
            defer {
                session.askToBuyEnabled = false
                session.clearTransactions()
            }
            session.askToBuyEnabled = true
            let shop = GameStore()
            let updates = Task { await shop.observe() }
            defer { updates.cancel() }
            await shop.loadPrice()
            await shop.buy(using: purchase)
            XCTAssertEqual(shop.access, .free)
            XCTAssertTrue(shop.message.contains("approval"), shop.message)
            let request = try XCTUnwrap(session.allTransactions().first)
            try session.approveAskToBuyTransaction(identifier: request.identifier)
            try await wait(shop, for: .full)
            XCTAssertTrue(shop.message.isEmpty)
        }

        func testRefundFromUI() async throws {
            try XCTSkipUnless(ProcessInfo.processInfo.environment["AEROBOARD_CHECKOUT"] == "1")
            let session = try session(keepHistory: true)
            defer { session.clearTransactions() }
            let items = session.allTransactions()
            XCTAssertEqual(items.count, 1)
            let item = try XCTUnwrap(items.first)
            XCTAssertEqual(item.productIdentifier, GameStore.productID)
            let shop = GameStore()
            let listener = Task { await shop.observe() }
            defer { listener.cancel() }
            try await wait(shop, for: .full)
            try session.refundTransaction(identifier: item.identifier)
            try await wait(shop, for: .free)
        }
    }
#endif
