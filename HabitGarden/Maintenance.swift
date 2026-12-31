import BackgroundTasks
import Foundation

enum Maintenance {
    static let identifier = "com.hgsldswk.habitgarden.daily"

    static func schedule() {
        let task = BGAppRefreshTaskRequest(identifier: identifier)
        task.earliestBeginDate = Calendar.current.dateInterval(of: .day, for: Date())?.end
        try? BGTaskScheduler.shared.submit(task)
    }

    static func run() async {
        schedule()
        guard let repo = try? Repository.shared() else { return }
        try? repo.snapshot()
        _ = try? await Reminders.refresh()
    }
}
