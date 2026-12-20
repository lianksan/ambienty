import Foundation
import Combine

final class CountdownTimer: ObservableObject {
    @Published private(set) var remaining: Int?
    private var timer: Timer?
    /// The timer counts down to this moment, so a late or skipped tick can't make it drift
    private var endDate: Date?
    var onFinish: (() -> Void)?

    func start(seconds: Int) {
        endDate = Date().addingTimeInterval(TimeInterval(seconds))
        remaining = seconds
        timer?.invalidate()
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.tick()
        }
        // The common modes keep it running while a list is scrolled
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func add(seconds: Int) {
        guard let end = endDate, remaining != nil else { return }
        endDate = end.addingTimeInterval(TimeInterval(seconds))
        tick()
    }

    func cancel() {
        timer?.invalidate()
        timer = nil
        endDate = nil
        remaining = nil
    }

    private func tick() {
        guard let end = endDate else { return }
        let left = Int(end.timeIntervalSinceNow.rounded(.up))
        if left <= 0 {
            cancel()
            onFinish?()
        } else if left != remaining {
            remaining = left
        }
    }
}

extension Int {
    /// Remaining time on the timer button: "24m 5s", or "1h 2m 9s" from an hour up
    var timerButtonString: String {
        let h = self / 3600, m = (self % 3600) / 60, s = self % 60
        return h > 0 ? "\(h)h \(m)m \(s)s" : "\(m)m \(s)s"
    }
}

extension Int {
    /// Compact countdown for the menu bar: "24:05", or "1:02:09" from an hour up
    var clockString: String {
        let h = self / 3600, m = (self % 3600) / 60, s = self % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}
