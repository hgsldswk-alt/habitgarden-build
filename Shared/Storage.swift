import CryptoKit
import Darwin
import Foundation
import ImageIO

enum GardenFailure: LocalizedError {
    case container, invalid, unavailable, missingPhoto, limit, permissions, save, tooLarge
    case revisionChanged, unreadablePhoto(habit: String, day: String)
    var errorDescription: String? {
        switch self {
        case .container: return L("无法访问共享目录，请检查应用组配置。")
        case .invalid: return L("文件不完整或版本不兼容，原有数据未改动。")
        case .unavailable: return L("无法读取数据，请稍后重试或从备份恢复。")
        case .missingPhoto: return L("有照片无法读取，请检查备份。")
        case .revisionChanged: return L("数据已更新，恢复已中止。请重新确认是否覆盖最新记录。")
        case .unreadablePhoto(let habit, let day): return LF("无法读取“%@”在 %@ 的照片。", habit, day)
        case .limit: return L("已达到免费版上限")
        case .permissions: return L("请在系统设置中允许添加照片。")
        case .save: return L("保存失败，请检查可用空间。")
        case .tooLarge: return L("图片过大，请减少图片尺寸后重试。")
        }
    }
}

extension GardenData {
    func validate() throws {
        let groupIDs = Set(groups.map(\.id))
        let cal = Day.calendar(firstWeekday: 2, zone: TimeZone(secondsFromGMT: 0) ?? .current)
        try ledger.validate(calendar: cal)
        func validName(_ name: String) -> Bool {
            !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && name.count <= 60
        }
        guard version == 1, (0...7).contains(theme), (1...7).contains(weekStart),
              groupIDs.count == groups.count, groups.allSatisfy({ validName($0.name) }),
              Set(habits.map(\.id)).count == habits.count else { throw GardenFailure.invalid }
        for h in habits {
            guard validName(h.name), !h.icon.isEmpty, h.icon.count <= 16,
                  h.pot.map({ ledger.owns($0) }) ?? true,
                  (0...7).contains(h.tint), (1...1440).contains(h.goal), h.frequency.valid,
                  h.groupID.map({ groupIDs.contains($0) }) ?? true,
                  h.reminders.count <= 3, Set(h.reminders).count == h.reminders.count,
                  h.reminders.allSatisfy({ (0..<1440).contains($0) }),
                  Day.date(h.start, cal) != nil else { throw GardenFailure.invalid }
            if let last = h.frequencyHistory.keys.max() {
                guard h.frequencyHistory[h.start] != nil, h.frequencyHistory[last] == h.frequency,
                      h.frequencyHistory.allSatisfy({ key, value in
                          key >= h.start && Day.date(key, cal) != nil && value.valid
                      }) else { throw GardenFailure.invalid }
            }
            for (key, entry) in h.logs {
                let goal = entry.target ?? h.goal
                guard key >= h.start, Day.date(key, cal) != nil, (1...1440).contains(goal),
                      (0...1440).contains(entry.count) else { throw GardenFailure.invalid }
                if let previous = entry.priorMinutes {
                    guard h.unit == .minutes, (0..<goal).contains(previous), entry.count >= goal
                    else { throw GardenFailure.invalid }
                }
                if let photo = entry.photo {
                    guard photo.hasSuffix(".jpg"), UUID(uuidString: String(photo.dropLast(4))) != nil
                    else { throw GardenFailure.invalid }
                }
                if let note = entry.note {
                    guard !note.isEmpty, note.count <= DayLog.noteLimit else { throw GardenFailure.invalid }
                }
            }
        }
    }
}

struct Backup: Codable {
    var garden: GardenData
    var photos: [String: Data]

    func validate() throws {
        try garden.validate()
        var checked: Set<String> = []
        for habit in garden.habits {
            for (day, entry) in habit.logs {
                guard let name = entry.photo, checked.insert(name).inserted else { continue }
                guard let bytes = photos[name], Self.decodableJPEG(bytes) else {
                    throw GardenFailure.unreadablePhoto(habit: habit.name, day: day)
                }
            }
        }
        guard checked.count == photos.count else { throw GardenFailure.missingPhoto }
    }

    private static func decodableJPEG(_ data: Data) -> Bool {
        guard data.starts(with: [0xff, 0xd8]), data.suffix(2).elementsEqual([0xff, 0xd9]),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetStatus(source) == .statusComplete else { return false }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 32
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) != nil
    }
}

