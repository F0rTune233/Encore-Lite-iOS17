import SwiftUI

@main struct ContainerShapeList17Test {
    @MainActor static func main() {
        let single = Text("Card")
            .padding(8)
            .modifier(EncoreCorners26::_ContainerRoundedRectangularShapeModifier(shape: RoundedRectangle(cornerRadius: 12)))
        precondition(ImageRenderer(content: single).cgImage != nil)

        // Multi-view containers (VStack + ForEach + Group) invoke ViewModifier._makeViewList.
        // Previously _ContainerRoundedRectangularShapeModifier had Body == Never and statically
        // called _ContainerShapeModifier._makeViewList (ViewModifier.PAAE), trapping on iOS 17.0.
        let list = VStack {
            Group {
                Text("Header")
                ForEach(0..<3, id: \.self) { index in
                    Text("Row \(index)")
                        .padding(4)
                        .background(ContainerRelativeShape().fill(Color.blue))
                }
            }
            .modifier(EncoreCorners26::_ContainerRoundedRectangularShapeModifier(shape: RoundedRectangle(cornerRadius: 16)))

            ForEach(0..<2, id: \.self) { index in
                Text("Capsule \(index)")
            }
            .modifier(EncoreCorners26::_ContainerRoundedRectangularShapeModifier(shape: Capsule()))
        }
        precondition(ImageRenderer(content: list).cgImage != nil)

        // Check that the list path preserves sibling count and dimensions.
        let measured = VStack(spacing: 0) {
            Group {
                Color.red.frame(width: 24, height: 7)
                Color.blue.frame(width: 24, height: 13)
            }
            .modifier(EncoreCorners26::_ContainerRoundedRectangularShapeModifier(shape: Capsule()))
            Color.green.frame(width: 24, height: 9)
        }
        let pixels = ImageRenderer(content: measured).cgImage
        precondition(pixels?.width == 24 && pixels?.height == 29)

        print("Verified _ContainerRoundedRectangularShapeModifier single-view and multi-view list rendering")
    }
}
