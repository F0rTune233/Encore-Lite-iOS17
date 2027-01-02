// LockedCameraCapture (iOS 18), the part that an app itself calls: what its camera on the Lock Screen has left for it. There is no such camera,
// so there is nothing, now or later. Camera apps ask in their first second, and the call led nowhere (Blackmagic Camera, issue 37; Leica LUX).
import Foundation

public final class LockedCameraCaptureManager: Sendable {
    // Keep the SDK case order. The iOS 17 build uses Swift’s resilient descriptors.
    public enum SessionContentUpdate: Sendable {
        case initial(urls: [URL])
        case added(url: URL)
        case removed(url: URL)
    }
    public static let shared = LockedCameraCaptureManager()
    init() {}
    public var sessionContentURLs: [URL] { [] }
    public var sessionContentUpdates: some AsyncSequence {
        // There is no capture extension on 17. Yield the real empty initial
        // state, then finish instead of suspending a consumer indefinitely.
        AsyncStream<SessionContentUpdate> { updates in
            updates.yield(.initial(urls: sessionContentURLs))
            updates.finish()
        }
    }
    public func invalidateSessionContent(at url: URL) async throws {
        try Task.checkCancellation()
        // Never remove arbitrary files for a URL the service did not vend.
        throw CocoaError(.fileNoSuchFile)
    }
    public func beginDelayingAppearance() {}
    public func endDelayingAppearance() {}
}
