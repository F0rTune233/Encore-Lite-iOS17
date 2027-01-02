// iOS 17 can transcribe PCM audio supplied by the caller using its own
// on-device recognizer. Never request permission, open an audio session,
// start a microphone, download assets or fall back to server recognition.
import AVFAudio
import CoreMedia
import Foundation
import Speech

private let unavailable = NSError(domain: "SFSpeechErrorDomain", code: 1,
    userInfo: [NSLocalizedDescriptionKey: "Local speech recognition is not available for this configuration."])

private enum LocalSpeech17 {
    static var authorized: Bool {
        guard let reason = Bundle.main.object(forInfoDictionaryKey: "NSSpeechRecognitionUsageDescription") as? String,
              !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        return SFSpeechRecognizer.authorizationStatus() == .authorized
    }

    static func key(_ locale: Locale) -> String {
        locale.identifier.split(separator: "@").first.map(String.init)?.replacingOccurrences(of: "_", with: "-").lowercased() ?? ""
    }
    static func equivalent(_ candidate: Locale, _ requested: Locale) -> Bool {
        if key(candidate) == key(requested) { return true }
        let language = requested.language
        return language.languageCode != nil && candidate.language.languageCode == language.languageCode &&
            (language.script == nil || candidate.language.script == language.script) &&
            (requested.region == nil || candidate.region == requested.region)
    }
    static func available(_ locale: Locale) -> SFSpeechRecognizer? {
        guard authorized, let recognizer = SFSpeechRecognizer(locale: locale),
              equivalent(recognizer.locale, locale), recognizer.supportsOnDeviceRecognition,
              recognizer.isAvailable else { return nil }
        return recognizer
    }
    static func supported(_ format: AVAudioFormat) -> Bool {
        format.sampleRate.isFinite && format.sampleRate > 0 && format.channelCount > 0 && format.commonFormat != .otherFormat
    }
    static func modules(_ values: [any EncoreSpeech::SpeechModule]) throws -> [EncoreSpeech::SpeechTranscriber] {
        guard !values.isEmpty else { throw unavailable }
        var seen = Set<ObjectIdentifier>()
        return try values.map {
            guard let t = $0 as? EncoreSpeech::SpeechTranscriber, seen.insert(ObjectIdentifier(t)).inserted,
                  t.preset.transcriptionOptions.isEmpty, available(t.locale) != nil else { throw unavailable }
            return t
        }
    }
}

public protocol SpeechModuleResult {
    var range: CMTimeRange { get }
    var resultsFinalizationTime: CMTime { get }
}
extension EncoreSpeech::SpeechModuleResult {
    public var isFinal: Bool { CMTimeCompare(resultsFinalizationTime, CMTimeRangeGetEnd(range)) >= 0 }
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
        public static func == (a: Self, b: Self) -> Bool {
            a.alternatives == b.alternatives && CMTimeCompare(a.range.start, b.range.start) == 0
                && CMTimeCompare(a.range.duration, b.range.duration) == 0
                && CMTimeCompare(a.resultsFinalizationTime, b.resultsFinalizationTime) == 0
        }
        public func hash(into hasher: inout Hasher) { hasher.combine(alternatives) }
    }

    fileprivate let locale: Locale
    fileprivate let preset: EncoreSpeech::SpeechTranscriber.Preset
    fileprivate typealias Output = AsyncThrowingStream<EncoreSpeech::SpeechTranscriber.Result, any Error>
    private let stream: Output
    fileprivate let output: Output.Continuation
    public init(locale: Locale, preset: EncoreSpeech::SpeechTranscriber.Preset) {
        self.locale = locale
        self.preset = preset
        let pair = Output.makeStream()
        stream = pair.stream
        output = pair.continuation
    }
    public convenience init(locale: Locale, transcriptionOptions: Set<EncoreSpeech::SpeechTranscriber.TranscriptionOption>,
                            reportingOptions: Set<EncoreSpeech::SpeechTranscriber.ReportingOption>, attributeOptions: Set<EncoreSpeech::SpeechTranscriber.ResultAttributeOption>) {
        self.init(locale: locale, preset: .init(transcriptionOptions: transcriptionOptions, reportingOptions: reportingOptions, attributeOptions: attributeOptions))
    }
    deinit { output.finish() }

    public static var isAvailable: Bool {
        LocalSpeech17.authorized && SFSpeechRecognizer.supportedLocales().contains { LocalSpeech17.available($0) != nil }
    }
    public static var supportedLocales: [Locale] {
        get async {
            guard LocalSpeech17.authorized else { return [] }
            return SFSpeechRecognizer.supportedLocales().filter { LocalSpeech17.available($0) != nil }
                .sorted { $0.identifier < $1.identifier }
        }
    }
    public static func supportedLocale(equivalentTo locale: Locale) async -> Locale? {
        if let match = LocalSpeech17.available(locale) { return match.locale }
        let candidates = await supportedLocales
        return candidates.first { LocalSpeech17.equivalent($0, locale) }
    }
    // Legacy Speech has no public model inventory. Local capability does not
    // prove the existence of an installed SpeechTranscriber model.
    public static var installedLocales: [Locale] { get async { [] } }
    public var selectedLocales: [Locale] { [locale] }
    public var availableCompatibleAudioFormats: [AVAudioFormat] {
        get async {
            guard LocalSpeech17.available(locale) != nil else { return [] }
            let format = SFSpeechAudioBufferRecognitionRequest().nativeAudioFormat
            return LocalSpeech17.supported(format) ? [format] : []
        }
    }
    public var results: some Sendable & AsyncSequence<EncoreSpeech::SpeechTranscriber.Result, any Error> { stream }
}

