import SwiftUI
import UniformTypeIdentifiers

struct GardenFile: FileDocument {
    static let readableContentTypes: [UTType] = [.json, .commaSeparatedText]
    let bytes: Data

    init(_ bytes: Data) { self.bytes = bytes }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw GardenFailure.invalid }
        bytes = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: bytes)
    }
}

enum Transfers {
    enum Source: Sendable { case current, table, snapshot(String) }

    struct Export: Sendable {
        let bytes: Data
        let filename: String
        let csv: Bool
    }

    static func recoveryTitle(_ name: String, among names: [String]) -> String? {
        guard let date = Repository.recoveryDate(name) else { return nil }
        let title = date.formatted(date: .numeric, time: .standard)
        let duplicates = names.filter {
            Repository.recoveryDate($0)?.formatted(date: .numeric, time: .standard) == title
        }
        guard duplicates.count > 1, let index = duplicates.firstIndex(of: name) else { return title }
        return "\(title) · #\(index + 1)"
    }

    static func prepare(_ source: Source, in repo: Repository, today: String) throws -> Export {
        let backup: Backup
        let filename: String
        switch source {
        case .table:
            return Export(bytes: csv(try repo.read()), filename: "HabitGarden-" + today, csv: true)
        case .current:
            backup = try repo.export()
            filename = "HabitGarden-" + today
        case .snapshot(let name):
            backup = try repo.export(snapshot: name)
            if let date = Repository.recoveryDate(name) {
                let day = Day.key(date, Day.calendar(firstWeekday: 2))
                let stamp = name.dropFirst(7).dropLast(5)
                filename = "HabitGarden-before-restore-\(day)-\(stamp)"
            } else {
                filename = "HabitGarden-daily-" + String(name.dropLast(5))
            }
        }
        return Export(bytes: try JSONEncoder().encode(backup), filename: filename, csv: false)
    }

    static func csv(_ garden: GardenData) -> Data {
        func row(_ fields: [String]) -> String {
            fields.map { value in
                let escaped = value.replacingOccurrences(of: "\"", with: "\"\"")
                let safe = ["=", "+", "-", "@", "\t", "\r"].contains(String(escaped.prefix(1))) ? "'" + escaped : escaped
                return "\"" + safe + "\""
            }.joined(separator: ",")
        }
        var lines = [row([L("日期"), L("习惯"), L("分组"), L("已记录"), L("目标"), L("单位"), L("请假"), L("有照片"), L("备注")])]
        for h in garden.habits {
            let group = garden.groups.first { $0.id == h.groupID }?.name ?? ""
            let days = h.logs.filter { $0.value.hasActivity }.keys.sorted()
            for key in days.isEmpty ? [""] : days {
                let entry = h.logs[key] ?? DayLog()
                lines.append(row([key, h.name, group, String(entry.count), String(entry.target ?? h.goal),
                                  h.unit.title, entry.leave ? "1" : "0", entry.photo == nil ? "0" : "1",
                                  entry.note ?? ""]))
            }
        }
        return Data(("\u{FEFF}" + lines.joined(separator: "\r\n") + "\r\n").utf8)
    }

    static func read(_ url: URL) throws -> Backup {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let backup = try JSONDecoder().decode(Backup.self, from: Data(contentsOf: url, options: .mappedIfSafe))
        try backup.validate()
        return backup
    }
}

struct BackupView: View {
    private struct RestoreRequest {
        let backup: Backup
        let revision: UUID
        let changed: Bool
    }

    @EnvironmentObject private var store: GardenStore
    @State private var exporting = false
    @State private var importing = false
    @State private var file: GardenFile?
    @State private var format = UTType.json
    @State private var filename = ""
    @Environment(\.dynamicTypeSize) private var size
    @State private var busy = false
    @State private var recoveryNames: [String] = []
    @State private var pending: RestoreRequest?
    @State private var confirm = false
    @State private var message: String?

