// Controls of iOS 18 for iOS 17.0, which has nowhere to show one: they only have to be there when a WidgetBundle names them.
// Module WidgetKit (module-abi-name).
import AppIntents
import Foundation
import SwiftUI
import WidgetKit

public protocol AppIntentControlValueProvider {
    associatedtype Value
    associatedtype Configuration: ControlConfigurationIntent
    func previewValue(configuration: Self.Configuration) -> Self.Value
    func currentValue(configuration: Self.Configuration) async throws -> Self.Value
}

@MainActor @preconcurrency public struct AppIntentControlConfiguration<Configuration: ControlConfigurationIntent, Content: ControlWidgetTemplate>: ControlWidgetConfiguration {
    let kind: String
    public var body: some ControlWidgetConfiguration { self }
    @MainActor @preconcurrency public init<Provider: EncoreWidgets17::AppIntentControlValueProvider>(kind: String, provider: Provider,
        @ControlWidgetTemplateBuilder content: @escaping (Provider.Value) -> Content) where Configuration == Provider.Configuration { self.kind = kind }
    @MainActor @preconcurrency public init(kind: String, intent: Configuration.Type = Configuration.self,
        @ControlWidgetTemplateBuilder content: @escaping (Configuration) -> Content) { self.kind = kind }
}

extension ControlWidgetTemplate {
    @MainActor @preconcurrency public func privacySensitive(_ sensitive: Bool = true) -> some ControlWidgetTemplate { self }
}
extension ControlWidgetConfiguration {
    @MainActor @preconcurrency public func promptsForUserConfiguration() -> some ControlWidgetConfiguration { self }
}
extension View {
    @MainActor @preconcurrency public func controlWidgetActionHint(_ hint: Text) -> some View { accessibilityHint(hint) }
    @MainActor @preconcurrency public func controlWidgetActionHint(_ hintKey: LocalizedStringKey) -> some View { accessibilityHint(Text(hintKey)) }
    @_disfavoredOverload @MainActor @preconcurrency public func controlWidgetActionHint<S: StringProtocol>(_ hint: S) -> some View { accessibilityHint(Text(verbatim: String(hint))) }
}

private func button<Label: View, Action: AppIntent>(_ action: Action, _ label: @escaping () -> Label) -> ControlWidgetButton<Label, ControlWidgetButtonDefaultActionLabel, Action> {
    ControlWidgetButton(action: action, label: label)
}
extension ControlWidgetButton {
    @MainActor @preconcurrency public init(action: Action, @ViewBuilder label: @escaping () -> Label)
        where ActionLabel == ControlWidgetButtonDefaultActionLabel, Action: OpenIntent { self = button(action, label) }
}
extension ControlInfo {
    public func configurationIntent<Intent: ControlConfigurationIntent>(of intentType: Intent.Type = Intent.self) -> Intent? { nil }
}

// MARK: - iOS 26 WidgetKit Additions

public struct LevelOfDetail: Equatable, Sendable {
    fileprivate let raw: UInt8
    public static var `default`: Self { Self(raw: 0) }
    public static var simplified: Self { Self(raw: 1) }
}

private enum EncoreLevelOfDetailKey: EnvironmentKey {
    static let defaultValue: EncoreWidgets17::LevelOfDetail = .default
}

extension EnvironmentValues {
    public var levelOfDetail: EncoreWidgets17::LevelOfDetail {
        get { self[EncoreLevelOfDetailKey.self] }
        set { self[EncoreLevelOfDetailKey.self] = newValue }
    }
    public var isDynamicIslandLimitedInWidth: Bool { false }
}

public struct WidgetMountingStyle: Hashable, Sendable {
    fileprivate let raw: UInt8
    public static var elevated: Self { Self(raw: 0) }
    public static var recessed: Self { Self(raw: 1) }
}

public struct WidgetPushInfo: Sendable {
    public let token: Data
    init(token: Data) { self.token = token }
}

public protocol WidgetPushHandler {
    init()
    func pushTokenDidChange(_ pushInfo: EncoreWidgets17::WidgetPushInfo, widgets: [WidgetInfo])
}

extension WidgetConfiguration {
    @MainActor @preconcurrency public func supportedMountingStyles(
        _ styles: [EncoreWidgets17::WidgetMountingStyle]
    ) -> some WidgetConfiguration {
        self
    }

    @MainActor @preconcurrency public func pushHandler(
        _ handler: any EncoreWidgets17::WidgetPushHandler.Type
    ) -> some WidgetConfiguration {
        self
    }
}

extension WidgetLocation {
    public static var carPlay: WidgetLocation { .standBy }
}

extension WidgetCenter {
    public var currentPushInfo: EncoreWidgets17::WidgetPushInfo? { nil }
}
