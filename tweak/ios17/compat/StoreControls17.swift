// The product views, task states, purchase actions and subscription controls
// belong to the iOS 17 StoreKit overlay. Keep only the later additions here.
import StoreKit
import SwiftUI
import _StoreKit_SwiftUI

public struct SubscriptionStoreControlPlacementKey: Hashable, Sendable {
    let name: String
    public static var scrollView: Self { Self(name: "scrollView") }
    public static var bottomBar: Self { Self(name: "bottomBar") }
    public static var buttonsInBottomBar: Self { Self(name: "buttonsInBottomBar") }
    static var automatic: Self { Self(name: "automatic") }
}
public protocol SubscriptionStoreControlPlacement: RawRepresentable where RawValue == SubscriptionStoreControlPlacementKey { static var automatic: Self { get } }
public struct AutomaticSubscriptionStoreControlPlacement: SubscriptionStoreControlPlacement {
    public let rawValue: SubscriptionStoreControlPlacementKey
    public init(rawValue: SubscriptionStoreControlPlacementKey) { self.rawValue = rawValue }
    public static var automatic: Self { Self(rawValue: .automatic) }
    public static var scrollView: Self { Self(rawValue: .scrollView) }
    public static var bottomBar: Self { Self(rawValue: .bottomBar) }
    public static var buttonsInBottomBar: Self { Self(rawValue: .buttonsInBottomBar) }
}
extension View {
    // Forward the fill to the native picker. Its iOS 17 item outline is fixed.
    // Clipping the enclosing subscription view would also clip the controls.
    nonisolated public func subscriptionStorePickerItemBackground(_ style: some ShapeStyle, in shape: some Shape) -> some View {
        subscriptionStorePickerItemBackground(style)
    }
    @usableFromInline func automaticSubscriptionStorePickerItemBackgroundInternal(_ style: (some ShapeStyle)?) -> some View { background(style.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.clear)) }
    @usableFromInline func subscriptionStorePickerOptionStrokeInternal(style: some ShapeStyle, lineWidth: CGFloat = 1.0) -> some View { overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(style, lineWidth: lineWidth)) }
}

// The native iOS 17 store controls determine eligibility and pricing. Do
// not request a signature or display a discount they cannot apply.
extension View {
    nonisolated public func subscriptionPromotionalOffer(offer: @escaping (_ product: Product, _ subscriptionInfo: Product.SubscriptionInfo) -> Product.SubscriptionOffer?,
                                                         signature: @escaping (_ product: Product, _ subscriptionInfo: Product.SubscriptionInfo, _ promotionalOffer: Product.SubscriptionOffer) async throws -> Product.SubscriptionOffer.Signature) -> some View { self }
    nonisolated public func preferredSubscriptionOffer(_ offer: @escaping (_ product: Product, _ subscription: Product.SubscriptionInfo, _ eligibleOffers: [Product.SubscriptionOffer]) -> Product.SubscriptionOffer?) -> some View { self }

    // iOS 26.0–26.4 StoreKit SwiftUI modifiers (pass-through on iOS 17).
    nonisolated public func subscriptionIntroductoryOffer(
        applyOffer: @escaping (_ product: Product, _ subscriptionInfo: Product.SubscriptionInfo) -> Bool,
        compactJWS: @escaping (_ product: Product, _ subscriptionInfo: Product.SubscriptionInfo) async throws -> String
    ) -> some View { self }

    nonisolated public func subscriptionPromotionalOffer(
        offer: @escaping (_ product: Product, _ subscriptionInfo: Product.SubscriptionInfo) -> Product.SubscriptionOffer?,
        compactJWS: @escaping (_ product: Product, _ subscriptionInfo: Product.SubscriptionInfo, _ promotionalOffer: Product.SubscriptionOffer) async throws -> String
    ) -> some View { self }

    nonisolated public func appStoreMerchandising(
        isPresented: Binding<Bool>,
        kind: AppStoreMerchandisingKind,
        onDismiss: ((Result<AppStoreMerchandisingKind.PresentationResult, any Error>) async -> Void)? = nil
    ) -> some View { self }

    nonisolated public func preferredSubscriptionPricingTerms(
        _ pricingTerms: @escaping (_ product: Product, _ subscriptionInfo: Product.SubscriptionInfo) -> Product.SubscriptionInfo.PricingTerms?
    ) -> some View { self }
}
