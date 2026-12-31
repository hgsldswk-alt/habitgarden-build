import SwiftUI
import UIKit

struct MonthlyReportView: View {
    let date: Date
    @EnvironmentObject private var store: GardenStore
    @Environment(\.dismiss) private var dismiss
    @State private var picture: UIImage?
    @State private var imageDescription = ""
    @State private var failed = false
    @State private var message: String?
    @State private var saving = false
    @State private var saved = false

    private var unlocked: Bool { Limits.canShareReport(pro: store.isPro) || store.isDemo }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if !unlocked {
                        Button(L("解锁花园月报")) {
                            dismiss()
                            store.showPaywall = true
                        }
                        .buttonStyle(.borderedProminent)
                    } else if let picture {
                        Image(uiImage: picture)
                            .resizable().scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                            .shadow(color: .black.opacity(0.12), radius: 12, y: 6)
                            .accessibilityLabel(imageDescription)
                            .accessibilityIdentifier("report.image")
                        actions(picture)
                        if let message {
                            Text(message).font(.footnote).foregroundStyle(Palette.muted)
                        }
                    } else if failed {
                        Text(L("生成月报失败。"))
                        Button(L("重试")) { render() }
                    } else {
                        ProgressView()
                    }
                }
                .padding(20)
                .frame(maxWidth: 510)
                .frame(maxWidth: .infinity)
            }
            .gardenBackground()
            .navigationTitle(L("花园月报"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("完成")) { dismiss() }
                }
            }
            .task(id: unlocked) { if unlocked { render() } }
        }
    }

    private func actions(_ image: UIImage) -> some View {
        VStack(spacing: 12) {
            ShareLink(item: Image(uiImage: image),
                      preview: SharePreview(Text(L("花园月报")), image: Image(uiImage: image))) {
                Label(L("分享月报图"), systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            Button {
                guard !store.isDemo else { return }
                saving = true
                Task {
                    defer { saving = false }
                    do {
                        try await PhotoAlbum.save(image)
                        saved = true
                        message = nil
                    } catch {
                        message = error.localizedDescription
                    }
                }
            } label: {
                Label(saved ? L("已存进相册") : L("存进相册"),
                      systemImage: saved ? "checkmark.circle.fill" : "square.and.arrow.down")
                    .frame(maxWidth: .infinity)
            }
            .disabled(saved || saving)
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
        .font(.headline)
    }

    @MainActor
    private func render() {
        let calendar = store.calendar
        let range = ReviewPeriod.month.range(at: date, in: calendar)
        let title = ReviewPeriod.month.label(range, in: calendar)
        let summary = ReviewSummary(habits: store.habits, date: date, period: .month,
                                    today: store.today, calendar: calendar)
        picture = ReportCard(title: title, month: calendar.component(.month, from: date), summary: summary).render()
        failed = picture == nil
        var labels = [title, L("完成率") + " " + summary.percent,
                      LF("完成 %d 次", summary.visits), LF("打卡 %d 天", summary.activeDays)]
        if let best = summary.best { labels.append(L("最稳的习惯") + " " + best.habit.name) }
        imageDescription = labels.joined(separator: " · ")
    }
}

struct ReportCard: View {
    let title: String
    let month: Int
    let summary: ReviewSummary

    init(title: String, month: Int, summary: ReviewSummary) {
        self.title = title
        self.month = month
        self.summary = summary
    }

    @MainActor
    func render() -> UIImage? {
        let card = self.environment(\.displayScale, 3)
            .environment(\.colorScheme, .light)
            .environment(\.dynamicTypeSize, .large)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3
        renderer.isOpaque = true
        return renderer.uiImage
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 2) {
                Text(L("花园月报")).font(.system(size: 23, weight: .heavy, design: .rounded))
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.muted)
            }
            .lineLimit(1).minimumScaleFactor(0.68)
            .padding(.horizontal, 22)
            .frame(height: 68)
            landscape
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                .padding(7)
                .gardenSurface(radius: 20)
            HStack(alignment: .top, spacing: 6) {
                score(summary.percent, L("完成率"))
                score(String(summary.visits), L("完成次数"))
                score(String(summary.activeDays), L("打卡天数"))
            }
            .padding(.horizontal, 12)
            .frame(height: 82)
            highlight
            HStack(spacing: 6) {
                GardenImage("nav_today").scaledToFit().frame(width: 21, height: 21)
                Text(L("打卡小花园"))
            }
            .font(.system(size: 14, weight: .bold, design: .rounded))
            .frame(height: 50)
        }
        .frame(width: 360, height: 450)
        .foregroundStyle(Palette.ink)
        .background(Palette.paper)
    }

    private typealias Spot = (x: CGFloat, inset: CGFloat, side: CGFloat)

    private func spots(_ count: Int) -> [Spot] {
        switch count {
        case 1: return [(0, 9, 144)]
        case 2: return [(-62, 10, 134), (62, 16, 123)]
        case 3: return [(0, 7, 135), (-96, 22, 109), (96, 22, 109)]
        case 4: return [(-41, 7, 121), (41, 8, 116), (-111, 26, 94), (111, 26, 94)]
        default: return [(0, 6, 129), (-74, 31, 108), (74, 31, 108), (-121, 9, 74), (121, 9, 74)]
        }
    }

    private var landscape: some View {
        let plants = Array(summary.results.prefix(5))
        let positions = spots(plants.count)
        return ZStack(alignment: .bottom) {
            GardenBackdrop(month: month)
            ForEach(plants.indices, id: \.self) { index in
                let habit = plants[index].habit
                let position = positions[index]
                PlantArt(kind: habit.plant, stage: habit.stage, pot: plants[index].pot)
                    .frame(width: position.side, height: position.side)
                    .offset(x: position.x, y: -position.inset)
                    .zIndex(100 - Double(position.inset))
            }
        }
        .frame(width: 320, height: 164)
        .clipped()
    }

    private func score(_ number: String, _ caption: String) -> some View {
        VStack(spacing: 4) {
            Text(number).font(.system(size: 26, weight: .heavy, design: .rounded))
                .foregroundStyle(Palette.colors[0])
            Text(caption).font(.system(size: 12, weight: .medium))
        }
        .lineLimit(1).minimumScaleFactor(0.65)
        .frame(maxWidth: .infinity)
    }

    private var highlight: some View {
        HStack(spacing: 12) {
            if let best = summary.best {
                PlantArt(kind: best.habit.plant, stage: best.habit.stage, pot: best.pot)
                    .frame(width: 47, height: 47)
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("最稳的习惯")).font(.system(size: 12, weight: .medium))
                    Text(best.habit.name).font(.system(size: 17, weight: .bold))
                        .lineLimit(2).minimumScaleFactor(0.7)
                }
                Spacer(minLength: 0)
                Text(ReviewSummary.percent(best.metrics))
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(Palette.colors[0]).fixedSize()
            } else {
                GardenImage("nav_today").scaledToFit().frame(width: 32, height: 32)
                Text(L("给下一次发芽留点时间")).font(.headline).lineLimit(2).minimumScaleFactor(0.8)
            }
        }
        .padding(.horizontal, 18)
        .frame(width: 334, height: 72)
        .gardenSurface(radius: 18)
    }
}