// Speech on 17.0 already owns the resilient input layout and its two-argument
// initializer. Do not pass a locally allocated substitute across that boundary.
extension AnalyzerInput {
    public init(buffer: AVAudioPCMBuffer) { self.init(buffer: buffer, bufferStartTime: nil) }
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
    public static func status(forModules modules: [any EncoreSpeech::SpeechModule]) async -> EncoreSpeech::AssetInventory.Status {
        (try? LocalSpeech17.modules(modules)) != nil ? .supported : .unsupported
    }
    public static func assetInstallationRequest(supporting modules: [any EncoreSpeech::SpeechModule]) async throws -> EncoreSpeech::AssetInstallationRequest? {
        // A nil request would tell the caller its model was installed.
        // Legacy Speech cannot verify or reserve a SpeechAnalyzer asset.
        throw unavailable
    }
}

// One legacy recognition request per continuous audio interval. Results are
// cumulative inside that interval. Preserve their ordering and never promote
// a partial hypothesis on cancellation or after an error.
private final class Recognition17: @unchecked Sendable {
    let request = SFSpeechAudioBufferRecognitionRequest()
    let recognizer: SFSpeechRecognizer
    let transcriber: EncoreSpeech::SpeechTranscriber
    let origin: CMTime
    private var task: SFSpeechRecognitionTask?
    private let lock = NSLock()
    private var completion: Swift.Result<Void, Error>?
    private var waiters = [CheckedContinuation<Void, Error>]()
    private var deadline: CMTime
    private let failed: @Sendable (Error) -> Void

