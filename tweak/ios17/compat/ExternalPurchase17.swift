// StoreKit 17.4, 18.1, and 26.0–26.5 additions on iOS 17.0.
// Built with -module-name EncoreExternalPurchase17 -module-abi-name StoreKit
// and -enable-experimental-feature ModuleSelector.
import Foundation
import StoreKit
import UIKit

// MARK: - iOS 17.4 ExternalPurchase notice sheet (ExternalPurchase.canPresent lives in StoreKitMore.swift)

extension ExternalPurchase {
    public enum NoticeResult: Hashable, Sendable {
        case cancelled
        case continuedWithExternalPurchaseToken(String)
    }

    public static func presentNoticeSheet() async throws -> ExternalPurchase.EncoreExternalPurchase17::NoticeResult {
        try Task.checkCancellation()
        throw StoreKitError.notEntitled
    }
}

// MARK: - iOS 18.1 ExternalPurchaseCustomLink

public enum ExternalPurchaseCustomLink: Sendable {
    public enum NoticeType: Hashable, Sendable {
        case withinApp
        case browser
    }

    public enum NoticeResult: Hashable, Sendable {
        case cancelled
        case continued
    }

    public struct Token: Hashable, Sendable {
        public let value: String
        public init(value: String) { self.value = value }
    }

    public static var isEligible: Bool {
        get async { false }
    }

    public static func showNotice(
        type: EncoreExternalPurchase17::ExternalPurchaseCustomLink.NoticeType
    ) async throws -> EncoreExternalPurchase17::ExternalPurchaseCustomLink.NoticeResult {
        try Task.checkCancellation()
        throw StoreKitError.notEntitled
    }

    public static func token(
        for tokenType: String
    ) async throws -> EncoreExternalPurchase17::ExternalPurchaseCustomLink.Token? {
        try Task.checkCancellation()
        return nil
    }
}

// MARK: - iOS 26.0 AppStoreMerchandisingKind & iOS 26.2 AppStore.ageRatingCode

public struct AppStoreMerchandisingKind: Hashable, Sendable {
    public enum PresentationResult: Sendable {
        case dismissed
        case purchaseCompleted(Product.PurchaseResult)
    }

    private let bundleID: String

    private init(bundleID: String) {
        self.bundleID = bundleID
    }

    public static func subscriptionBundle(_ bundleID: String) -> EncoreExternalPurchase17::AppStoreMerchandisingKind {
        Self(bundleID: bundleID)
    }
}

extension AppStore {
    @MainActor
    public static func presentMerchandising(
        _ kind: EncoreExternalPurchase17::AppStoreMerchandisingKind,
        from viewController: UIViewController
    ) async throws -> EncoreExternalPurchase17::AppStoreMerchandisingKind.PresentationResult {
        try Task.checkCancellation()
        throw StoreKitError.notEntitled
    }

    public static var ageRatingCode: Int? { nil }
}

// MARK: - iOS 26.4 Subscription billing plans & pricing terms (also resolves _StoreKit_SwiftUI references)

extension Product.SubscriptionInfo {
    public typealias BillingPeriod = Product.SubscriptionPeriod

