// AlarmKit (iOS 26). Widgets and apps can construct and restore alarm data.
// iOS 17 has no AlarmKit scheduler. Do not impersonate it with notifications.
import Foundation
#if !ENCORE_ALARM_TEST
import ActivityKit
import AppIntents
import SwiftUI
import UIKit
#endif

public protocol AlarmMetadata: Decodable, Encodable, Hashable, Sendable {}

#if !ENCORE_ALARM_TEST
private struct StoredColor: Codable {           // Color itself cannot be written down
    var red = 0.0, green = 0.0, blue = 0.0, alpha = 1.0
    init(_ color: Color) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
        if UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a) { red = r; green = g; blue = b; alpha = a }
    }
    var color: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha) }
}

public struct AlarmButton: Codable, Sendable {
    public var text: LocalizedStringResource
    public var textColor: Color
    public var systemImageName: String
    public init(text: LocalizedStringResource, textColor: Color, systemImageName: String) {
        self.text = text; self.textColor = textColor; self.systemImageName = systemImageName
    }
    private enum Keys: String, CodingKey { case text, textColor, systemImageName }
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Keys.self)
        text = try values.decode(LocalizedStringResource.self, forKey: .text)
        textColor = try values.decode(StoredColor.self, forKey: .textColor).color
        systemImageName = try values.decode(String.self, forKey: .systemImageName)
    }
    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: Keys.self)
        try values.encode(text, forKey: .text)
        try values.encode(StoredColor(textColor), forKey: .textColor)
        try values.encode(systemImageName, forKey: .systemImageName)
    }
}

public struct AlarmPresentation: Codable, Sendable {
    public struct Alert: Codable, Sendable {
        public enum SecondaryButtonBehavior: Codable, Sendable, Hashable { case countdown, custom }
        public var title: LocalizedStringResource
        public var stopButton: AlarmButton
        public var secondaryButton: AlarmButton?
        public var secondaryButtonBehavior: SecondaryButtonBehavior?
        public init(title: LocalizedStringResource, secondaryButton: AlarmButton? = nil, secondaryButtonBehavior: SecondaryButtonBehavior? = nil) {
            self.init(title: title, stopButton: AlarmButton(text: "Stop", textColor: .white, systemImageName: "xmark"),
                      secondaryButton: secondaryButton, secondaryButtonBehavior: secondaryButtonBehavior)
        }
        public init(title: LocalizedStringResource, stopButton: AlarmButton, secondaryButton: AlarmButton? = nil, secondaryButtonBehavior: SecondaryButtonBehavior? = nil) {
            self.title = title; self.stopButton = stopButton; self.secondaryButton = secondaryButton; self.secondaryButtonBehavior = secondaryButtonBehavior
        }
    }
    public struct Countdown: Codable, Sendable {
        public var title: LocalizedStringResource
        public var pauseButton: AlarmButton?
        public init(title: LocalizedStringResource, pauseButton: AlarmButton? = nil) { self.title = title; self.pauseButton = pauseButton }
    }
    public struct Paused: Codable, Sendable {
        public var title: LocalizedStringResource
        public var resumeButton: AlarmButton
        public init(title: LocalizedStringResource, resumeButton: AlarmButton) { self.title = title; self.resumeButton = resumeButton }
    }
    public var alert: Alert
    public var countdown: Countdown?
    public var paused: Paused?
    public init(alert: Alert, countdown: Countdown? = nil, paused: Paused? = nil) { self.alert = alert; self.countdown = countdown; self.paused = paused }
}

#endif