    init(_ transcriber: EncoreSpeech::SpeechTranscriber, origin: CMTime, hints: [String], failed: @escaping @Sendable (Error) -> Void) throws {
        guard let recognizer = LocalSpeech17.available(transcriber.locale) else { throw unavailable }
        self.recognizer = recognizer
        self.origin = origin
        self.deadline = origin
        self.transcriber = transcriber
        self.failed = failed
        request.contextualStrings = hints
        request.shouldReportPartialResults = transcriber.preset.reportingOptions.contains(.volatileResults)
        request.requiresOnDeviceRecognition = true
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        recognizer.queue = queue
        guard request.requiresOnDeviceRecognition, recognizer.supportsOnDeviceRecognition else { throw unavailable }
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }
            if let result, result.isFinal || self.request.shouldReportPartialResults {
                self.publish(result)
                if result.isFinal { self.resolve(.success(())); return }
            }
            if let error, self.resolve(.failure(error)) { self.failed(error) }
        }
    }

    deinit { if !finished { task?.cancel() } }
    var finished: Bool {
        lock.lock()
        defer { lock.unlock() }
        return completion != nil
    }
    func append(_ buffer: AVAudioPCMBuffer, end: CMTime) throws {
        guard LocalSpeech17.authorized, recognizer.supportsOnDeviceRecognition, recognizer.isAvailable,
              request.requiresOnDeviceRecognition else { throw unavailable }
        lock.lock()
        let done = completion
        deadline = end
        lock.unlock()
        if let done { try done.get(); throw unavailable }
        request.append(buffer)
    }
    private func publish(_ result: SFSpeechRecognitionResult) {
        lock.lock()
        defer { lock.unlock() }
        guard completion == nil else { return }
        let best = result.bestTranscription
        var alternatives = [AttributedString(best.formattedString)]
        if transcriber.preset.reportingOptions.contains(.alternativeTranscriptions) {
            for transcription in result.transcriptions {
                let text = AttributedString(transcription.formattedString)
                if !alternatives.contains(text) { alternatives.append(text) }
            }
        }
        // Use recognizer timings where available, constrained to the audio
        // actually provided. Never infer a fake word timestamp or confidence.
        let first = best.segments.first?.timestamp ?? 0
        let last = best.segments.last.map { $0.timestamp + $0.duration }
        let duration = CMTimeGetSeconds(CMTimeSubtract(deadline, origin))
        guard duration.isFinite, duration > 0 else { return }
        let lo = first.isFinite && first >= 0 && first < duration ? first : 0
        let hi = last.flatMap { $0.isFinite && $0 > lo ? min(duration, $0) : nil } ?? duration
        let start = CMTimeAdd(origin, CMTime(seconds: lo, preferredTimescale: 1_000_000))
        let range = CMTimeRange(start: start, duration: CMTime(seconds: hi - lo, preferredTimescale: 1_000_000))
        let item = EncoreSpeech::SpeechTranscriber.Result(range: range,
            resultsFinalizationTime: result.isFinal ? CMTimeRangeGetEnd(range) : origin, alternatives: alternatives)
        transcriber.output.yield(item)
    }

    @discardableResult private func resolve(_ value: Swift.Result<Void, Error>) -> Bool {
        lock.lock()
        guard completion == nil else { lock.unlock(); return false }
        completion = value
        let pending = waiters
        waiters.removeAll()
        lock.unlock()
        for waiter in pending { waiter.resume(with: value) }
        return true
    }
    func cancel() {
        if resolve(.failure(CancellationError())) { task?.cancel() }
    }
    func drain() async throws {
        if !finished { request.endAudio() }
        try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { (waiter: CheckedContinuation<Void, Error>) in
                lock.lock()
                if let result = completion {
                    lock.unlock()
                    waiter.resume(with: result)
                } else {
                    waiters.append(waiter)
                    lock.unlock()
                }
            }
        }, onCancel: { self.cancel() })
    }
}

