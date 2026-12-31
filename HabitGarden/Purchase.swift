import StoreKit
import SwiftUI

extension GardenStore {
    static let unlockID = "com.hgsldswk.habitgarden.unlock"

    func listenForPurchases() async {
        guard !isDemo else { return }
        for await verification in StoreKit.Transaction.updates {
            guard !Task.isCancelled else { return }
            if case .verified(let transaction) = verification, transaction.productID == Self.unlockID {
                await refreshEntitlements()
                await transaction.finish()
            }
        }
    }

    enum Entitlement { case unlocked, unverified, absent }

    @discardableResult
    func refreshEntitlements() async -> Entitlement {
        guard !isDemo else { return isPro ? .unlocked : .absent }
        var state = Entitlement.absent
        for await result in StoreKit.Transaction.currentEntitlements {
            switch result {
            case .verified(let transaction) where transaction.productID == Self.unlockID &&
                transaction.productType == .nonConsumable && transaction.revocationDate == nil:
                state = .unlocked
            case .unverified(let transaction, _) where transaction.productID == Self.unlockID:
                if state != .unlocked { state = .unverified }
            default: break
            }
        }
        if state != .unverified, isPro != (state == .unlocked) { setPro(state == .unlocked) }
        return state
    }

    func loadPrice() async {
        guard !isDemo, product == nil else { return }
        do {
            product = try await Product.products(for: [Self.unlockID]).first { $0.type == .nonConsumable }
        } catch { product = nil }
        if product == nil { purchaseMessage = L("暂时无法读取价格，请稍后重试。") }
    }

    func purchase(restore: Bool) async {
        guard !purchasing && !isDemo else { return }
        purchasing = true
        retryVerification = false
        purchaseMessage = nil
        defer { purchasing = false }
        do {
            if restore {
                try await AppStore.sync()
                switch await refreshEntitlements() {
                case .unlocked: purchaseMessage = L("购买已恢复")
                case .unverified:
                    retryVerification = true
                    purchaseMessage = L("购买验证失败，请稍后恢复购买。")
                case .absent: purchaseMessage = L("没有找到可恢复的购买。")
                }
                return
            }
            await loadPrice()
            guard let product else { return }
            switch try await product.purchase() {
            case .success(.verified(let transaction)):
                guard transaction.productID == Self.unlockID, transaction.revocationDate == nil else {
                    purchaseMessage = L("购买验证失败，请稍后恢复购买。")
                    return
                }
                setPro(true)
                await transaction.finish()
            case .success(.unverified(_, _)):
                purchaseMessage = L("购买验证失败，请稍后恢复购买。")
            case .pending:
                purchaseMessage = L("正在等待购买批准。")
            case .userCancelled: break
            @unknown default: purchaseMessage = L("请稍后再试。")
            }
        } catch { purchaseMessage = L("无法完成购买或恢复，请稍后重试。") }
    }
}

struct PaywallView: View {
    @EnvironmentObject private var store: GardenStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    private var price: String {
        if store.isDemo { return "US$3.99" }
        return store.product?.displayPrice ?? L("查看价格")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Text(L("让花园尽情生长"))
                        .font(.largeTitle.bold())
                        .foregroundStyle(Palette.ink)
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                    GardenImage("hero_garden")
                        .aspectRatio(1.5, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .padding(8)
                        .gardenSurface(radius: 21)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 10) {
                        benefit("action_add", L("不限习惯和分组"))
                        benefit("nav_garden", L("解锁全部 12 种植物"))
                        benefit("nav_today", L("全部桌面和锁屏小组件"))
                        benefit("nav_stats", L("生成并分享每月花园报告"))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .gardenCard()
                    Text(L("免费版包含 3 个习惯、1 个分组、3 种植物和小号组件。"))
                        .font(.footnote).foregroundStyle(Palette.muted)
                        .multilineTextAlignment(.center)
                    if typeSize.isAccessibilitySize { purchaseBlock }
                }
                .frame(maxWidth: 520).padding(20).frame(maxWidth: .infinity)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !typeSize.isAccessibilitySize {
                    purchaseBlock
                        .frame(maxWidth: 520).padding(.horizontal, 20).padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                        .background(Palette.paper.opacity(0.96))
                }
            }
            .gardenBackground()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark.circle.fill").font(.title2)
                            .foregroundStyle(Palette.muted)
                    }.accessibilityLabel(L("关闭")).accessibilityIdentifier("closePaywall")
                }
            }
        }
        .tint(store.accent)
        .onChange(of: store.isPro) { _, unlocked in if unlocked { dismiss() } }
        .task {
            store.purchaseMessage = nil
            await store.loadPrice()
        }
    }

    private var purchaseBlock: some View {
        VStack(spacing: 6) {
            Button {
                Task { await store.purchase(restore: false) }
            } label: {
                Text(LF("一次买断 · %@", price)).font(.headline)
                    .foregroundStyle(Palette.paper)
                    .frame(maxWidth: .infinity).padding(.vertical, 9)
            }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
            .accessibilityIdentifier("unlock")
            .disabled(store.purchasing)
            Text(L("永久使用，无订阅")).font(.footnote).foregroundStyle(Palette.muted)
            Button(L("恢复购买")) { Task { await store.purchase(restore: true) } }
                .disabled(store.purchasing)
            if store.purchasing { ProgressView() }
            if let message = store.purchaseMessage { Text(message).font(.footnote) }
        }
    }

    private func benefit(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 14) {
            GardenImage(icon).scaledToFit().frame(width: 29, height: 29)
                .accessibilityHidden(true)
            Text(text).font(.body.weight(.semibold)).foregroundStyle(Palette.ink)
        }
    }
}
