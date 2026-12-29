// Single functions of iOS 18 in several frameworks, under their own names.
import AVFoundation
import CoreML
import Foundation

extension FloatingPointFormatStyle.Currency {
    // iOS 17's style has nowhere to keep a notation: the whole amount is written.
    @_silgen_name("$s10Foundation24FloatingPointFormatStyleV8CurrencyV8notationyAEyx_GAA06NumberdE13ConfigurationO8NotationVF")
    public func encoreNotation(_ notation: NumberFormatStyleConfiguration.Notation) -> FloatingPointFormatStyle<Value>.Currency { self }
}

// The SDK can emit calls to isolation-aware load overloads and
// AVPartialAsyncProperty.backDeployedKey which are absent on 17.0.
// Use the original key loader with a status check for every requested key.
private func loadCompositionKeys17(_ source: AVAsynchronousKeyValueLoading,
                                   _ keys: [String]) async throws {
    try Task.checkCancellation()
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
        source.loadValuesAsynchronously(forKeys: keys) {
            for key in keys {
                var error: NSError?
                let state = source.statusOfValue(forKey: key, error: &error)
                if state == .cancelled {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                if state != .loaded {
                    continuation.resume(throwing: error ?? NSError(domain: AVFoundationErrorDomain,
                        code: AVError.Code.unknown.rawValue,
                        userInfo: [NSLocalizedDescriptionKey: "Could not load composition property " + key]))
                    return
                }
            }
            continuation.resume()
        }
    }
    try Task.checkCancellation()
}

private func loadedTracks17(_ asset: AVAsset) -> [AVAssetTrack] { asset.tracks }

extension AVMutableComposition {
    @_silgen_name("$sSo20AVMutableCompositionC12AVFoundationE15insertTimeRange_2of2at9isolationySo06CMTimeF0a_So7AVAssetCSo0J0aScA_pSgYitYaKF")
    public final func encoreInsert(_ timeRange: CMTimeRange, of asset: AVAsset, at time: CMTime, isolation: isolated (any Actor)?) async throws {
        try await loadCompositionKeys17(asset, ["tracks"])
        for track in loadedTracks17(asset) {
            try await loadCompositionKeys17(track, ["timeRange", "segments", "enabled"])
        }
        try Task.checkCancellation()
        try { try insertTimeRange(timeRange, of: asset, at: time) }()
    }
}
