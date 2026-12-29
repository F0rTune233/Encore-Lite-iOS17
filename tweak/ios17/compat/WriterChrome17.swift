// Pure Writer 1.0.34 uses UIKit views for the floating controls. Only
// inspect named presentation objects; never read editor text or sync data.
import UIKit
import ObjectiveC

private var iconKey: UInt8 = 0
private var footerKey: UInt8 = 0

@MainActor private final class GlyphFit {
    weak var image: UIImageView?
    var applied = CGAffineTransform.identity

    func restore() {
        if let image, image.transform == applied { image.transform = .identity }
        image = nil
    }

    func fit(_ image: UIImageView, to target: CGRect, in host: UIView) {
        guard let parent = image.superview, image.transform.isIdentity,
              !image.bounds.isEmpty, image.layer.animation(forKey: "transform") == nil else { return }
        let r = parent.convert(target, from: host)
        let scale = min(1, r.width / image.bounds.width, r.height / image.bounds.height)
        guard scale.isFinite, scale > 0 else { return }
        applied = CGAffineTransform(translationX: r.midX - image.center.x, y: r.midY - image.center.y)
            .scaledBy(x: scale, y: scale)
        self.image = image
        image.transform = applied
    }
}

@MainActor private final class WriterIconLayout {
    weak var normal: UIImageView?
    weak var inner: UIImageView?
    weak var outline: CAShapeLayer?
    weak var button: UIButton?
    let cloudFit = GlyphFit()
    let textFit = GlyphFit()
    var busy = false

    init(icon: UIView) {
        for child in Mirror(reflecting: icon).children {
            switch child.label {
            case "normalGlyphView": normal = child.value as? UIImageView
            case "innerGlyphView": inner = child.value as? UIImageView
            case "cloudLayer": outline = child.value as? CAShapeLayer
            default: break
            }
        }
    }

    func layout(_ icon: UIView) {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        cloudFit.restore()
        textFit.restore()
        guard !icon.isHidden, icon.alpha > 0.05, !icon.bounds.isEmpty else { return }
        var ancestor = icon.superview
        while let node = ancestor {
            if let b = node as? UIButton { button = b; break }
            if NSStringFromClass(type(of: node)).hasSuffix(".ToolbarFrame") {
                if button == nil {
                    button = Mirror(reflecting: node).children.first { $0.label == "cloudButton" }?.value as? UIButton
                }
                break
            }
            ancestor = node.superview
        }
        let images = [normal, inner].compactMap { $0 }.filter {
            !$0.isHidden && $0.alpha > 0.05 && $0.image != nil && $0.isDescendant(of: icon)
        }
        guard let glyph = images.max(by: { $0.alpha < $1.alpha }) else { return }
        if let b = button, !b.isHidden, let image = b.imageView, image !== glyph,
           image.image != nil, !image.isHidden, image.alpha > 0.05, image.isDescendant(of: b),
           !image.isDescendant(of: icon), b.window === icon.window, b.window != nil,
           let pair = EncoreWriterGeometry.pair(in: b.bounds,
                cloud: image.convert(image.bounds, to: b), glyph: glyph.convert(glyph.bounds, to: b),
                rtl: b.effectiveUserInterfaceLayoutDirection == .rightToLeft),
           image.transform.isIdentity, glyph.transform.isIdentity {
            cloudFit.fit(image, to: pair.0, in: b)
            textFit.fit(glyph, to: pair.1, in: b)
            return
        }
        guard let outline, let path = outline.path, outline.superlayer != nil,
              !outline.isHidden, outline.opacity > 0.05, outline.strokeEnd > outline.strokeStart,
              (outline.strokeColor?.alpha ?? 0) > 0 else { return }
        let cloud = icon.layer.convert(path.boundingBoxOfPath, from: outline)
        if let target = EncoreWriterGeometry.inner(glyph.convert(glyph.bounds, to: icon), in: cloud) {
            textFit.fit(glyph, to: target, in: icon)
        }
    }
}

@MainActor private final class WriterFooter: UIView {
    let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
    let fade = CAGradientLayer()
    let shade = CAGradientLayer()
    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        addSubview(blur)
        layer.addSublayer(shade)
        layer.mask = fade
        fade.colors = [UIColor.clear.cgColor, UIColor.black.cgColor, UIColor.black.cgColor]
        fade.locations = [0, 0.44, 1]
    }
    required init?(coder: NSCoder) { nil }
    override func layoutSubviews() {
        super.layoutSubviews()
        let dark = traitCollection.userInterfaceStyle == .dark
        let color: UIColor = dark ? .black : .white
        blur.frame = bounds
        blur.isHidden = UIAccessibility.isReduceTransparencyEnabled
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shade.frame = bounds
        fade.frame = bounds
        let alpha: CGFloat = blur.isHidden ? 1 : (dark ? 0.79 : 0.73)
        shade.colors = [color.withAlphaComponent(alpha * 0.4).cgColor,
                        color.withAlphaComponent(alpha).cgColor, color.cgColor]
        shade.locations = [0, 0.48, 1]
        CATransaction.commit()
    }
}

@MainActor private func updateFooter(_ controller: UIViewController) {
    guard let root = controller.viewIfLoaded else { return }
    let old = objc_getAssociatedObject(root, &footerKey) as? WriterFooter
    // The book title may be moved to a different container during paging.
    // Anchor to the page's own floating action, never to the shared window.
    guard let fab = Mirror(reflecting: controller).children.first(where: { $0.label == "fab" })?.value as? UIView,
          fab.isDescendant(of: root), fab.window != nil, !fab.bounds.isEmpty else {
        old?.isHidden = true
        return
    }
    let box = fab.convert(fab.bounds, to: root)
    let bottom = root.bounds.maxY - box.maxY
    var front = fab
    var visible = !fab.isHidden && fab.alpha > 0.05
    while let parent = front.superview, parent !== root {
        front = parent
        visible = visible && !parent.isHidden && parent.alpha > 0.05
    }
    guard visible, bottom >= -2, bottom < root.safeAreaInsets.bottom + 65,
          box.height <= 90, front.superview === root, root.bounds.height > 180 else {
        old?.isHidden = true
        return
    }
    let footer = old ?? WriterFooter(frame: .zero)
    if old == nil { objc_setAssociatedObject(root, &footerKey, footer, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    if footer.superview !== root { root.insertSubview(footer, belowSubview: front) }
    let y = box.minY - 36
    footer.frame = CGRect(x: root.bounds.minX, y: y, width: root.bounds.width, height: root.bounds.maxY - y)
    footer.isHidden = false
    footer.setNeedsLayout()
}

@MainActor @_cdecl("encoreWriterLayout17")
public func encoreWriterLayout17(_ object: NSObject) {
    if let controller = object as? UIViewController {
        updateFooter(controller)
    } else if let icon = object as? UIView {
        let state: WriterIconLayout
        if let stored = objc_getAssociatedObject(icon, &iconKey) as? WriterIconLayout { state = stored }
        else {
            state = WriterIconLayout(icon: icon)
            objc_setAssociatedObject(icon, &iconKey, state, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
        UIView.performWithoutAnimation { state.layout(icon) }
    }
}