    var body: some View {
        List {
            Section {
                Button { export(.current) } label: {
                    Label(L("导出完整备份"), systemImage: "square.and.arrow.up")
                }
                Button { importing = true } label: {
                    Label(L("从文件恢复"), systemImage: "square.and.arrow.down")
                }
                Button { export(.table) } label: {
                    Label(L("导出 CSV"), systemImage: "tablecells")
                }
            } footer: { Text(L("完整备份包含习惯、打卡记录、设置和照片。CSV 只用于查看表格。")) }
            .listRowBackground(Palette.card)
            if !recoveryNames.isEmpty || !store.backupNames.isEmpty {
                Text(L("导出副本不会更改当前花园。文件只包含备份时已有的记录和照片，请保存在私密位置。"))
                    .font(.footnote).foregroundStyle(Palette.muted)
                    .listRowBackground(Palette.card)
            }
            if !recoveryNames.isEmpty {
                Section {
                    ForEach(recoveryNames, id: \.self) { name in
                        if let title = Transfers.recoveryTitle(name, among: recoveryNames) {
                            snapshotButton(name, title: title)
                        }
                    }
                } header: { Text(L("恢复前的副本")) } footer: { Text(L("每次恢复前自动保存，保留最近 3 份。")) }
                .listRowBackground(Palette.card)
            }
            Section {
                if store.backupNames.isEmpty {
                    Text(L("还没有本机备份")).foregroundStyle(Palette.muted)
                }
                ForEach(store.backupNames, id: \.self) { name in
                    snapshotButton(name, title: String(name.dropLast(5)))
                }
            } header: { Text(L("本机每日备份")) } footer: { Text(L("每天首次运行时自动备份，保留最近 7 份。换手机前请导出完整备份。")) }
            .listRowBackground(Palette.card)
        }
        .disabled(store.isDemo || busy || exporting || importing || confirm)
        .overlay { if busy { ProgressView().padding().background(.regularMaterial, in: Capsule()) } }
        .scrollContentBackground(.hidden).gardenBackground()
        .navigationTitle(L("备份与恢复"))
        .task(id: store.data.revision) {
            guard !store.isDemo else { return }
            do {
                let names = try await Task.detached { try Repository.shared().recoveryNames() }.value
                if !Task.isCancelled { recoveryNames = names }
            } catch { message = error.localizedDescription }
        }
        .fileExporter(isPresented: $exporting, document: file, contentType: format,
                      defaultFilename: filename) { result in
            file = nil
            if case .failure(let error) = result { message = error.localizedDescription }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url): read(url: url)
            case .failure(let error): message = error.localizedDescription
            }
        }
        .confirmationDialog(L("恢复将覆盖现有习惯和记录"), isPresented: $confirm, titleVisibility: .visible,
                            presenting: pending) { request in
            Button(L("确认恢复"), role: .destructive) { restore(request) }
            Button(L("取消"), role: .cancel) { pending = nil }
        } message: { request in
            let warning = request.changed ? GardenFailure.revisionChanged.localizedDescription + "\n" : ""
            Text(warning + LF("备份中有 %d 个习惯，%d 张照片。", request.backup.garden.habits.count, request.backup.photos.count))
        }
        .alert(L("备份与恢复"), isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button(L("好")) { message = nil }
        } message: { Text(message ?? "") }
    }

    private func snapshotButton(_ name: String, title: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(title, systemImage: "clock.arrow.circlepath")
                .font(.body.weight(.medium)).monospacedDigit()
            let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 10))
            layout {
                Button { export(.snapshot(name)) } label: {
                    Label(L("导出副本"), systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(LF("导出 %@ 的备份副本", title))
                .accessibilityIdentifier("backup-export-" + name)
                Button { read(snapshot: name) } label: {
                    Label(L("恢复"), systemImage: "arrow.counterclockwise")
                        .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(LF("从 %@ 的备份恢复", title))
                .accessibilityIdentifier("backup-restore-" + name)
            }
            .font(.subheadline).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func export(_ source: Transfers.Source) {
        guard !busy, !store.isDemo, !exporting, !importing, !confirm else { return }
        busy = true
        file = nil
        let today = Day.key(store.today, store.calendar)
        Task {
            defer { busy = false }
            do {
                let prepared = try await Task.detached {
                    try Transfers.prepare(source, in: Repository.shared(), today: today)
                }.value
                format = prepared.csv ? .commaSeparatedText : .json
                filename = prepared.filename
                file = GardenFile(prepared.bytes)
                exporting = true
            } catch { message = error.localizedDescription }
        }
    }

    private func read(url: URL? = nil, snapshot: String? = nil) {
        guard !busy, !store.isDemo, !exporting, !confirm else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                let backup = try await Task.detached {
                    if let url { return try Transfers.read(url) }
                    return try Repository.shared().export(snapshot: snapshot)
                }.value
                try await requestConfirmation(for: backup, changed: false)
            } catch let failure as GardenFailure {
                message = failure.localizedDescription
            } catch { message = GardenFailure.invalid.localizedDescription }
        }
    }

    private func requestConfirmation(for backup: Backup, changed: Bool) async throws {
        let revision = try await Task.detached { try Repository.shared().restoreRevision() }.value
        pending = RestoreRequest(backup: backup, revision: revision, changed: changed)
        confirm = true
    }

    private func restore(_ request: RestoreRequest) {
        pending = nil
        busy = true
        Task {
            defer { busy = false }
            do {
                try await store.replace(with: request.backup, expectedRevision: request.revision)
                message = L("备份已恢复")
            } catch GardenFailure.revisionChanged {
                do { try await requestConfirmation(for: request.backup, changed: true) }
                catch { message = error.localizedDescription }
            } catch { message = error.localizedDescription }
        }
    }
}
