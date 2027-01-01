// The speech analysis of iOS 26. Its models are not on an older phone, so nothing is supported, no language is offered, and what is started
// all the same ends with an error that apps handle like a missing model. Module Speech (module-abi-name).
import AVFAudio
import CoreMedia
import Foundation
import Speech

private let unavailable = NSError(domain: "SFSpeechErrorDomain", code: 1, userInfo: [NSLocalizedDescriptionKey: "Speech analysis needs iOS 26."])

public protocol SpeechModuleResult {
    var range: CMTimeRange { get }
    var resultsFinalizationTime: CMTime { get }
}
extension EncoreSpeech::SpeechModuleResult {
    public var isFinal: Bool { true }
}
public protocol SpeechModule: AnyObject, Sendable {
    associatedtype Results: Sendable, AsyncSequence where Results.Failure == any Error
    associatedtype Result: EncoreSpeech::SpeechModuleResult, Sendable where Result == Results.Element
    var results: Results { get }
    var availableCompatibleAudioFormats: [AVAudioFormat] { get async }
}
public protocol LocaleDependentSpeechModule: EncoreSpeech::SpeechModule {
    static var supportedLocales: [Locale] { get async }
    static func supportedLocale(equivalentTo locale: Locale) async -> Locale?
    var selectedLocales: [Locale] { get }
}

public final class SpeechTranscriber: EncoreSpeech::LocaleDependentSpeechModule {
    public struct Preset: Sendable, Hashable {
        public var transcriptionOptions: Set<EncoreSpeech::SpeechTranscriber.TranscriptionOption>
        public var reportingOptions: Set<EncoreSpeech::SpeechTranscriber.ReportingOption>
        public var attributeOptions: Set<EncoreSpeech::SpeechTranscriber.ResultAttributeOption>
        public init(transcriptionOptions: Set<EncoreSpeech::SpeechTranscriber.TranscriptionOption>, reportingOptions: Set<EncoreSpeech::SpeechTranscriber.ReportingOption>,
                    attributeOptions: Set<EncoreSpeech::SpeechTranscriber.ResultAttributeOption>) {
            self.transcriptionOptions = transcriptionOptions; self.reportingOptions = reportingOptions; self.attributeOptions = attributeOptions
        }
        public static let transcription = Self(transcriptionOptions: [], reportingOptions: [], attributeOptions: [])
        public static let transcriptionWithAlternatives = Self(transcriptionOptions: [], reportingOptions: [.alternativeTranscriptions], attributeOptions: [])
        public static let timeIndexedTranscriptionWithAlternatives = Self(transcriptionOptions: [], reportingOptions: [.alternativeTranscriptions], attributeOptions: [.audioTimeRange])
        public static let progressiveTranscription = Self(transcriptionOptions: [], reportingOptions: [.volatileResults], attributeOptions: [])
        public static let timeIndexedProgressiveTranscription = Self(transcriptionOptions: [], reportingOptions: [.volatileResults], attributeOptions: [.audioTimeRange])
    }
    public enum TranscriptionOption: CaseIterable, Sendable, Hashable {
        case etiquetteReplacements
        public static let allCases: [EncoreSpeech::SpeechTranscriber.TranscriptionOption] = [.etiquetteReplacements]
    }
    public enum ReportingOption: CaseIterable, Sendable, Hashable { case volatileResults, alternativeTranscriptions, fastResults }
    public enum ResultAttributeOption: CaseIterable, Sendable, Hashable { case audioTimeRange, transcriptionConfidence }
    public struct Result: EncoreSpeech::SpeechModuleResult, Sendable, CustomStringConvertible, Hashable {
        public let range: CMTimeRange
        public let resultsFinalizationTime: CMTime
        public var text: AttributedString { alternatives.first ?? AttributedString() }
        public let alternatives: [AttributedString]
        public var description: String { String(text.characters) }
        public static func == (a: Self, b: Self) -> Bool { a.alternatives == b.alternatives }
        public func hash(into hasher: inout Hasher) { hasher.combine(alternatives) }
    }

    let locale: Locale
    public convenience init(locale: Locale, preset: EncoreSpeech::SpeechTranscriber.Preset) { self.init(locale) }
    public convenience init(locale: Locale, transcriptionOptions: Set<EncoreSpeech::SpeechTranscriber.TranscriptionOption>,
                            reportingOptions: Set<EncoreSpeech::SpeechTranscriber.ReportingOption>, attributeOptions: Set<EncoreSpeech::SpeechTranscriber.ResultAttributeOption>) { self.init(locale) }
    init(_ locale: Locale) { self.locale = locale }

