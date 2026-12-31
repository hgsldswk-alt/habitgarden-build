import SwiftUI

#if !WIDGET_EXTENSION
struct MotionFrames<Content: View>: View {
    let start: Date
    let duration: TimeInterval
    private let content: (TimeInterval) -> Content

    init(start: Date, duration: TimeInterval, @ViewBuilder content: @escaping (TimeInterval) -> Content) {
        self.start = start
        self.duration = duration
        self.content = content
    }

    var body: some View {
        let count = Int(ceil(duration * 60))
        let dates = (0...count).map { start.addingTimeInterval(Double($0) / 60) }
        return TimelineView(.explicit(dates)) { frame in
            let elapsed = frame.date.timeIntervalSince(start)
            content(frame.date >= dates[count] ? duration : max(0, elapsed))
        }
        .id(start)
        .transaction { $0.animation = nil }
    }
}
#endif

enum MotionCurve {
    static func ease(_ value: Double, from start: Double, to end: Double) -> Double {
        let t = min(1, max(0, (value - start) / (end - start)))
        return t * t * (3 - 2 * t)
    }
}
