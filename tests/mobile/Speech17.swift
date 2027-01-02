// Deterministic test doubles only. Run with CheckSpeech17.py. No real
// recognizer, audio interface, network, microphone or permissions involved.
import Foundation

public final class AnalysisContext: @unchecked Sendable {
    var contextualStrings = [String: [String]]()
}
public struct AnalyzerInput: @unchecked Sendable {
    public let buffer: AVAudioPCMBuffer
    public let bufferStartTime: CMTime?
}

public struct CMTime: Sendable {
    let seconds: Double
    init(seconds: Double, preferredTimescale: Int32 = 1000) { self.seconds = seconds }
    static let zero = CMTime(seconds: 0)
}
public struct CMTimeRange: Sendable { let start, duration: CMTime }
func CMTimeGetSeconds(_ t: CMTime) -> Double { t.seconds }
func CMTimeCompare(_ a: CMTime, _ b: CMTime) -> Int { a.seconds == b.seconds ? 0 : a.seconds < b.seconds ? -1 : 1 }
func CMTimeAdd(_ a: CMTime, _ b: CMTime) -> CMTime { CMTime(seconds: a.seconds + b.seconds) }
func CMTimeSubtract(_ a: CMTime, _ b: CMTime) -> CMTime { CMTime(seconds: a.seconds - b.seconds) }
func CMTimeRangeGetEnd(_ range: CMTimeRange) -> CMTime { CMTimeAdd(range.start, range.duration) }

public final class AVAudioFormat: NSObject {
    var sampleRate = 16000.0
    var channelCount = 1
    enum Format { case pcm, otherFormat }
    var commonFormat = Format.pcm
}
public final class AVAudioPCMBuffer {
    let format = AVAudioFormat()
    var frameLength = 8000
}
enum FakeBundle {
    static var main = FakeInfo()
    struct FakeInfo {
        var hasUsageDescription = true
        func object(forInfoDictionaryKey key: String) -> Any? {
            key == "NSSpeechRecognitionUsageDescription" && hasUsageDescription ? "Test" : nil
        }
    }
}
struct FakeTranscription {
    var formattedString: String
    var segments: [(timestamp: Double, duration: Double)] = [(0.1, 0.25)]
}
struct SFSpeechRecognitionResult {
    let isFinal: Bool
    var bestTranscription: FakeTranscription { .init(formattedString: isFinal ? "complete" : "partial") }
    var transcriptions: [FakeTranscription] { [bestTranscription, .init(formattedString: "other")] }
}
final class SFSpeechRecognitionTask {
    func cancel() { SFSpeechRecognizer.cancelled += 1 }
}
final class SFSpeechAudioBufferRecognitionRequest {
    var nativeAudioFormat = AVAudioFormat()
    var shouldReportPartialResults = false
    var contextualStrings = [String]()
    var requiresOnDeviceRecognition = false
    var deliver: ((SFSpeechRecognitionResult?, Error?) -> Void)?
    func append(_ buffer: AVAudioPCMBuffer) {
        precondition(requiresOnDeviceRecognition && SFSpeechRecognizer.local)
        SFSpeechRecognizer.buffers += 1
        if SFSpeechRecognizer.fail { deliver?(nil, NSError(domain: "Fake", code: 7)) }
        else if shouldReportPartialResults { deliver?(.init(isFinal: false), nil) }
    }
    func endAudio() {
        if !SFSpeechRecognizer.hold { deliver?(.init(isFinal: true), nil) }
    }
}
final class SFSpeechRecognizer {
    enum Permission { case denied, authorized }
    static var permission = Permission.denied
    static var local = false, fail = false, hold = false
    static var buffers = 0, tasks = 0, cancelled = 0
    let locale: Locale
    var queue = OperationQueue()
    init?(locale: Locale) { self.locale = locale }
    var supportsOnDeviceRecognition: Bool { Self.local }
    var isAvailable: Bool { true }
    static func authorizationStatus() -> Permission { permission }
    static func supportedLocales() -> Set<Locale> { [Locale(identifier: "en_US")] }
    func recognitionTask(with request: SFSpeechAudioBufferRecognitionRequest,
                         resultHandler: @escaping (SFSpeechRecognitionResult?, Error?) -> Void) -> SFSpeechRecognitionTask {
        precondition(Self.local && Self.permission == .authorized && request.requiresOnDeviceRecognition)
        Self.tasks += 1
        request.deliver = resultHandler
        return SFSpeechRecognitionTask()
    }
}