public struct Alarm: Identifiable, Codable, Sendable {
    public enum Schedule: Codable, Hashable, Sendable {
        public struct Relative: Codable, Sendable, Hashable {
            public struct Time: Codable, Sendable, Hashable {
                public var hour: Int
                public var minute: Int
                public init(hour: Int, minute: Int) { self.hour = hour; self.minute = minute }
            }
            public enum Recurrence: Codable, Sendable, Hashable {
                case weekly([Locale.Weekday])
                case never
            }
            public var repeats: Recurrence
            public var time: Time
            public init(time: Time, repeats: Recurrence = .never) { self.time = time; self.repeats = repeats }
        }
        case fixed(Date)
        case relative(Relative)
    }
    public struct CountdownDuration: Codable, Sendable, Equatable {
        public var preAlert: TimeInterval?
        public var postAlert: TimeInterval?
        public init(preAlert: TimeInterval?, postAlert: TimeInterval?) { self.preAlert = preAlert; self.postAlert = postAlert }
    }
    public enum State: Codable, Sendable, Hashable { case scheduled, countdown, paused, alerting }
    public typealias ID = UUID
    public var id: UUID
    public var schedule: Schedule?
    public var countdownDuration: CountdownDuration?
    public var state: State
}

public struct AlarmPresentationState: Codable, Sendable, Hashable {
    public enum Mode: Codable, Sendable, Hashable {
        public struct Countdown: Codable, Sendable, Hashable {
            public var totalCountdownDuration: TimeInterval
            public var previouslyElapsedDuration: TimeInterval
            public var startDate: Date
            public var fireDate: Date
            public init(totalCountdownDuration: TimeInterval, previouslyElapsedDuration: TimeInterval, startDate: Date, fireDate: Date) {
                self.totalCountdownDuration = totalCountdownDuration; self.previouslyElapsedDuration = previouslyElapsedDuration
                self.startDate = startDate; self.fireDate = fireDate
            }
        }
        public struct Paused: Codable, Sendable, Hashable {
            public var totalCountdownDuration: TimeInterval
            public var previouslyElapsedDuration: TimeInterval
            public init(totalCountdownDuration: TimeInterval, previouslyElapsedDuration: TimeInterval) {
                self.totalCountdownDuration = totalCountdownDuration; self.previouslyElapsedDuration = previouslyElapsedDuration
            }
        }
        public struct Alert: Codable, Sendable, Hashable {
            public var time: Alarm.Schedule.Relative.Time
            public init(time: Alarm.Schedule.Relative.Time) { self.time = time }
        }
        case alert(Alert)
        case countdown(Countdown)
        case paused(Paused)
    }
    public var alarmID: Alarm.ID
    public var mode: Mode
    public init(alarmID: Alarm.ID, mode: Mode) { self.alarmID = alarmID; self.mode = mode }
}

#if !ENCORE_ALARM_TEST
public struct AlarmAttributes<Metadata: AlarmMetadata>: ActivityAttributes, Sendable {
    public typealias ContentState = AlarmPresentationState
    public var presentation: AlarmPresentation
    public var metadata: Metadata?
    public var tintColor: Color
    public init(presentation: AlarmPresentation, metadata: Metadata? = nil, tintColor: Color) {
        self.presentation = presentation; self.metadata = metadata; self.tintColor = tintColor
    }
    private enum Keys: String, CodingKey { case presentation, metadata, tintColor }
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Keys.self)
        presentation = try values.decode(AlarmPresentation.self, forKey: .presentation)
        metadata = try values.decodeIfPresent(Metadata.self, forKey: .metadata)
        tintColor = try values.decode(StoredColor.self, forKey: .tintColor).color
    }
    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: Keys.self)
        try values.encode(presentation, forKey: .presentation)
        try values.encodeIfPresent(metadata, forKey: .metadata)
        try values.encode(StoredColor(tintColor), forKey: .tintColor)
    }
}

#endif

public class AlarmManager {
    public struct AlarmConfiguration<Metadata: AlarmMetadata> {
        let countdownDuration: Alarm.CountdownDuration?
        let schedule: Alarm.Schedule?
        let attributes: AlarmAttributes<Metadata>
        let stopIntent: (any LiveActivityIntent)?
        let secondaryIntent: (any LiveActivityIntent)?
        let sound: AlertConfiguration.AlertSound

