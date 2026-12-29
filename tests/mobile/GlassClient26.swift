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
            Button(role: .confirm) {}.buttonStyle(.glassProminent).buttonSizing(.flexible)
            Button(role: .close) {}.labelReservedIconWidth(20).labelIconToTitleSpacing(6)
        }
    }
}

@MainActor public struct AccessorySample: View {
    private struct Accessory: View {
        @Environment(\.tabViewBottomAccessoryPlacement) private var placement
        var body: some View { Text(placement == .expanded ? "Expanded" : "Inline") }
    }
    public var body: some View {
        Text("List")
            .tabViewBottomAccessory { Accessory() }
            .safeAreaBar(edge: .top) { Text("Toolbar") }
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

@MainActor public func cornerSample() -> some View {
    VStack {
        Text("Card").glassEffect(.regular, in: ConcentricRectangle())
        Text("Inset").glassEffect(.clear, in: .rect(corners: .concentric(minimum: .fixed(12))))
        ConcentricRectangle(uniformTopCorners: 16, uniformBottomCorners: 8.5)
    }
}

@MainActor public func cardCorners() -> [UICornerConfiguration] {
    [.corners(radius: .containerConcentric(minimum: 6)),
     .uniformEdges(topRadius: .fixed(20), bottomRadius: .fixed(8)),
     .uniformTopRadius(.fixed(18)), .uniformLeftRadius(.fixed(16)),
     .uniformBottomRadius(.fixed(12)), .uniformRightRadius(.fixed(8))]
}
