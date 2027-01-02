import Foundation

// Host-only substitutes for the request payload. Exercise the actual manager.
public protocol LiveActivityIntent {}
public struct AlarmAttributes<M: AlarmMetadata> { let metadata: M }
public enum AlertConfiguration {
    public enum AlertSound { case `default`, named(String) }
}

@main struct AlarmTests17 {
    struct Metadata: AlarmMetadata { var key: String }
    struct Stop: LiveActivityIntent {}
    static func main() async throws {
        let manager = AlarmManager.shared
        let attrs = AlarmAttributes(metadata: Metadata(key: "timer"))
        typealias Request = AlarmManager.AlarmConfiguration<Metadata>
        let timer = Request.timer(duration: 12.5, attributes: attrs, stopIntent: Stop(), sound: .named("bell"))
        precondition(timer.countdownDuration?.preAlert == 12.5 && timer.stopIntent is Stop)
        guard case .named("bell") = timer.sound else { fatalError() }
        let schedule = Alarm.Schedule.relative(.init(time: .init(hour: 9, minute: 45), repeats: .weekly([.monday])))
        let request = Request.alarm(schedule: schedule, attributes: attrs)
        precondition(request.schedule == schedule && request.attributes.metadata.key == "timer")
        let data = try JSONEncoder().encode(schedule)
        let roundTrip = try JSONDecoder().decode(Alarm.Schedule.self, from: data)
        precondition(roundTrip == schedule)
        var counts = [Int]()
        for try await value in manager.alarmUpdates { counts.append((value as? [Alarm])?.count ?? -1) }
        precondition(counts == [0])
        var states = [AlarmManager.AuthorizationState]()
        for try await value in manager.authorizationUpdates {
            if let state = value as? AlarmManager.AuthorizationState { states.append(state) }
        }
        precondition(states == [.denied])
        do {
            _ = try await manager.schedule(id: UUID(), configuration: timer)
            fatalError("Unsupported scheduler returned success")
        } catch let error as CocoaError { precondition(error.code == .featureUnsupported) }
        let cancelled = await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            for try await _ in manager.alarmUpdates { fatalError("Delivered after cancellation") }
            return true
        }.result
        let finished = try cancelled.get()
        precondition(finished)
    }
}