        public init(countdownDuration: Alarm.CountdownDuration? = nil, schedule: Alarm.Schedule? = nil,
                    attributes: AlarmAttributes<Metadata>, stopIntent: (any LiveActivityIntent)? = nil,
                    secondaryIntent: (any LiveActivityIntent)? = nil, sound: AlertConfiguration.AlertSound = .default) {
            self.countdownDuration = countdownDuration
            self.schedule = schedule
            self.attributes = attributes
            self.stopIntent = stopIntent
            self.secondaryIntent = secondaryIntent
            self.sound = sound
        }

        public static func timer(duration: TimeInterval, attributes: AlarmAttributes<Metadata>,
                                 stopIntent: (any LiveActivityIntent)? = nil, secondaryIntent: (any LiveActivityIntent)? = nil,
                                 sound: AlertConfiguration.AlertSound = .default) -> Self {
            Self(countdownDuration: .init(preAlert: duration, postAlert: nil), attributes: attributes,
                 stopIntent: stopIntent, secondaryIntent: secondaryIntent, sound: sound)
        }

        public static func alarm(schedule: Alarm.Schedule? = nil, attributes: AlarmAttributes<Metadata>,
                                 stopIntent: (any LiveActivityIntent)? = nil, secondaryIntent: (any LiveActivityIntent)? = nil,
                                 sound: AlertConfiguration.AlertSound = .default) -> Self {
            Self(schedule: schedule, attributes: attributes, stopIntent: stopIntent,
                 secondaryIntent: secondaryIntent, sound: sound)
        }
    }

    public func schedule<Metadata: AlarmMetadata>(id: Alarm.ID, configuration: AlarmConfiguration<Metadata>) async throws -> Alarm {
        try Task.checkCancellation()
        throw CocoaError(.featureUnsupported)
    }

    // Each subscriber gets the current state once. There is no daemon to
    // publish subsequent changes, so iteration must finish after the snapshot.
    public struct AlarmUpdates: AsyncSequence {
        public typealias Element = [Alarm]
        let snapshot: Element
        public func makeAsyncIterator() -> Iterator { Iterator(pending: snapshot) }
        public struct Iterator: AsyncIteratorProtocol {
            var pending: [Alarm]?
            public mutating func next() async -> [Alarm]? {
                defer { pending = nil }
                return Task.isCancelled ? nil : pending
            }
        }
    }

    public struct AlarmAuthorizationStateUpdates: AsyncSequence {
        public typealias Element = AuthorizationState
        let snapshot: Element
        public func makeAsyncIterator() -> Iterator { Iterator(pending: snapshot) }
        public struct Iterator: AsyncIteratorProtocol {
            var pending: AuthorizationState?
            public mutating func next() async -> AuthorizationState? {
                defer { pending = nil }
                return Task.isCancelled ? nil : pending
            }
        }
    }

    public var alarmUpdates: some AsyncSequence { AlarmUpdates(snapshot: (try? alarms) ?? []) }
    public var authorizationUpdates: some AsyncSequence { AlarmAuthorizationStateUpdates(snapshot: authorizationState) }

    public enum AlarmError: Error, Hashable { case maximumLimitReached }
    public enum AuthorizationState: Codable, Sendable, Hashable { case notDetermined, denied, authorized }
    nonisolated(unsafe) public static let shared = AlarmManager()
    init() {}
    public var alarms: [Alarm] { get throws { [] } }
    public var authorizationState: AuthorizationState { .denied }
    public func requestAuthorization() async throws -> AuthorizationState {
        try Task.checkCancellation()
        return authorizationState
    }
    // Of an alarm that is not there.
    public func countdown(id: Alarm.ID) throws { throw CocoaError(.featureUnsupported) }
    public func cancel(id: Alarm.ID) throws { throw CocoaError(.featureUnsupported) }
    public func stop(id: Alarm.ID) throws { throw CocoaError(.featureUnsupported) }
    public func pause(id: Alarm.ID) throws { throw CocoaError(.featureUnsupported) }
    public func resume(id: Alarm.ID) throws { throw CocoaError(.featureUnsupported) }
}
