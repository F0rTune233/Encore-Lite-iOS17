// MapKit 18.0 & 26.0 SwiftUI additions on iOS 17.0.
// Built with -module-name EncoreMapKitUI17 -module-abi-name _MapKit_SwiftUI.
import MapKit
import SwiftUI
import UIKit
import _MapKit_SwiftUI

extension MapScaleView {
    // iOS 26 replaced anchorEdge with HorizontalAlignment; forward to native iOS 17 MapScaleView.
    public init(alignment: HorizontalAlignment = .leading, scope: Namespace.ID? = nil) {
        let edge: HorizontalEdge = (alignment == .trailing) ? .trailing : .leading
        self.init(anchorEdge: edge, scope: scope)
    }
}

private struct EncoreMapItemDetailHost: UIViewControllerRepresentable {
    let item: MKMapItem
    let displaysMap: Bool
    let onDismiss: () -> Void

    final class Coordinator: NSObject, MKMapItemDetailViewControllerDelegate {
        var onDismiss: () -> Void
        init(onDismiss: @escaping () -> Void) { self.onDismiss = onDismiss }
        func mapItemDetailViewControllerDidFinish(_ detailViewController: MKMapItemDetailViewController) {
            onDismiss()
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(onDismiss: onDismiss) }

    func makeUIViewController(context: Context) -> MKMapItemDetailViewController {
        let controller = MKMapItemDetailViewController(mapItem: item, displaysMap: displaysMap)
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: MKMapItemDetailViewController, context: Context) {
        context.coordinator.onDismiss = onDismiss
    }
}

extension View {
    nonisolated public func mapItemDetailSheet(
        item: Binding<MKMapItem?>,
        displaysMap: Bool = true
    ) -> some View {
        sheet(isPresented: Binding(
            get: { item.wrappedValue != nil },
            set: { if !$0 { item.wrappedValue = nil } }
        )) {
            if let mapItem = item.wrappedValue {
                EncoreMapItemDetailHost(item: mapItem, displaysMap: displaysMap) {
                    item.wrappedValue = nil
                }
                .ignoresSafeArea()
            }
        }
    }

    nonisolated public func mapItemDetailSheet(
        isPresented: Binding<Bool>,
        item: MKMapItem?,
        displaysMap: Bool = true
    ) -> some View {
        sheet(isPresented: isPresented) {
            if let item {
                EncoreMapItemDetailHost(item: item, displaysMap: displaysMap) {
                    isPresented.wrappedValue = false
                }
                .ignoresSafeArea()
            }
        }
    }

    nonisolated public func mapItemDetailPopover(
        item: Binding<MKMapItem?>,
        displaysMap: Bool = true
    ) -> some View {
        popover(isPresented: Binding(
            get: { item.wrappedValue != nil },
            set: { if !$0 { item.wrappedValue = nil } }
        )) {
            if let mapItem = item.wrappedValue {
                EncoreMapItemDetailHost(item: mapItem, displaysMap: displaysMap) {
                    item.wrappedValue = nil
                }
            }
        }
    }

    nonisolated public func mapItemDetailPopover(
        isPresented: Binding<Bool>,
        item: MKMapItem?,
        displaysMap: Bool = true
    ) -> some View {
        popover(isPresented: isPresented) {
            if let item {
                EncoreMapItemDetailHost(item: item, displaysMap: displaysMap) {
                    isPresented.wrappedValue = false
                }
            }
        }
    }
}
