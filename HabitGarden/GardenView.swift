import SwiftUI
import Photos

private extension View {
    func framedGarden() -> some View {
        clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
            .padding(8)
            .gardenSurface(radius: 23)
    }
}

@MainActor
enum PhotoAlbum {
    static func save(_ image: UIImage) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw GardenFailure.permissions }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                _ = PHAssetChangeRequest.creationRequestForAsset(from: image)
            }
        } catch { throw GardenFailure.save }
    }
}

struct GardenView: View {
    @EnvironmentObject private var store: GardenStore
    @Environment(\.dynamicTypeSize) private var dynamicType
    @State private var selected: UUID?
    @State private var share = false
    @State private var add = false

    var body: some View {
        GeometryReader { proxy in
            let width = min(620, proxy.size.width - 16, max(274, (proxy.size.height - 98) * 2 / 3))
            ScrollView {
                VStack(spacing: 12) {
                    header.padding(.horizontal, 8)
                    if store.habits.isEmpty {
                        ZStack(alignment: .bottom) {
                            GardenBackdrop(month: store.calendar.component(.month, from: store.today))
                            PlantArt(kind: .sunflower, stage: 0).frame(height: 144).padding(.bottom)
                        }
                        .frame(height: 245)
                        .framedGarden()
                        Text(L("每添加一个习惯，就种下一颗种子。")).foregroundStyle(Palette.muted)
                        Button { add = true } label: {
                            Label(L("添加习惯"), systemImage: "plus").frame(maxWidth: .infinity)
                        }.buttonStyle(.borderedProminent).controlSize(.large)
                    } else {
                        GardenScene(habits: store.habits) { selected = $0.id }
                    }
                    HStack {
                        if !store.habits.isEmpty {
                            Text(L("轻点植物查看打卡记录"))
                                .font(.footnote).foregroundStyle(Palette.muted)
                        }
                        Spacer()
                        Button { share = true } label: {
                            Label(L("分享花园"), systemImage: "square.and.arrow.up")
                                .font(.subheadline.bold()).frame(minHeight: 44)
                        }
                        .disabled(store.habits.isEmpty)
                        .accessibilityIdentifier("garden.share")
                    }.padding(.horizontal, 8)
                    growth
                }
                .frame(width: max(1, width)).padding(.vertical, 8)
                .frame(maxWidth: .infinity)
            }
        }
        .foregroundStyle(Palette.ink)
        .gardenBackground()
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $selected) { id in DetailView(id: id) }
        .sheet(isPresented: $share) { GardenShare() }
        .sheet(isPresented: $add) { TemplatesView() }
    }

    private var header: some View {
        let layout = dynamicType.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 6))
        return layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(L("我的花园"))
                    .font(.system(.largeTitle, design: .rounded, weight: .heavy))
                    .accessibilityAddTraits(.isHeader)
                Text([LF("%d 株植物", store.habits.count),
                      LF("%d 株开花", store.habits.filter { $0.stage >= 3 }.count)].joined(separator: " · "))
                    .font(.headline.bold())
            }
            .lineLimit(dynamicType.isAccessibilitySize ? 2 : 1)
            .minimumScaleFactor(0.65)
            .frame(maxWidth: .infinity, alignment: .leading)
            FlowerBalance()
        }
    }

    private var growth: some View {
        let first = store.habits.first
        let columns = Array(repeating: GridItem(.flexible(minimum: 0), spacing: 4),
                            count: dynamicType.isAccessibilitySize ? 2 : 5)
        return VStack(alignment: .leading, spacing: 10) {
            Text(L("成长日历")).font(.headline)
            LazyVGrid(columns: columns, alignment: .center, spacing: 12) {
                ForEach(Habit.growthThresholds.indices, id: \.self) { index in
                    VStack(spacing: 5) {
                        PlantArt(kind: first?.plant ?? .sunflower, stage: index,
                                 pot: first?.pot(at: 0) ?? .porcelain, thumbnail: true)
                            .frame(maxHeight: 90)
                        Text(Habit.stageTitles[index]).font(.caption.bold())
                            .multilineTextAlignment(.center).minimumScaleFactor(0.72)
                        Text("\(Habit.growthThresholds[index])⁺").font(.caption.monospacedDigit())
                    }.frame(maxWidth: .infinity)
                }
            }
            Text(L("每达成一天目标，累计一次成长。")).font(.footnote).foregroundStyle(Palette.muted)
            Text(L("完成今天的全部习惯可领 3 朵小花，请假不计入。"))
                .font(.footnote).foregroundStyle(Palette.muted)
        }.gardenCard()
    }
}

private struct GardenShare: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: GardenStore
    @State private var image: UIImage?
    @State private var status: String?
    @State private var saving = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let image {
                        Image(uiImage: image).resizable().scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 22))
                            .accessibilityLabel(L("我的花园"))
                        ShareLink(item: Image(uiImage: image),
                                  preview: SharePreview(Text(L("我的花园")), image: Image(uiImage: image))) {
                            Label(L("分享花园"), systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                        }.buttonStyle(.borderedProminent).controlSize(.large)
                        Button {
                            saving = true
                            Task {
                                defer { saving = false }
                                do {
                                    try await PhotoAlbum.save(image)
                                    status = L("已存进相册")
                                } catch { status = error.localizedDescription }
                            }
                        } label: {
                            Label(L("存进相册"), systemImage: "square.and.arrow.down").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered).controlSize(.large).disabled(store.isDemo || saving)
                    } else if status == nil { ProgressView() }
                    if let status { Text(status).font(.footnote) }
                }.frame(maxWidth: 520).padding().frame(maxWidth: .infinity)
            }
            .gardenBackground()
            .navigationTitle(L("分享花园")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(L("完成")) { dismiss() } }
            }
            .task { render() }
        }
    }

    @MainActor private func render() {
        let wide = store.habits.count > 24
        let content = VStack(spacing: 16) {
            Text(L("打卡把花园种出来"))
                .font(.system(.title, design: .rounded, weight: .heavy))
                .multilineTextAlignment(.center)
            GardenScene(habits: store.habits)
            HStack {
                GardenImage("nav_today").scaledToFit().frame(width: 22, height: 22)
                Text(L("打卡小花园")).bold()
                Spacer()
                Text(store.today.formatted(date: .abbreviated, time: .omitted))
            }.font(.subheadline)
        }
        .padding(20).frame(width: wide ? 680 : 400)
        .foregroundStyle(Palette.ink).background(Palette.paper)
        .environment(\.colorScheme, .light).environment(\.dynamicTypeSize, .large)
        let renderer = ImageRenderer(content: content)
        var height: CGFloat = 0
        renderer.render { size, _ in height = size.height }
        renderer.scale = min(3, 12000 / max(1, height))
        renderer.isOpaque = true
        image = renderer.uiImage
        if image == nil { status = GardenFailure.tooLarge.localizedDescription }
    }
}
