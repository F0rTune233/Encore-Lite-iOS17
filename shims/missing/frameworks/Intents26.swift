// Where an intent may run, which older systems do not ask: they go by openAppWhenRun. Module AppIntents (module-abi-name).
import AppIntents
import Foundation

public struct IntentModes: OptionSet, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public struct ForegroundMode: Hashable, Sendable {
        let number: Int
        public static var immediate: Self { Self(number: 2) }
        public static var deferred: Self { Self(number: 4) }
        public static var dynamic: Self { Self(number: 8) }
    }
    public static var background: Self { Self(rawValue: 1) }
    public static var foreground: Self { foreground(.immediate) }
    public static func foreground(_ mode: EncoreIntents26::IntentModes.ForegroundMode) -> Self { Self(rawValue: mode.number) }
}
extension AppIntent {
    public static var encoreSupportedModes: EncoreIntents26::IntentModes {
        @_silgen_name("$s10AppIntents0A6IntentPAAE14supportedModesAA0cE0VvgZ")
        get { .background }
    }
}
// Where an intent runs now. On older systems an extension's intents run in the extension, and those of the app where the system started it.
extension EncoreIntents26::IntentModes {
    public struct Current: Hashable, Sendable, CustomDebugStringConvertible {
        let inForeground: Bool
        public static var background: Self { Self(inForeground: false) }
        public static var foreground: Self { Self(inForeground: true) }
        public var canContinueInForeground: Bool { inForeground }
        public var debugDescription: String { inForeground ? "foreground" : "background" }
    }
}
extension IntentSystemContext {
    public var currentMode: EncoreIntents26::IntentModes.Current { .background }
}
extension AppIntent {
    // The app cannot be brought to the front from here: "run it again" is what the older error asks for.
    public func needsToContinueInForegroundError(_ dialog: IntentDialog? = nil, alwaysConfirm: Bool = true) -> AppIntentError { .restartPerform }

    public func continueInForeground(_ dialog: IntentDialog? = nil, alwaysConfirm: Bool = true) async throws {
        throw AppIntentError.restartPerform
    }
}

public struct IntentChoiceOption: Equatable, Sendable {
    public struct Style: Hashable, Sendable {
        fileprivate let raw: UInt8
        public static var `default`: Self { Self(raw: 0) }
        public static var cancel: Self { Self(raw: 1) }
        public static var destructive: Self { Self(raw: 2) }
    }

    public let title: LocalizedStringResource
    public let style: Style

    public init(title: LocalizedStringResource, style: Style = .default) {
        self.title = title
        self.style = style
    }

    public static var cancel: Self {
        Self(title: "Cancel", style: .cancel)
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.title.key == rhs.title.key && lhs.title.table == rhs.title.table && lhs.style == rhs.style
    }
}

extension AppIntent {
    public func requestChoice(
        between options: [EncoreIntents26::IntentChoiceOption],
        dialog: IntentDialog? = nil
    ) async throws -> EncoreIntents26::IntentChoiceOption {
        options.first(where: { $0.style == .cancel }) ?? options.first ?? .cancel
    }
}

public protocol TargetContentProvidingIntent: AppIntent {
    var contentIdentifier: String { get }
}

extension EncoreIntents26::TargetContentProvidingIntent {
    public var contentIdentifier: String { String(describing: Self.self) }
    public func perform() async throws -> some IntentResult { .result() }
}

extension EncoreIntents26::TargetContentProvidingIntent where Self: OpenIntent {
    public var contentIdentifier: String { String(describing: Self.self) }
    public func perform() async throws -> some IntentResult { .result() }
}

public protocol UndoableIntent: AppIntent {}

extension EncoreIntents26::UndoableIntent {
    public var undoManager: UndoManager? { nil }
}

public protocol SnippetIntent: AppIntent {}

extension EncoreIntents26::SnippetIntent {
    public static func reload() {}
}

public protocol ShowsSnippetIntent: IntentResult {}

public struct EmptySnippetIntent: EncoreIntents26::SnippetIntent {
    public static var title: LocalizedStringResource { "" }
    public static var isDiscoverable: Bool { false }
    public init() {}
    public func perform() async throws -> some IntentResult { .result() }
}
