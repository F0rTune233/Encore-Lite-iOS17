// Bind both handlers to a view-local interaction. On 17.0 UIKit has no
// hardware capture event source. Do not intercept volume buttons or invent
// events. If present, AVKit supplies the real event and its phase.
import AVKit
import UIKit
import SwiftUI

private struct CaptureAttachment17: UIViewRepresentable {
    let enabled: Bool
    let primary: (AVCaptureEvent) -> Void
    let secondary: (AVCaptureEvent) -> Void

    @MainActor final class Coordinator {
        var callbacks: CaptureAttachment17?
        lazy var interaction = AVCaptureEventInteraction(primary: { [weak self] event in
            guard let current = self?.callbacks, current.enabled else { return }
            current.primary(event)
        }, secondary: { [weak self] event in
            guard let current = self?.callbacks, current.enabled else { return }
            current.secondary(event)
        })
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        return view
    }
    func updateUIView(_ view: UIView, context: Context) {
        let owner = context.coordinator
        owner.callbacks = self
        let interaction = owner.interaction
        interaction.isEnabled = enabled
        if interaction.view !== view { view.addInteraction(interaction) }
    }
    static func dismantleUIView(_ view: UIView, coordinator: Coordinator) {
        coordinator.callbacks = nil
        let interaction = coordinator.interaction
        interaction.isEnabled = false
        if interaction.view === view { view.removeInteraction(interaction) }
    }
}

extension View {
    public func onCameraCaptureEvent(isEnabled: Bool = true, action: @escaping (AVCaptureEvent) -> Void) -> some View {
        background { CaptureAttachment17(enabled: isEnabled, primary: action, secondary: action).allowsHitTesting(false) }
    }
    public func onCameraCaptureEvent(isEnabled: Bool = true, primaryAction: @escaping (AVCaptureEvent) -> Void,
                                     secondaryAction: @escaping (AVCaptureEvent) -> Void) -> some View {
        background { CaptureAttachment17(enabled: isEnabled, primary: primaryAction, secondary: secondaryAction).allowsHitTesting(false) }
    }
}
