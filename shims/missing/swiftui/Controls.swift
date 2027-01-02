// WidgetKit additions on iOS 16. There is no Control Center gallery, so control configurations only need to be
// declarable inside a WidgetBundle: they are never evaluated (see shims/widgets/ControlWidget.swift).
//
// Module WidgetKit (module-abi-name).
import SwiftUI
import WidgetKit
import AppIntents

@available(iOS 18.0, *)
public struct ControlWidgetButtonDefaultActionLabel: View {
    public var body: some View { EmptyView() }
}

@available(iOS 18.0, *)
public struct ControlWidgetButton<Label: View, ActionLabel: View, Action>: ControlWidgetTemplate {
    public typealias Body = ControlWidgetButton<Label, ActionLabel, Action>
    let action: Action
    let label: () -> Label
    let actionLabel: ((Bool) -> ActionLabel)?
    public var body: ControlWidgetButton<Label, ActionLabel, Action> { return self }
    public static var _controlType: any Any.Type { Self.self }
    // Declared in the type, not a constrained extension: the mangled name differs.
    public init(action: Action, @ViewBuilder label: @escaping () -> Label)
        where ActionLabel == ControlWidgetButtonDefaultActionLabel, Action: AppIntent {
        self.action = action
        self.label = label
        self.actionLabel = nil
    }
}

@available(iOS 18.0, *)
extension ControlWidgetButton {
    @MainActor @preconcurrency public init(action: Action, @ViewBuilder label: @escaping () -> Label, @ViewBuilder actionLabel: @escaping (Bool) -> ActionLabel)
        where Action: AppIntent { self.action = action; self.label = label; self.actionLabel = actionLabel }
}
@available(iOS 18.0, *)
extension ControlWidgetButton where Label == Text {
    @MainActor @preconcurrency public init(_ titleKey: LocalizedStringKey, action: Action, @ViewBuilder actionLabel: @escaping (Bool) -> ActionLabel)
        where Action: AppIntent { self.init(action: action, label: { Text(titleKey) }, actionLabel: actionLabel) }
    @_disfavoredOverload @MainActor @preconcurrency public init(_ title: some StringProtocol, action: Action, @ViewBuilder actionLabel: @escaping (Bool) -> ActionLabel)
        where Action: AppIntent { let text = String(title); self.init(action: action, label: { Text(verbatim: text) }, actionLabel: actionLabel) }
}

@available(iOS 18.0, *)
public struct ControlWidgetToggleDefaultLabel: View {
    public var body: some View { EmptyView() }
}

@available(iOS 18.0, *)
public struct ControlWidgetToggle<Label: View, ValueLabel: View, Action>: ControlWidgetTemplate {
    public typealias Body = ControlWidgetToggle<Label, ValueLabel, Action>
    let isOn: Bool
    let action: Action
    let label: () -> Label
    let valueLabel: ((Bool) -> ValueLabel)?
    public var body: ControlWidgetToggle<Label, ValueLabel, Action> { return self }
    public static var _controlType: any Any.Type { Self.self }

    public init(isOn: Bool, action: Action, @ViewBuilder label: @escaping () -> Label)
        where ValueLabel == ControlWidgetToggleDefaultLabel, Action: SetValueIntent, Action.ValueType == Bool {
        self.isOn = isOn
        self.action = action
        self.label = label
        self.valueLabel = nil
    }

    public init(isOn: Bool, action: Action, @ViewBuilder label: @escaping () -> Label,
                @ViewBuilder valueLabel: @escaping (Bool) -> ValueLabel)
        where Action: SetValueIntent, Action.ValueType == Bool {
        self.isOn = isOn
        self.action = action
        self.label = label
        self.valueLabel = valueLabel
    }
}

@available(iOS 18.0, *)
extension ControlWidgetToggle where Label == Text {
    @MainActor @preconcurrency public init(_ titleKey: LocalizedStringKey, isOn: Bool, action: Action,
                                           @ViewBuilder valueLabel: @escaping (Bool) -> ValueLabel)
        where Action: SetValueIntent, Action.ValueType == Bool {
        self.init(isOn: isOn, action: action, label: { Text(titleKey) }, valueLabel: valueLabel)
    }

    @MainActor @preconcurrency public init(_ titleResource: LocalizedStringResource, isOn: Bool, action: Action,
                                           @ViewBuilder valueLabel: @escaping (Bool) -> ValueLabel)
        where Action: SetValueIntent, Action.ValueType == Bool {
        self.init(isOn: isOn, action: action, label: { Text(titleResource) }, valueLabel: valueLabel)
    }

    @_disfavoredOverload @MainActor @preconcurrency public init(_ title: some StringProtocol, isOn: Bool, action: Action,
                                                                @ViewBuilder valueLabel: @escaping (Bool) -> ValueLabel)
        where Action: SetValueIntent, Action.ValueType == Bool {
        let text = String(title)
        self.init(isOn: isOn, action: action, label: { Text(verbatim: text) }, valueLabel: valueLabel)
    }
}

@available(iOS 18.0, *)
public struct StaticControlConfiguration<Content: ControlWidgetTemplate>: ControlWidgetConfiguration {
    public typealias Body = StaticControlConfiguration<Content>
    let kind: String
    let content: () -> Content
    public init(kind: String, content: @escaping () -> Content) {
        self.kind = kind
        self.content = content
    }
    public var body: StaticControlConfiguration<Content> { return self }
}

@available(iOS 18.0, *)
extension ControlWidgetConfiguration {
    public func displayName(_ displayName: LocalizedStringResource) -> some ControlWidgetConfiguration { self }
    public func description(_ description: LocalizedStringResource) -> some ControlWidgetConfiguration { self }
}

// iOS 16's WidgetKit never asks for relevance.
public struct WidgetRelevanceAttribute<Configuration> {
    let configuration: Configuration?
    public init() { self.configuration = nil }
}

public struct WidgetRelevance<Configuration> {
    public init() {}
    public init(_ attributes: [WidgetRelevanceAttribute<Configuration>]) {}
}

extension TimelineProvider {
    public func relevance() async -> WidgetRelevance<Void> { WidgetRelevance() }
}

extension IntentTimelineProvider {
    public func relevance() async -> WidgetRelevance<Intent> { WidgetRelevance() }
}
