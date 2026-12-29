// Compile against the real SDK, without importing any of the fallback sources.
// Omitting 'in:' deliberately exercises the SDK's default shape and witnesses.
import SwiftUI
import UIKit

@MainActor public func glassSample(_ namespace: Namespace.ID) -> some View {
    GlassEffectContainer(spacing: 12) {
        HStack {
            Image(systemName: "cloud")
                .glassEffect(.regular.interactive())
                .glassEffectID("cloud", in: namespace)
                .glassEffectTransition(.materialize)
            Image(systemName: "sun.max")
                .glassEffect(.clear.tint(.blue), in: Circle())
                .glassEffectUnion(id: 1, namespace: namespace)
            Button("OK") {}.buttonStyle(.glass(.clear))
            Button("Done") {}.buttonStyle(.glassProminent)
        }
    }
}

@MainActor public func glassButtons() -> [UIButton.Configuration] {
    [.glass(), .clearGlass(), .prominentGlass(), .prominentClearGlass()]
}

@MainActor public func glassView() -> UIVisualEffectView {
    let glass = UIGlassEffect(style: .regular)
    glass.isInteractive = true
    glass.tintColor = .systemBlue
    let host = UIVisualEffectView(effect: UIGlassContainerEffect())
    host.contentView.addSubview(UIVisualEffectView(effect: glass))
    return host
}