public final actor SpeechAnalyzer {
    public struct Options: Sendable, Equatable {
        public enum ModelRetention: CaseIterable, Sendable, Hashable { case whileInUse, lingering, processLifetime }
        public let priority: TaskPriority
        public let modelRetention: EncoreSpeech::SpeechAnalyzer.Options.ModelRetention
        public init(priority: TaskPriority, modelRetention: EncoreSpeech::SpeechAnalyzer.Options.ModelRetention) { self.priority = priority; self.modelRetention = modelRetention }
    }
    public private(set) var modules: [any EncoreSpeech::SpeechModule]
    private let priority: TaskPriority?
    private var reader: Task<Void, Error>?
    private var generation: UInt = 0
    private var sessions = [Recognition17]()
    private var interval: UInt = 0
    private var format: AVAudioFormat?
    private var analysisContext = AnalysisContext()
    private var volatileStart: CMTime?
    private var volatileHandler: ((CMTimeRange, Bool, Bool) -> Void)?
    public var volatileRange: CMTimeRange? {
        guard let start = volatileStart, let end = consumed, CMTimeCompare(end, start) > 0 else { return nil }
        return CMTimeRange(start: start, duration: CMTimeSubtract(end, start))
    }
    public func setVolatileRangeChangedHandler(_ handler: sending ((CMTimeRange, Bool, Bool) -> Void)?) {
        volatileHandler = handler
    }
    public var context: AnalysisContext { get async { analysisContext } }
    public func setContext(_ newContext: AnalysisContext) async throws {
        try check()
        if !sessions.isEmpty { try await flush() }
        try check()
        analysisContext = newContext
    }
    private var consumed: CMTime?
    private var finalized: CMTime?
    private var earliest: CMTime?
    private var closing: Task<Void, Error>?
    private var done = false
    private var failure: Error?
    private var waiting = [UUID: (CMTime, CheckedContinuation<Void, Error>)]()

    public init(modules: [any EncoreSpeech::SpeechModule], options: EncoreSpeech::SpeechAnalyzer.Options? = nil) {
        self.modules = modules
        priority = options?.priority
    }
    deinit {
        reader?.cancel()
        closing?.cancel()
        for active in sessions { active.cancel() }
        for module in modules { (module as? EncoreSpeech::SpeechTranscriber)?.output.finish() }
        for (_, waiter) in waiting.values { waiter.resume(throwing: CancellationError()) }
    }

    private func check() throws {
        if let failure { throw failure }
        if done { throw CancellationError() }
    }
    public func setModules(_ newModules: [any EncoreSpeech::SpeechModule]) async throws {
        try check()
        guard reader == nil else { throw unavailable }
        if !newModules.isEmpty { _ = try LocalSpeech17.modules(newModules) }
        try await flush()
        try check()
        guard reader == nil else { throw unavailable }
        for old in modules where !newModules.contains(where: { $0 === old }) {
            (old as? EncoreSpeech::SpeechTranscriber)?.output.finish()
        }
        modules = newModules
    }
    public func prepareToAnalyze(in audioFormat: AVAudioFormat?) async throws {
        try check()
        _ = try LocalSpeech17.modules(modules)
        if let audioFormat, !LocalSpeech17.supported(audioFormat) { throw unavailable }
    }

    public func prepareToAnalyze(in audioFormat: AVAudioFormat?, withProgressReadyHandler handler: sending ((Progress) -> Void)?) async throws {
        let progress = Progress(totalUnitCount: 1)
        handler?(progress)
        guard !progress.isCancelled else { throw CancellationError() }
        try await prepareToAnalyze(in: audioFormat)
        progress.completedUnitCount = 1
    }

    private func submit(_ input: AnalyzerInput, owner: UInt) async throws {
        if closing != nil { try await flush() }
        try check()
        guard owner == generation, !Task.isCancelled else { throw CancellationError() }
        let buffer = input.buffer
        guard buffer.frameLength > 0 else { return }
        guard LocalSpeech17.supported(buffer.format) else { throw unavailable }
        let start = input.bufferStartTime ?? consumed ?? .zero
        let duration = CMTime(seconds: Double(buffer.frameLength) / buffer.format.sampleRate, preferredTimescale: 1_000_000_000)
        let end = CMTimeAdd(start, duration)
        guard CMTimeGetSeconds(start).isFinite, CMTimeGetSeconds(end).isFinite, CMTimeCompare(end, start) > 0 else { throw unavailable }
        if let earliest, CMTimeCompare(end, earliest) <= 0 {
            consumed = end
            notify()
            return
        }
        // Explicit sample timestamps may use a different timescale. Avoid
        // splitting continuous input for sub-sample rounding differences.
        let gap = consumed.map { abs(CMTimeGetSeconds(CMTimeSubtract($0, start))) } ?? 0
        if let format, !format.isEqual(buffer.format) || sessions.contains(where: { $0.finished }) ||
            gap > 0.5 / buffer.format.sampleRate {
            try await flush()
            try check()
            guard owner == generation, !Task.isCancelled else { throw CancellationError() }
        }
        if sessions.isEmpty {
            interval &+= 1
            let current = interval
            let active = try LocalSpeech17.modules(modules)
            let hints = analysisContext.contextualStrings.values.flatMap { $0 }
            for module in active {
                let session = try Recognition17(module, origin: start, hints: hints) { [weak self] error in
                    Task { await self?.failed(error, interval: current) }
                }
                sessions.append(session)
            }
            format = buffer.format
        }
        for session in sessions { try session.append(buffer, end: end) }
        let first = volatileStart == nil
        if first { volatileStart = start }
        consumed = end
        if let range = volatileRange { volatileHandler?(range, first, true) }
        notify()
    }

    private func failed(_ error: Error, interval: UInt) {
        if interval == self.interval { stop(error) }
    }
    private func ended(_ owner: UInt, error: Error?) {
        guard owner == generation else { return }
        reader = nil
        if let error { stop(error) }
        else { notify() }
    }
    private func launch<Input: Sendable & AsyncSequence>(_ input: Input) throws -> Task<Void, Error>
        where Input.Element == AnalyzerInput {
        try check()
        do { _ = try LocalSpeech17.modules(modules) }
        catch { stop(error); throw error }
        generation &+= 1
        reader?.cancel()
        let owner = generation
        let task = Task<Void, Error>(priority: priority) { [weak self] in
            do {
                // Explicit next() uses the native 17.0 witness. The newer
                // isolation-aware typed throws entry point is absent there.
                var iterator = input.makeAsyncIterator()
                while let item = try await iterator.next() {
                    guard !Task.isCancelled, let analyzer = self else { break }
                    try await analyzer.submit(item, owner: owner)
                }
                await self?.ended(owner, error: nil)
            } catch {
                if Task.isCancelled {
                    await self?.ended(owner, error: nil)
                    return
                }
                await self?.ended(owner, error: error)
                throw error
            }
        }
        reader = task
        return task
    }
    public func start<Input: Sendable & AsyncSequence>(inputSequence: Input) async throws where Input.Element == AnalyzerInput {
        _ = try launch(inputSequence)
    }
    public func analyzeSequence<Input: Sendable & AsyncSequence>(_ inputSequence: Input) async throws -> CMTime? where Input.Element == AnalyzerInput {
        let task = try launch(inputSequence)
        try await withTaskCancellationHandler(operation: { try await task.value }, onCancel: { task.cancel() })
        if let failure { throw failure }
        return consumed
    }

    // Wait for a specific input boundary, not for an infinite live stream to
    // close. A legacy request may only finalize at a whole-buffer boundary.
    private func notify() {
        for (key, item) in waiting {
            if let consumed, CMTimeCompare(consumed, item.0) >= 0 {
                waiting.removeValue(forKey: key)
                item.1.resume()
            } else if done || reader == nil {
                waiting.removeValue(forKey: key)
                item.1.resume(throwing: failure ?? CancellationError())
            }
        }
    }
    private func cancelWait(_ key: UUID) {
        waiting.removeValue(forKey: key)?.1.resume(throwing: CancellationError())
    }
    private func wait(until target: CMTime) async throws {
        try check()
        guard CMTimeGetSeconds(target).isFinite else { throw unavailable }
        if let consumed, CMTimeCompare(consumed, target) >= 0 { return }
        let key = UUID()
        try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { (waiter: CheckedContinuation<Void, Error>) in
                waiting[key] = (target, waiter)
                notify()
            }
        }, onCancel: { Task { await self.cancelWait(key) } })
    }
    private func flush() async throws {
        guard !sessions.isEmpty else { return }
        let group = sessions
        let token = interval
        let task = closing ?? Task<Void, Error> {
            for request in group { try await request.drain() }
        }
        closing = task
        do {
            try await withTaskCancellationHandler(operation: { try await task.value }, onCancel: { task.cancel() })
            // Concurrent finalization and a new buffer can both be waiting.
            // Only the first waiter may retire this particular interval.
            guard token == interval else { return }
            finalized = consumed
            interval &+= 1
            volatileStart = nil
            sessions.removeAll()
            format = nil
            closing = nil
        } catch {
            stop(error)
            throw error
        }
    }
    public func finalize(through: CMTime?) async throws {
        try check()
        if let through {
            if let finalized, CMTimeCompare(finalized, through) >= 0 { return }
            try await wait(until: through)
        }
        try await flush()
    }
    public func finalizeAndFinishThroughEndOfInput() async throws {
        try check()
        if let reader {
            try await withTaskCancellationHandler(operation: { try await reader.value }, onCancel: { reader.cancel() })
        }
        try check()
        try await flush()
        stop(nil)
    }
    public func finalizeAndFinish(through: CMTime) async throws {
        try await wait(until: through)
        reader?.cancel()
        try await flush()
        stop(nil)
    }
    public func finish(after: CMTime) async throws {
        try await wait(until: after)
        stop(nil)
    }
    public func cancelAnalysis(before: CMTime) {
        guard !done, CMTimeGetSeconds(before).isFinite else { return }
        if let earliest, CMTimeCompare(before, earliest) < 0 { return }
        earliest = before
        guard closing == nil, let consumed, CMTimeCompare(consumed, before) <= 0 else { return }
        interval &+= 1
        for session in sessions { session.cancel() }
        volatileStart = nil
        sessions.removeAll()
        format = nil
    }
    private func stop(_ error: Error?) {
        guard !done else { return }
        done = true
        volatileStart = nil
        volatileHandler = nil
        failure = error
        generation &+= 1
        interval &+= 1
        reader?.cancel()
        reader = nil
        closing?.cancel()
        closing = nil
        for session in sessions { session.cancel() }
        sessions.removeAll()
        for module in modules { (module as? EncoreSpeech::SpeechTranscriber)?.output.finish(throwing: error) }
        notify()
    }
    public func cancelAndFinishNow() async { stop(nil) }
    public static func bestAvailableAudioFormat(compatibleWith modules: [any EncoreSpeech::SpeechModule]) async -> AVAudioFormat? {
        await bestAvailableAudioFormat(compatibleWith: modules, considering: nil)
    }
    public static func bestAvailableAudioFormat(compatibleWith modules: [any EncoreSpeech::SpeechModule], considering naturalFormat: AVAudioFormat?) async -> AVAudioFormat? {
        guard (try? LocalSpeech17.modules(modules)) != nil else { return nil }
        if let naturalFormat, LocalSpeech17.supported(naturalFormat) { return naturalFormat }
        let format = SFSpeechAudioBufferRecognitionRequest().nativeAudioFormat
        return LocalSpeech17.supported(format) ? format : nil
    }
}
