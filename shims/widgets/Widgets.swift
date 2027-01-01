import WidgetKit
import AppIntents

extension WidgetInfo {
    // Widgets with an App Intents configuration always run with their default intent here (IntentConfiguration.swift).
    @available(macOS 14.0, *)
    @_silgen_name("$s9WidgetKit0A4InfoV25widgetConfigurationIntent2ofxSgxm_t10AppIntents0aeF0RzlF")
    public func encoreConfigurationIntent<Intent: WidgetConfigurationIntent>(of type: Intent.Type) -> Intent? { nil }
}

extension WidgetCenter {
    @_silgen_name("$s9WidgetKit0A6CenterC21currentConfigurationsSayAA0A4InfoVGyYaKFTj")
    public func encoreConfigurations() async throws -> [WidgetInfo] {
        try await withCheckedThrowingContinuation { continuation in
            getCurrentConfigurations { result in
                switch result {
                case .success(let info): continuation.resume(returning: info)
                case .failure(let error): continuation.resume(throwing: error)
                }
            }
        }
    }
}

extension WidgetCenter {
    // iOS 17 reads relevance from timeline entries. Rebuild only the requested kind.
    @_silgen_name("$s9WidgetKit0A6CenterC19invalidateRelevance6ofKindySS_tF")
    public func encoreInvalidateRelevance(ofKind kind: String) { reloadTimelines(ofKind: kind) }
}