    public static var isAvailable: Bool { false }
    public static var supportedLocales: [Locale] { get async { [] } }
    public static func supportedLocale(equivalentTo locale: Locale) async -> Locale? { nil }
    public static var installedLocales: [Locale] { get async { [] } }
    public var selectedLocales: [Locale] { [locale] }
    public var availableCompatibleAudioFormats: [AVAudioFormat] { get async { [] } }
    public var results: some Sendable & AsyncSequence<EncoreSpeech::SpeechTranscriber.Result, any Error> {
        AsyncThrowingStream<EncoreSpeech::SpeechTranscriber.Result, any Error> { $0.finish(throwing: unavailable) }
    }
}

public struct AnalyzerInput: @unchecked Sendable {
    public var buffer: AVAudioPCMBuffer { held }
    let held: AVAudioPCMBuffer
    public let bufferStartTime: CMTime?
    public init(buffer: AVAudioPCMBuffer) { self.init(buffer: buffer, bufferStartTime: nil) }
    public init(buffer: AVAudioPCMBuffer, bufferStartTime: CMTime?) { held = buffer; self.bufferStartTime = bufferStartTime }
}

public final class AssetInstallationRequest: NSObject, ProgressReporting, @unchecked Sendable {
    public let progress = Progress(totalUnitCount: 1)
    public func downloadAndInstall() async throws { throw unavailable }
}
public final class AssetInventory {
    public enum Status: Comparable { case unsupported, downloading, supported, installed }
    public static var maximumReservedLocales: Int { 0 }
    public static var reservedLocales: [Locale] { get async { [] } }
    @discardableResult public static func reserve(locale: Locale) async throws -> Bool { false }
    @discardableResult public static func release(reservedLocale: Locale) async -> Bool { false }
    public static func status(forModules modules: [any EncoreSpeech::SpeechModule]) async -> EncoreSpeech::AssetInventory.Status { .unsupported }
    public static func assetInstallationRequest(supporting modules: [any EncoreSpeech::SpeechModule]) async throws -> EncoreSpeech::AssetInstallationRequest? { throw unavailable }
}

public final actor SpeechAnalyzer {
    public struct Options: Sendable, Equatable {
        public enum ModelRetention: CaseIterable, Sendable, Hashable { case whileInUse, lingering, processLifetime }
        public let priority: TaskPriority
        public let modelRetention: EncoreSpeech::SpeechAnalyzer.Options.ModelRetention
        public init(priority: TaskPriority, modelRetention: EncoreSpeech::SpeechAnalyzer.Options.ModelRetention) { self.priority = priority; self.modelRetention = modelRetention }
    }
    public private(set) var modules: [any EncoreSpeech::SpeechModule]
    public init(modules: [any EncoreSpeech::SpeechModule], options: EncoreSpeech::SpeechAnalyzer.Options? = nil) { self.modules = modules }
    public func setModules(_ newModules: [any EncoreSpeech::SpeechModule]) async throws { modules = newModules }
    public func prepareToAnalyze(in audioFormat: AVAudioFormat?) async throws { throw unavailable }
    public func start<Input: Sendable & AsyncSequence>(inputSequence: Input) async throws where Input.Element == EncoreSpeech::AnalyzerInput { throw unavailable }
    public func analyzeSequence<Input: Sendable & AsyncSequence>(_ inputSequence: Input) async throws -> CMTime? where Input.Element == EncoreSpeech::AnalyzerInput { throw unavailable }
    public func finalize(through: CMTime?) async throws {}
    public func finalizeAndFinishThroughEndOfInput() async throws {}
    public func finalizeAndFinish(through: CMTime) async throws {}
    public func finish(after: CMTime) async throws {}
    public func cancelAnalysis(before: CMTime) {}
    public func cancelAndFinishNow() async {}
    public static func bestAvailableAudioFormat(compatibleWith modules: [any EncoreSpeech::SpeechModule]) async -> AVAudioFormat? { nil }
    public static func bestAvailableAudioFormat(compatibleWith modules: [any EncoreSpeech::SpeechModule], considering naturalFormat: AVAudioFormat?) async -> AVAudioFormat? { nil }
}