struct Repository {
    static let group = "group.com.hgsldswk.habitgarden"
    private let root: URL
    private let write: @Sendable (Data, URL) throws -> Void

    init(root: URL, write: @escaping @Sendable (Data, URL) throws -> Void = {
        try $0.write(to: $1, options: .atomic)
    }) {
        self.root = root
        self.write = write
    }

    static func shared() throws -> Self {
        #if DEBUG
        if let name = UserDefaults.standard.string(forKey: "testContainer") {
            return Self(root: FileManager.default.temporaryDirectory.appendingPathComponent(name, isDirectory: true))
        }
        #endif
        guard let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
        else { throw GardenFailure.container }
        return Self(root: folder.appendingPathComponent("Garden", isDirectory: true))
    }

    private var file: URL { root.appendingPathComponent("garden.json") }
    private var photos: URL { root.appendingPathComponent("Photos", isDirectory: true) }
    private var backups: URL { root.appendingPathComponent("Backups", isDirectory: true) }

    private func setup() throws {
        for url in [root, photos, backups] {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        }
    }

    private func withLock<T>(_ action: () throws -> T) throws -> T {
        try setup()
        let fd = open(root.appendingPathComponent("garden.lock").path, O_CREAT | O_RDWR, mode_t(S_IRUSR | S_IWUSR))
        guard fd >= 0 else { throw GardenFailure.unavailable }
        defer { close(fd) }
        guard flock(fd, LOCK_EX) == 0 else { throw GardenFailure.unavailable }
        defer { flock(fd, LOCK_UN) }
        return try action()
    }

    private func load(_ url: URL) throws -> GardenData {
        let data = try JSONDecoder().decode(GardenData.self, from: Data(contentsOf: url))
        try data.validate()
        return data
    }

    private func current() throws -> GardenData {
        guard FileManager.default.fileExists(atPath: file.path) else { return GardenData() }
        return try load(file)
    }

    func read() throws -> GardenData { try withLock { try current() } }

    @discardableResult
    func update(_ change: (inout GardenData) throws -> Void) throws -> GardenData {
        try update(photo: nil) { data, _ in try change(&data) }
    }

    @discardableResult
    func update(photo bytes: Data?, _ change: (inout GardenData, String?) throws -> Void) throws -> GardenData {
        try withLock {
            let initial = try current()
            return try transaction(unchanged: initial) { created in
                var data = initial
                let name = try bytes.map { try storePhoto($0, created: &created) }
                try change(&data, name)
                if let name, !data.photoNames.contains(name) { throw GardenFailure.save }
                return data
            }
        }
    }

    private func transaction(unchanged: GardenData? = nil,
                             _ change: (inout [URL]) throws -> GardenData) throws -> GardenData {
        var created: [URL] = []
        do {
            var data = try change(&created)
            if let unchanged, data == unchanged { return data }
            try data.validate()
            data.revision = UUID()
            try write(JSONEncoder().encode(data), file)
            return data
        } catch {
            for url in created { try? FileManager.default.removeItem(at: url) }
            throw error
        }
    }

    private func create(_ bytes: Data, at url: URL, created: inout [URL]) throws {
        guard !FileManager.default.fileExists(atPath: url.path) else { throw GardenFailure.save }
        created.append(url)
        try write(bytes, url)
    }

    private func storePhoto(_ bytes: Data, created: inout [URL]) throws -> String {
        let name = UUID().uuidString + ".jpg"
        try create(bytes, at: photos.appendingPathComponent(name), created: &created)
        return name
    }

    func photo(_ name: String) throws -> Data {
        guard name.hasSuffix(".jpg"), UUID(uuidString: String(name.dropLast(4))) != nil
        else { throw GardenFailure.invalid }
        return try Data(contentsOf: photos.appendingPathComponent(name))
    }

    func snapshotNames() throws -> [String] {
        try setup()
        return try FileManager.default.contentsOfDirectory(atPath: backups.path)
            .filter { $0.hasSuffix(".json") && Day.date(String($0.dropLast(5)), Day.calendar(firstWeekday: 2)) != nil }
            .sorted(by: >)
    }

    private static func recoveryTimestamp(_ name: String) -> Int64? {
        guard name.hasPrefix("before-"), name.hasSuffix(".json"),
              let stamp = Int64(name.dropFirst(7).dropLast(5)), stamp > 0, stamp < Int64.max else { return nil }
        return stamp
    }