@main enum Speech17Tests {
    static func input(_ audio: AVAudioPCMBuffer = AVAudioPCMBuffer()) -> AsyncStream<AnalyzerInput> {
        AsyncStream { continuation in
            continuation.yield(AnalyzerInput(buffer: audio, bufferStartTime: CMTime(seconds: 3)))
            continuation.finish()
        }
    }
    static func denied() async {
        let module = SpeechTranscriber(locale: Locale(identifier: "en_US"), preset: .transcription)
        let analyzer = SpeechAnalyzer(modules: [module])
        precondition(!SpeechTranscriber.isAvailable)
        do { try await analyzer.start(inputSequence: input()); fatalError() } catch {}
        do { for try await _ in module.results { fatalError() }; fatalError() } catch {}
        precondition(SFSpeechRecognizer.tasks == 0)
    }
    static func main() async throws {
        await denied()
        SFSpeechRecognizer.permission = .authorized
        await denied()
        SFSpeechRecognizer.local = true
        FakeBundle.main.hasUsageDescription = false
        await denied()
        FakeBundle.main.hasUsageDescription = true
        let locale = Locale(identifier: "en_US")
        precondition(SpeechTranscriber.isAvailable)
        let module = SpeechTranscriber(locale: locale, transcriptionOptions: [],
            reportingOptions: [.volatileResults, .alternativeTranscriptions], attributeOptions: [])
        let analyzer = SpeechAnalyzer(modules: [module])
        let status = await AssetInventory.status(forModules: [module])
        precondition(status == .supported)
        let installed = await SpeechTranscriber.installedLocales
        precondition(installed.isEmpty)
        do { _ = try await AssetInventory.assetInstallationRequest(supporting: [module]); fatalError() } catch {}
        let hints = AnalysisContext()
        hints.contextualStrings["topic"] = ["orchid"]
        try await analyzer.setContext(hints)
        let storedContext = await analyzer.context
        precondition(storedContext === hints)
        try await analyzer.prepareToAnalyze(in: nil, withProgressReadyHandler: { progress in
            precondition(progress.totalUnitCount == 1)
        })
        let end = try await analyzer.analyzeSequence(input())
        let liveRange = await analyzer.volatileRange
        precondition(liveRange?.start.seconds == 3 && liveRange?.duration.seconds == 0.5)
        precondition(end?.seconds == 3.5)
        try await analyzer.finalize(through: end)
        let flushedRange = await analyzer.volatileRange
        precondition(flushedRange == nil)
        try await analyzer.start(inputSequence: input())
        try await analyzer.finalizeAndFinishThroughEndOfInput()
        var results = [SpeechTranscriber.Result]()
        for try await item in module.results { results.append(item) }
        precondition(results.map { $0.isFinal } == [false, true, false, true])
        precondition(results[0].range.start.seconds == 3.1 && abs(results[0].range.duration.seconds - 0.25) < 0.000001)
        precondition(results[1].alternatives.count == 2 && results[1].description == "complete")
        precondition(SFSpeechRecognizer.buffers == 2)
        precondition(SFSpeechRecognizer.cancelled == 0)
        let cancelled = SpeechTranscriber(locale: locale, preset: .transcription)
        let other = SpeechAnalyzer(modules: [cancelled])
        _ = try await other.analyzeSequence(input())
        SFSpeechRecognizer.hold = true
        let pending = Task { try await other.finalize(through: nil) }
        await Task.yield()
        await other.cancelAndFinishNow()
        do { try await pending.value; fatalError() } catch {}
        for try await _ in cancelled.results { fatalError() }
        precondition(SFSpeechRecognizer.cancelled == 1)
        SFSpeechRecognizer.hold = false
        // An open stream must be able to finish at a requested audio
        // boundary without waiting for a second buffer or the stream end.
        let live = SpeechTranscriber(locale: locale, preset: .transcription)
        let liveAnalyzer = SpeechAnalyzer(modules: [live])
        let feed = AsyncStream<AnalyzerInput>.makeStream()
        try await liveAnalyzer.start(inputSequence: feed.stream)
        let finalizer = Task { try await liveAnalyzer.finalizeAndFinish(through: CMTime(seconds: 0.25)) }
        feed.continuation.yield(AnalyzerInput(buffer: AVAudioPCMBuffer()))
        try await finalizer.value
        feed.continuation.finish()
        var finalCount = 0
        for try await item in live.results {
            precondition(item.isFinal && item.alternatives.count == 1)
            finalCount += 1
        }
        precondition(finalCount == 1)

        let discarded = SpeechTranscriber(locale: locale, preset: .transcription)
        let drop = SpeechAnalyzer(modules: [discarded])
        let originalCount = SFSpeechRecognizer.buffers
        await drop.cancelAnalysis(before: CMTime(seconds: 4))
        _ = try await drop.analyzeSequence(input())
        try await drop.finalizeAndFinishThroughEndOfInput()
        for try await _ in discarded.results { fatalError() }
        precondition(SFSpeechRecognizer.buffers == originalCount)

        let invalid = SpeechTranscriber(locale: locale, preset: .transcription)
        let invalidAnalyzer = SpeechAnalyzer(modules: [invalid])
        let broken = AVAudioPCMBuffer()
        broken.format.sampleRate = .nan
        do { _ = try await invalidAnalyzer.analyzeSequence(input(broken)); fatalError() } catch {}
        do { for try await _ in invalid.results { fatalError() }; fatalError() } catch {}
        precondition(SFSpeechRecognizer.buffers == originalCount)

        let revoked = SpeechTranscriber(locale: locale, preset: .transcription)
        let revokeAnalyzer = SpeechAnalyzer(modules: [revoked])
        let stream = AsyncStream<AnalyzerInput>.makeStream()
        try await revokeAnalyzer.start(inputSequence: stream.stream)
        SFSpeechRecognizer.permission = .denied
        stream.continuation.yield(AnalyzerInput(buffer: AVAudioPCMBuffer()))
        stream.continuation.finish()
        do { try await revokeAnalyzer.finalizeAndFinishThroughEndOfInput(); fatalError() } catch {}
        do { for try await _ in revoked.results { fatalError() }; fatalError() } catch {}
        precondition(SFSpeechRecognizer.buffers == originalCount)
        SFSpeechRecognizer.permission = .authorized
        SFSpeechRecognizer.fail = true
        let failed = SpeechTranscriber(locale: locale, preset: .transcription)
        let third = SpeechAnalyzer(modules: [failed])
        do {
            _ = try await third.analyzeSequence(input())
            try await third.finalizeAndFinishThroughEndOfInput()
            fatalError()
        } catch { precondition((error as NSError).code == 7) }
        do { for try await _ in failed.results { fatalError() }; fatalError() } catch {}
        print("Speech 17: authorized on-device recognition, timing, streams, cancellation and failure OK")
    }
}
