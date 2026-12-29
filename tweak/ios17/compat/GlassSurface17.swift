import SwiftUI

// Never put a solid plate behind a live Material. On an empty canvas the
// wash and the two opposing highlights still describe the contour.
struct EncoreGlassSurface<S: Shape>: View {
    let shape: S
    let clear: Bool
    let tint: Color?
    let pressed: Bool
    let prominent: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    nonisolated init(shape: S, clear: Bool, tint: Color?, pressed: Bool = false, prominent: Bool = false) {
        self.shape = shape
        self.clear = clear
        self.tint = tint
        self.pressed = pressed
        self.prominent = prominent
    }

    var body: some View {
        let dark = scheme == .dark
        let high = contrast == .increased
        let base = Color(white: dark ? 0.16 : 0.96)
        let edge = dark ? Color.white : Color.black
        let material: Material = clear ? .ultraThin : .thin
        let glint = Color.white.opacity(pressed ? 0.94 : (dark ? 0.58 : 0.82))
        let shade = edge.opacity(high ? 0.70 : (dark ? 0.23 : 0.22))
        ZStack {
            if opaque {
                shape.fill(base)
            } else {
                shape.fill(material)
                shape.fill(base.opacity(clear ? 0.035 : (high ? 0.42 : 0.16)))
            }
            if prominent {
                shape.fill(.tint.opacity(opaque ? 1 : 0.90))
            } else if let tint {
                shape.fill(tint.opacity(clear ? 0.14 : 0.24))
            }
            shape.fill(LinearGradient(
                colors: [.white.opacity(pressed ? 0.34 : (clear ? 0.10 : 0.18)),
                         .white.opacity(pressed ? 0.12 : 0.015), .black.opacity(dark ? 0.09 : 0.045)],
                startPoint: .topLeading, endPoint: .bottomTrailing))
            // Keep shadows off the material itself so it can sample the backdrop.
            shape.stroke(LinearGradient(
                colors: [glint, shade, glint, shade],
                startPoint: .topLeading, endPoint: .bottomTrailing),
                lineWidth: high ? 3 : 2)
                .clipShape(shape)
                .shadow(color: .black.opacity(dark ? 0.32 : 0.18), radius: 2, y: 1)
        }
        .scaleEffect(pressed && !reduceMotion ? 1.035 : 1)
        .animation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.74), value: pressed)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// EmptyView is removed by the toolbar builder. A clear, fixed-size view
// retains a real gap without adding a button or an accessibility target.
struct EncoreToolbarGap: View {
    let fixed: Bool
    var body: some View {
        Group {
            if fixed {
                Color.clear.frame(width: 10, height: 1).fixedSize()
            } else {
                Spacer(minLength: 8)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