    public struct BillingPlanType: RawRepresentable, Hashable, Sendable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        public static let monthly = Self(rawValue: "monthly")
        public static let upFront = Self(rawValue: "upFront")
    }

    public struct CommitmentInfo: Equatable, Hashable, Sendable {
        public let period: Product.SubscriptionPeriod
        public let price: Decimal
        public let displayPrice: String

        public static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.period.unit == rhs.period.unit
                && lhs.period.value == rhs.period.value
                && lhs.price == rhs.price
                && lhs.displayPrice == rhs.displayPrice
        }

        public func hash(into hasher: inout Hasher) {
            hasher.combine(period.unit)
            hasher.combine(period.value)
            hasher.combine(price)
            hasher.combine(displayPrice)
        }
    }

    public struct PricingTerms: Equatable, Hashable, Sendable {
        public let billingPlanType: Product.SubscriptionInfo.EncoreExternalPurchase17::BillingPlanType
        public let billingPeriod: Product.SubscriptionPeriod
        public let billingPrice: Decimal
        public let billingDisplayPrice: String
        public let commitmentInfo: Product.SubscriptionInfo.EncoreExternalPurchase17::CommitmentInfo
        public let subscriptionOffers: [Product.SubscriptionOffer]

        public subscript(offers offerType: Product.SubscriptionOffer.OfferType) -> [Product.SubscriptionOffer] {
            subscriptionOffers.filter { $0.type == offerType }
        }

        public static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.billingPlanType == rhs.billingPlanType
                && lhs.billingPeriod.unit == rhs.billingPeriod.unit
                && lhs.billingPeriod.value == rhs.billingPeriod.value
                && lhs.billingPrice == rhs.billingPrice
                && lhs.billingDisplayPrice == rhs.billingDisplayPrice
                && lhs.commitmentInfo == rhs.commitmentInfo
                && lhs.subscriptionOffers.map(\.id) == rhs.subscriptionOffers.map(\.id)
        }

        public func hash(into hasher: inout Hasher) {
            hasher.combine(billingPlanType)
            hasher.combine(billingPeriod.unit)
            hasher.combine(billingPeriod.value)
            hasher.combine(billingPrice)
            hasher.combine(billingDisplayPrice)
            hasher.combine(commitmentInfo)
            hasher.combine(subscriptionOffers.map(\.id))
        }
    }

    public var pricingTerms: [Product.SubscriptionInfo.EncoreExternalPurchase17::PricingTerms] { [] }
}

extension Product.PurchaseOption {
    public static func billingPlanType(
        _ billingPlanType: Product.SubscriptionInfo.EncoreExternalPurchase17::BillingPlanType
    ) -> Product.PurchaseOption {
        .quantity(1)
    }

    @_silgen_name("$s8StoreKit7ProductV14PurchaseOptionV28introductoryOfferEligibility10compactJWSAESS_tFZ")
    public static func encoreIntroductoryOfferEligibility17(compactJWS: String) -> Product.PurchaseOption {
        .custom(key: "introductoryOfferEligibility", value: compactJWS)
    }
}

// MARK: - iOS 18.4–26.4 AppTransaction & Transaction JSON-backed accessors

private func encoreStoreKitJSON17(_ data: Data) -> [String: Any] {
    (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
}

extension AppTransaction {
    // Returning an empty Swift String instead of falling through to a zero stand-in
    // prevents NULL-pointer String dereferences when callers compare appTransactionID.
    public var encoreAppTransactionID17: String {
        @_silgen_name("$s8StoreKit14AppTransactionV03appD2IDSSvg")
        get {
            (encoreStoreKitJSON17(jsonRepresentation)["appTransactionId"] as? String) ?? ""
        }
    }
}

extension Transaction {
    public var encorePriceStorage17: Decimal? {
        @_silgen_name("$s8StoreKit11TransactionV12priceStorageSo9NSDecimalaSgvg")
        get {
            guard let number = encoreStoreKitJSON17(jsonRepresentation)["price"] as? NSNumber else { return nil }
            return number.decimalValue / 1000
        }
    }

    public var encoreCurrencyStorage17: Locale.Currency? {
        @_silgen_name("$s8StoreKit11TransactionV15currencyStorage10Foundation6LocaleV8CurrencyVSgvg")
        get {
            (encoreStoreKitJSON17(jsonRepresentation)["currency"] as? String).map { Locale.Currency($0) }
        }
    }

    public var encoreBillingPlanType17: Product.SubscriptionInfo.EncoreExternalPurchase17::BillingPlanType? {
        @_silgen_name("$s8StoreKit11TransactionV15billingPlanTypeAA7ProductV16SubscriptionInfoV07BillingeF0VSgvg")
        get {
            (encoreStoreKitJSON17(jsonRepresentation)["billingPlanType"] as? String).map {
                Product.SubscriptionInfo.EncoreExternalPurchase17::BillingPlanType(rawValue: $0)
            }
        }
    }
}

// MARK: - iOS 26.5 SKError.paymentMethodBindingConfigurationRequired
// Product.PurchaseError.paymentMethodBindingConfigurationRequired's resilient enum
// case tag (...yA2EmFWC) is exported in FrameworkSymbols26.m.

extension SKError {
    public static var paymentMethodBindingConfigurationRequired: SKError.Code {
        SKError.Code.paymentMethodBindingConfigurationRequired
    }
}
