// SwiftUI 17 materials sample the backdrop. The specular wash and rim
// remain visible even when there is no detail to blur, e.g. a black canvas.
// Pure regular glass (no tint) also gets an opaque backing: on a flat or
// static backdrop the material alone nearly disappears, leaving the
// control's shape and labels hard to read. Clear and tinted glass keep
// their translucency.
import SwiftUI

struct EncoreGlassSurface<S: Shape>: View {
    let shape: S
    let clear: Bool
    let tint: Color?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var opaque

    nonisolated init(shape: S, clear: Bool, tint: Color?) {
        self.shape = shape
        self.clear = clear
        self.tint = tint
    }

    private var pureRegularGlass: Bool { !clear && tint == nil }

    var body: some View {
        let dark = scheme == .dark
        let high = contrast == .increased
        let edge = dark ? Color.white : Color.black
        let material: Material = clear ? .ultraThin : .thin
        ZStack {
            if opaque {
                shape.fill(Color(white: dark ? 0.19 : 0.95))
            } else {
                if pureRegularGlass {
                    shape.fill(Color(white: dark ? 0.16 : 0.96))
                }
                shape.fill(material)
            }
            if let tint { shape.fill(tint.opacity(clear ? 0.10 : 0.18)) }
            shape.fill(LinearGradient(
                colors: [.white.opacity(dark ? (clear ? 0.10 : 0.16) : 0.32),
                         .white.opacity(dark ? 0.035 : 0.06), edge.opacity(0.055)],
                startPoint: .topLeading, endPoint: .bottomTrailing))
            // Clip half of the stroke so the rim never exceeds the caller's shape.
            shape.stroke(LinearGradient(
                colors: [edge.opacity(high ? 0.70 : (dark ? 0.40 : 0.21)),
                         edge.opacity(high ? 0.40 : (dark ? 0.16 : 0.11)),
                         edge.opacity(high ? 0.55 : (dark ? 0.28 : 0.16))],
                startPoint: .topLeading, endPoint: .bottomTrailing),
                lineWidth: high ? 3 : 2).clipShape(shape)
        }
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
