import DeckCore
import StoreKit
import SwiftUI

/// 구독 상태. 구매 기록은 Apple 계정에 있어 로그인이 따로 없고, 같은 계정의 다른 아이폰에서도 그대로 열린다.
@MainActor
final class Store: ObservableObject {
    static let productIDs = ["kr.macpyeon.deck.unlimited.yearly", "kr.macpyeon.deck.unlimited.monthly"]

    /// 구독 중이면 끝나는 때. 아니면 nil.
    @Published private(set) var until: Date?
    /// 구독 중이거나 끝난 것이 확인될 때마다 불린다.
    var onUpdate: ((Date?) -> Void)?
    private var updates: Task<Void, Never>?
    private var daily: Task<Void, Never>?

    func start() {
        guard updates == nil else { return refresh() }
        updates = Task { [weak self] in
            for await update in Transaction.updates {
                if case .verified(let transaction) = update { await transaction.finish() }
                await self?.check()
            }
        }
        // 화면을 며칠씩 켜 두어도 갱신된 날짜를 맥에 알린다.
        daily = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(86_400))
                await self?.check()
            }
        }
        refresh()
    }

    func refresh() { Task { await check() } }

    /// 이 아이폰에서 방금 산 것은 Transaction.updates로 오지 않아 구매 화면에서 직접 받는다.
    func finish(_ result: Result<Product.PurchaseResult, Error>) async {
        if case .success(.success(.verified(let transaction))) = result { await transaction.finish() }
        await check()
    }

    private func check() async {
        var latest: Date?
        for await entitlement in Transaction.currentEntitlements {
            guard case .verified(let transaction) = entitlement, Self.productIDs.contains(transaction.productID),
                  transaction.revocationDate == nil, let end = transaction.expirationDate else { continue }
            // 결제 유예 기간에는 끝나는 때가 이미 지났어도 구독 중으로 온다.
            latest = max(latest ?? .distantPast, end, Date().addingTimeInterval(86_400))
        }
        until = latest
        // 구매 기록이 아예 안 보이면 산 적이 없거나 잠시 못 불러온 것이다. 끝났다고 알리지 않고 맥이 아는 날짜에 맡긴다.
        if latest == nil {
            var found = false
            for id in Self.productIDs { if await Transaction.latest(for: id) != nil { found = true } }
            guard found else { return }
        }
        onUpdate?(latest)
    }
}

/// 칸을 다 썼거나 잠긴 버튼을 눌렀을 때. 가격, 구매, 구매 복원은 StoreKit이 그린다.
struct SubscribeSheet: View {
    @ObservedObject var store: Store
    let layout: DeckLayout
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SubscriptionStoreView(productIDs: Store.productIDs) {
            VStack(spacing: 12) {
                Image(systemName: "square.grid.3x2.fill").font(.system(size: 44)).foregroundStyle(.tint)
                Text("버튼을 제한 없이").font(.title.bold())
                Text("무료로는 \(layout.slots ?? Deck.freeSlots)칸까지 쓸 수 있어요.\n구독하면 버튼, 폴더, 페이지를 마음껏 늘릴 수 있어요.")
                Text("구독이 끝나도 버튼은 지워지지 않아요. 앞의 \(layout.slots ?? Deck.freeSlots)개는 계속 쓸 수 있어요.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .padding(24)
        }
        .storeButton(.visible, for: .restorePurchases)
        .subscriptionStorePolicyDestination(
            url: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!, for: .termsOfService)
        .onInAppPurchaseCompletion { _, result in await store.finish(result) }
        .onChange(of: store.until) { _, until in if until != nil { dismiss() } }
    }
}