    static func recoveryDate(_ name: String) -> Date? {
        recoveryTimestamp(name).map { Date(timeIntervalSince1970: Double($0) / 1_000_000) }
    }

    func recoveryNames() throws -> [String] {
        try setup()
        return try FileManager.default.contentsOfDirectory(atPath: backups.path)
            .filter { Self.recoveryTimestamp($0) != nil }
            .sorted { (Self.recoveryTimestamp($0) ?? 0) > (Self.recoveryTimestamp($1) ?? 0) }
    }

    func snapshot(now: Date = Date()) throws {
        try withLock {
            guard FileManager.default.fileExists(atPath: file.path) else { return }
            let today = Day.key(now, Day.calendar(firstWeekday: 2))
            let destination = backups.appendingPathComponent(today + ".json")
            guard !FileManager.default.fileExists(atPath: destination.path) else { return }
            let data = try current()
            try JSONEncoder().encode(data).write(to: destination, options: .atomic)
            let names = try snapshotNames()
            for old in names.dropFirst(7) {
                try FileManager.default.removeItem(at: backups.appendingPathComponent(old))
            }
            var live = data.photoNames
            let files = try FileManager.default.contentsOfDirectory(atPath: photos.path)
            guard files.contains(where: { !live.contains($0) }) else { return }
            for name in Array(names.prefix(7)) + (try recoveryNames()) {
                guard let saved = try? load(backups.appendingPathComponent(name)) else { return }
                live.formUnion(saved.photoNames)
            }
            for name in files where name.hasSuffix(".jpg") && !live.contains(name) {
                try? FileManager.default.removeItem(at: photos.appendingPathComponent(name))
            }
        }
    }

    func export(snapshot name: String? = nil) throws -> Backup {
        let backup = try withLock {
            let data: GardenData
            if let name {
                guard try snapshotNames().contains(name) || recoveryNames().contains(name)
                else { throw GardenFailure.invalid }
                data = try load(backups.appendingPathComponent(name))
            } else {
                data = try current()
            }
            var images: [String: Data] = [:]
            for habit in data.habits {
                for (day, entry) in habit.logs {
                    guard let name = entry.photo, images[name] == nil else { continue }
                    do { images[name] = try photo(name) }
                    catch { throw GardenFailure.unreadablePhoto(habit: habit.name, day: day) }
                }
            }
            return Backup(garden: data, photos: images)
        }
        try backup.validate()
        return backup
    }

    private func restoreBaseline() throws -> (bytes: Data, revision: UUID) {
        guard FileManager.default.fileExists(atPath: file.path) else {
            let empty = GardenData()
            return (try JSONEncoder().encode(empty), empty.revision)
        }
        let bytes = try Data(contentsOf: file)
        if let data = try? JSONDecoder().decode(GardenData.self, from: bytes), (try? data.validate()) != nil {
            return (bytes, data.revision)
        }
        let digest = SHA256.hash(data: bytes)
        return (bytes, digest.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) })
    }

    func restoreRevision() throws -> UUID { try withLock { try restoreBaseline().revision } }

    func restore(_ backup: Backup, expectedRevision: UUID) throws -> GardenData {
        try backup.validate()
        return try withLock {
            let original = try restoreBaseline()
            guard original.revision == expectedRevision else { throw GardenFailure.revisionChanged }
            let prior = try recoveryNames()
            let last = prior.first.flatMap(Self.recoveryTimestamp) ?? 0
            let timestamp = max(Int64(Date().timeIntervalSince1970 * 1_000_000), last + 1)
            let copy = backups.appendingPathComponent("before-\(timestamp).json")
            let restored = try transaction { created in
                try create(original.bytes, at: copy, created: &created)
                var data = backup.garden
                var replacements: [String: String] = [:]
                for (name, bytes) in backup.photos where (try? photo(name)) != bytes {
                    replacements[name] = try storePhoto(bytes, created: &created)
                }
                for i in data.habits.indices {
                    let logs = data.habits[i].logs
                    for (day, entry) in logs {
                        if let old = entry.photo, let fresh = replacements[old] {
                            data.habits[i].logs[day]?.photo = fresh
                        }
                    }
                }
                return data
            }
            for old in prior.dropFirst(2) {
                try? FileManager.default.removeItem(at: backups.appendingPathComponent(old))
            }
            return restored
        }
    }
}
