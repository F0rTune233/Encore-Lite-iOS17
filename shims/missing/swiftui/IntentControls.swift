// Controls that perform an app intent, outside a widget. Compiled with the ABI name _AppIntents_SwiftUI.
import AppIntents
import SwiftUI

@available(iOS 17.0, *)
extension Toggle {
    public init<I: AppIntent>(isOn: Bool, intent: I, @ViewBuilder label: () -> Label) {
        self.init(isOn: Binding(get: { isOn }, set: { _ in Task { _ = try? await intent.perform() } }), label: label)
    }
}
extension View {
    public func accessibilityAction<I: AppIntent>(_ kind: AccessibilityActionKind, intent: I)
        -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        accessibilityAction(kind) { Task { _ = try? await intent.perform() } }
    }
}

#if ENCORE_IOS26
import UIKit

@_silgen_name("encoreSetViewEntity17")
@MainActor private func setViewEntity17(_ view: UIView, _ entity: EntityIdentifier?)

private struct EntityView17: UIViewRepresentable {
    let entity: EntityIdentifier?
    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        return view
    }
    func updateUIView(_ view: UIView, context: Context) {
        setViewEntity17(view, entity)
    }
    static func dismantleUIView(_ view: UIView, coordinator: ()) {
        setViewEntity17(view, nil)
    }
}
extension View {
    nonisolated public func appEntityIdentifier(_ identifier: EntityIdentifier?) -> some View {
        background { EntityView17(entity: identifier).allowsHitTesting(false) }
    }
}
#endif
