// Compile against the real SDK, without importing any of the fallback sources.
// Omitting 'in:' deliberately exercises the SDK's default shape and witnesses.
import CoreText
import SwiftUI
import Symbols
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
            .safeAreaBar(edge: .leading) { Text("Side") }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .scrollEdgeEffectHidden(false, for: .top)
            .tabBarMinimizeBehavior(.onScrollDown)
            .listSectionIndexVisibility(.hidden)
            .sliderThumbVisibility(.hidden)
            .backgroundExtensionEffect()
            .searchToolbarBehavior(.minimize)
            .toolbar {
                ToolbarSpacer(.fixed)
                ToolbarSpacer(.flexible)
                DefaultToolbarItem(kind: .search)
            }
    }
}

@available(iOS 26.1, *)
@MainActor public func accessoryEnabledSample() -> some View {
    Text("List").tabViewBottomAccessory(isEnabled: true) { Text("On") }
}

@MainActor public func glassButtons() -> [UIButton.Configuration] {
    [.glass(), .clearGlass(), .prominentGlass(), .prominentClearGlass()]
}

@MainActor public func inlineBar() -> some View {
    Text("Page").safeAreaBar(edge: .bottom) {
        Image(systemName: "cloud")
        Text("TXT")
    }.toolbar {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button("Cloud") {}
            Button("Format") {}
        }.sharedBackgroundVisibility(.visible)
        ToolbarSpacer(.fixed, placement: .topBarTrailing)
        ToolbarItem(placement: .topBarTrailing) {
            Image(systemName: "ellipsis")
        }.sharedBackgroundVisibility(.hidden)
    }
}

@MainActor public func transitionSample(_ transition: UISymbolContentTransition?) -> UISymbolContentTransition? {
    var config = UIButton.Configuration.glass()
    config.symbolContentTransition = transition
    return config.symbolContentTransition
}

@MainActor public func glassView() -> UIVisualEffectView {
    let glass = UIGlassEffect(style: .regular)
    glass.isInteractive = true
    glass.tintColor = .systemBlue
    let group = UIGlassContainerEffect()
    group.spacing = 12
    let host = UIVisualEffectView(effect: group)
    host.frame = CGRect(x: 0, y: 0, width: 196, height: 126)
    let member = UIVisualEffectView(effect: glass)
    member.frame = CGRect(x: 10, y: 8, width: 52, height: 32)
    host.contentView.addSubview(member)
    let action = UIButton(configuration: .prominentClearGlass(), primaryAction: nil)
    action.frame = CGRect(x: 70, y: 8, width: 84, height: 32)
    action.setTitle("Details", for: .normal)
    host.contentView.addSubview(action)
    let row = UILabel(frame: CGRect(x: 12, y: 58, width: 168, height: 40))
    row.text = "Menu content"
    host.contentView.addSubview(row)
    return host
}

@MainActor public func tabShelf(_ tabs: UITabBarController, _ item: UIBarButtonItem) -> String? {
    let accessory = UITabAccessory(contentView: UILabel())
    accessory.contentView.registerForTraitChanges([UITraitTabAccessoryEnvironment.self]) {
        (view: UIView, _: UITraitCollection) in
        view.isHidden = view.traitCollection.tabAccessoryEnvironment == .inline
    }
    tabs.bottomAccessory = accessory
    tabs.setBottomAccessory(nil, animated: true)
    item.badge = .indicator()
    item.badge = .string("New")
    var badge = UIBarButtonItem.Badge.count(7)
    badge.foregroundColor = .white
    badge.backgroundColor = .systemRed
    badge.font = .preferredFont(forTextStyle: .caption1)
    item.badge = badge
    return item.badge?.stringValue
}

