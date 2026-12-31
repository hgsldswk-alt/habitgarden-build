import SwiftUI
import ImageIO
import UniformTypeIdentifiers
import UIKit

enum PhotoCodec {
    static func jpeg(_ data: Data) -> Data? {
        guard let image = thumbnail(data, pixels: 1600) else { return nil }
        let buffer = NSMutableData()
        guard let output = CGImageDestinationCreateWithData(
            buffer as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil
        ) else { return nil }
        let properties = [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary
        CGImageDestinationAddImage(output, image, properties)
        guard CGImageDestinationFinalize(output) else { return nil }
        return buffer as Data
    }

    static func thumbnail(_ data: Data, pixels: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

struct PhotoStamp: Identifiable {
    let key: String
    let name: String
    var id: String { key }
    var title: String {
        Day.date(key, Day.calendar(firstWeekday: 2))?.formatted(date: .long, time: .omitted) ?? key
    }

    static func entries(for habit: Habit, calendar _: Calendar) -> [PhotoStamp] {
        habit.logs.compactMap { key, log -> PhotoStamp? in
            guard let name = log.photo else { return nil }
            return PhotoStamp(key: key, name: name)
        }.sorted { $0.key > $1.key }
    }
}

struct PhotoStrip: View {
    let habit: Habit
    @EnvironmentObject private var store: GardenStore
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let items = PhotoStamp.entries(for: habit, calendar: store.calendar)
        NavigationLink {
            PhotoTimeline(id: habit.id)
        } label: {
            HStack(spacing: 10) {
                HabitBadge(icon: "📷").frame(width: 28, height: 28).accessibilityHidden(true)
                Text(L("照片时间线")).font(.subheadline.bold())
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if !typeSize.isAccessibilitySize {
                    HStack(spacing: -7) {
                        ForEach(items.prefix(3)) { item in
                            TimelineImage(name: item.name, size: .strip)
                                .frame(width: 34, height: 34)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .overlay { RoundedRectangle(cornerRadius: 10).stroke(Palette.card, lineWidth: 2) }
                        }
                    }
                    .accessibilityHidden(true)
                }
                Text(String(items.count)).font(.subheadline.monospacedDigit())
                Image(systemName: "chevron.right").font(.caption.bold())
            }
            .frame(minHeight: 44)
            .foregroundStyle(store.accent)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("detail.timeline")
    }
}

private struct PhotoTimeline: View {
    let id: UUID
    @EnvironmentObject private var store: GardenStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var photo: PhotoStamp?

    var body: some View {
        ScrollView {
            if let habit = store.habits.first(where: { $0.id == id }) {
                let items = PhotoStamp.entries(for: habit, calendar: store.calendar)
                if items.isEmpty {
                    VStack(spacing: 12) {
                        PlantArt(kind: habit.plant, stage: habit.stage, pot: store.data.pot(for: habit))
                            .frame(width: 146, height: 146)
                        Text(L("在月历上选一天，留下一张打卡照片。"))
                            .multilineTextAlignment(.center).foregroundStyle(Palette.muted)
                    }
                    .padding(40)
                } else {
                    let minimum: CGFloat = typeSize.isAccessibilitySize ? 250 : 136
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: minimum), spacing: 14)], spacing: 16) {
                        ForEach(items) { stamp in
                            Button { photo = stamp } label: {
                                VStack(spacing: 10) {
                                    Color.clear.aspectRatio(1, contentMode: .fit)
                                        .overlay { TimelineImage(name: stamp.name, size: .tile) }
                                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                    Text(stamp.title).font(.caption.bold()).foregroundStyle(Palette.ink)
                                        .multilineTextAlignment(.center).padding(.bottom, 4)
                                }
                                .padding(7)
                                .gardenSurface()
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(L("查看照片") + " · " + stamp.title)
                        }
                    }
                    .frame(maxWidth: 780)
                    .padding(16)
                }
            }
        }
        .navigationTitle(L("照片时间线"))
        .gardenBackground()
        .sheet(item: $photo) { PhotoViewer(habitID: id, stamp: $0) }
    }
}

private struct TimelineImage: View {
    enum Size: Int { case strip = 120, tile = 600, full = 1600 }
    let name: String
    let size: Size
    @EnvironmentObject private var store: GardenStore
    @State private var image: CGImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: size == .full ? .fit : .fill)
            } else if failed {
                Label(L("无法读取照片"), systemImage: "photo")
                    .font(.footnote).foregroundStyle(Palette.muted)
            } else {
                ProgressView()
            }
        }
        .task(id: name) {
            failed = false
            image = nil
            guard let bytes = store.photoData(name) else { failed = true; return }
            let pixels = size.rawValue
            let decoded = await Task.detached(priority: .userInitiated) {
                PhotoCodec.thumbnail(bytes, pixels: pixels)
            }.value
            guard !Task.isCancelled else { return }
            image = decoded
            failed = decoded == nil
        }
    }
}

struct PhotoViewer: View {
    let habitID: UUID
    let stamp: PhotoStamp
    @EnvironmentObject private var store: GardenStore
    @Environment(\.dismiss) private var dismiss
    @State private var confirmRemoval = false
    @State private var issue: String?

    var body: some View {
        let habit = store.habits.first { $0.id == habitID }
        let current = habit?.logs[stamp.key]?.photo
        NavigationStack {
            Group {
                if let current {
                    TimelineImage(name: current, size: .full).id(current)
                } else {
                    Text(L("记录已变化，请重新加载后再试。"))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .gardenBackground()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L("打卡照片") + " · " + stamp.title)
            .navigationTitle(stamp.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(L("完成")) { dismiss() }
                }
                if let habit, store.canTrack(habit), current == stamp.name {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(role: .destructive) { confirmRemoval = true } label: {
                            Label(L("移除照片"), systemImage: "trash")
                        }
                    }
                }
            }
            .confirmationDialog(L("移除这张照片？打卡记录会保留。"),
                                isPresented: $confirmRemoval, titleVisibility: .visible) {
                Button(L("移除照片"), role: .destructive) {
                    let target = PhotoTarget(id: habitID, key: stamp.key, expectedName: stamp.name, complete: false)
                    if store.setPhoto(nil, for: target, issue: $issue) { dismiss() }
                }
                Button(L("取消"), role: .cancel) {}
            }
            .writeAlert($issue)
        }
    }
}
