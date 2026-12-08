import Foundation

protocol ScheduledWork: AnyObject {
    func cancel()
}

protocol DelayScheduler: AnyObject {
    func schedule(after delay: TimeInterval, _ work: @escaping () -> Void) -> ScheduledWork
}

final class TimerScheduler: DelayScheduler {
    private final class Handle: ScheduledWork {
        let timer: Timer
        init(timer: Timer) { self.timer = timer }
        func cancel() { timer.invalidate() }
    }

    func schedule(after delay: TimeInterval, _ work: @escaping () -> Void) -> ScheduledWork {
        let timer = Timer(timeInterval: max(delay, 0), repeats: false) { _ in
            MainActor.assumeIsolated { work() }
        }
        RunLoop.main.add(timer, forMode: .common)
        return Handle(timer: timer)
    }
}

struct RetryBackoff {
    static let initialDelay: TimeInterval = 1
    static let maxDelay: TimeInterval = 30

    private var upcoming = RetryBackoff.initialDelay

    mutating func nextDelay() -> TimeInterval {
        defer { upcoming = min(upcoming * 2, Self.maxDelay) }
        return upcoming
    }

    mutating func reset() {
        upcoming = Self.initialDelay
    }
}