@MainActor public func cornerSample() -> some View {
    VStack {
        Text("Card").glassEffect(.regular, in: ConcentricRectangle())
        Text("Rounded").background(.thinMaterial, in: ContainerRelativeShape())
            .containerShape(RoundedRectangle(cornerRadius: 13))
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

@MainActor public func scrollAndSymbols(_ scroll: UIScrollView, _ view: UIView, _ nav: UINavigationItem) -> some View {
    let interaction = UIScrollEdgeElementContainerInteraction()
    interaction.scrollView = scroll
    interaction.edge = .bottom
    view.addInteraction(interaction)
    scroll.topEdgeEffect.style = .soft
    scroll.bottomEdgeEffect.isHidden = true
    view.cornerConfiguration = .capsule(maximumRadius: 12)
    nav.subtitle = "Details"
    let _ = [DrawOnSymbolEffect.drawOn.wholeSymbol, DrawOnSymbolEffect.drawOn.individually]
    let _ = [DrawOffSymbolEffect.drawOff.byLayer, DrawOffSymbolEffect.drawOff.nonReversed, DrawOffSymbolEffect.drawOff.reversed]
    return Image(systemName: "star")
        .navigationSubtitle("Subtitle")
        .transition(.symbolEffect(.drawOn.byLayer))
}

@MainActor public func textSample(_ font: Font, in context: Font.Context) -> some View {
    let size = font.resolve(in: context).pointSize
    return Text("A").font(font.scaled(by: 1.2)).lineHeight(.exact(points: size * 1.5))
}

@MainActor public func subtitleSample(_ resource: LocalizedStringResource, _ toolbar: SearchToolbarBehavior) -> some View {
    Text(verbatim: String(toolbar.hashValue))
        .navigationSubtitle(resource)
}

@MainActor public func mirroredBackground(_ view: UIView, enabled: Bool) -> UIBackgroundExtensionView {
    let extensionView = UIBackgroundExtensionView(frame: view.frame)
    extensionView.automaticallyPlacesContentView = enabled
    extensionView.contentView = view
    return extensionView
}

@MainActor public func extendedBackground(enabled: Bool) -> some View {
    Color.blue.backgroundExtensionEffect(isEnabled: enabled)
}

@MainActor public func swiftUI26Sample(
    _ namespace: Namespace.ID,
    _ resource: LocalizedStringResource,
    _ url: URL,
    _ openURL: OpenURLAction,
    _ env: EnvironmentValues,
    _ value: Binding<Double>,
    _ radii: RectangleCornerRadii
) -> some View {
    openURL(url, prefersInApp: true)
    let _ = OpenURLAction.Result.systemAction(url, prefersInApp: true)
    let _ = [SensoryFeedback.press(.button), SensoryFeedback.release(.slider), SensoryFeedback.selection(.on)]
    let hdr = Color.red.exposureAdjust(0.5).headroom(2.0).resolveHDR(in: env)
    let _ = Color(hdr)
    let cornerSet: Edge.Corner.Set = .top
    let _ = cornerSet.contains(.topLeading) ? radii[.topLeading] : radii[.bottomTrailing]
    let styledFont = Font.default.bold(true).italic(false).monospaced(true).smallCaps(true).pointSize(15)
    return VStack {
        LabeledContent(resource, value: "Ready")
            .font(styledFont)
            .listRowInsets(.horizontal, 12)
            .sectionIndexLabel("A")
            .symbolColorRenderingMode(.gradient)
            .symbolVariableValueMode(.draw)
            .tabViewSearchActivation(.searchTabSelection)
            .onOpenURL(prefersInApp: true)
            .onInteractiveResizeChange { _ in }
            .textInputFormattingControlVisibility(.hidden, for: .contextMenu)
            .clipShape(.rect(uniformTopCorners: .fixed(12), uniformBottomCorners: .concentric))
        Image(systemName: "star")
            .symbolColorRenderingMode(.flat)
            .symbolVariableValueMode(.color)
        Slider(
            value: value,
            in: 0.0...10.0,
            neutralValue: 5.0,
            enabledBounds: 1.0...9.0,
            label: { Text("Level") },
            currentValueLabel: { Text("5") },
            minimumValueLabel: { Text("0") },
            maximumValueLabel: { Text("10") },
            ticks: {
                SliderTick(0.0)
                SliderTick(5.0)
                SliderTick(10.0)
            }
        )
    }.toolbar {
        ToolbarItem(placement: .largeTitle) { Text("Title") }
            .matchedTransitionSource(id: "title", in: namespace)
        ToolbarItem(placement: .subtitle) { Text("Sub") }
        ToolbarItem(placement: .largeSubtitle) { Text("LargeSub") }
    }
}
