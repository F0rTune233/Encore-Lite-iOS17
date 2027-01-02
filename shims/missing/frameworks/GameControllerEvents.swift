// Keep interaction lifetime scoped to the declaring view. GameController on
// iOS 17 delivers gamepad events directly to the app. Never replace an app's
// GCController callbacks or synthesize a second stream of UIKit presses.
import UIKit
import GameController
import SwiftUI

public struct GameControllerEventHandlingOptions {
    var receivesEvents = false
    public init() {}
    public static func receivesEventsInView(_ receivesEventsInView: Bool) -> GameControllerEventHandlingOptions {
        var options = GameControllerEventHandlingOptions(); options.receivesEvents = receivesEventsInView; return options
    }
}

private struct ControllerInteraction17: UIViewRepresentable {
    let types: GCUIEventTypes
    let receivesEvents: Bool

    @MainActor final class Coordinator {
        let interaction = GCEventInteraction()
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        return view
    }
    func updateUIView(_ view: UIView, context: Context) {
        let interaction = context.coordinator.interaction
        if types.isEmpty {
            if interaction.view === view { view.removeInteraction(interaction) }
            return
        }
        interaction.handledEventTypes = types
        if interaction.responds(to: NSSelectorFromString("setReceivesEventsInView:")) {
            interaction.receivesEventsInView = receivesEvents
        }
        if interaction.view !== view { view.addInteraction(interaction) }
    }
    static func dismantleUIView(_ view: UIView, coordinator: Coordinator) {
        if coordinator.interaction.view === view { view.removeInteraction(coordinator.interaction) }
    }
}

extension View {
    nonisolated public func handlesGameControllerEvents(matching types: GCUIEventTypes) -> some View {
        modifier(ControllerEvents17(types: types, receivesEvents: false))
    }
    nonisolated public func handlesGameControllerEvents(matching types: GCUIEventTypes, withOptions options: GameControllerEventHandlingOptions?) -> some View {
        modifier(ControllerEvents17(types: types, receivesEvents: options?.receivesEvents ?? false))
    }
}

private struct ControllerEvents17: ViewModifier {
    nonisolated init(types: GCUIEventTypes, receivesEvents: Bool) {
        self.types = types
        self.receivesEvents = receivesEvents
    }
    let types: GCUIEventTypes
    let receivesEvents: Bool
    func body(content: Content) -> some View {
        content.background {
            if !types.isEmpty {
                ControllerInteraction17(types: types, receivesEvents: receivesEvents)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}
