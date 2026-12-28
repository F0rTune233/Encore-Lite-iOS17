// StoreKit's InvalidRequestError arrived in iOS 18.4. Antigravity (compiled against a newer SDK)
// imports its metadata accessor and its two field getters directly. On iOS 17 the metadata
// accessor would be a weak NULL and the getters would be zero-returning stand-ins, so a
// String-valued `message` would be read as a null reference.
//
// The declaration, field order and conformance are Apple's, from StoreKit.swiftinterface (SDK 26.4):
//   public struct InvalidRequestError : Swift.Error { public let code: Int64; public let message: String }
//
// build_compat compiles this with -module-abi-name StoreKit, so the emitted names are the ones the
// app imports: _$s8StoreKit19InvalidRequestErrorVMn, ...V4codes5Int64Vvg and ...V7messageSSvg.
// StoreKit is deliberately not imported: the iOS 26 SDK already declares the same type, and a
// local declaration is all that is needed for the ABI names.
public struct InvalidRequestError: Error {
    public let code: Int64
    public let message: String
}
