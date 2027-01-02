// The iOS 18 Swift Vision API on top of native VN* requests.
// Built with -module-abi-name Vision; do not `import Vision` here.
import CoreGraphics
import CoreImage
import CoreMedia
import CoreVideo
import Foundation
import ImageIO

public enum VisionError: Error, Sendable {
    case internalError(String), ioError(String), operationFailed(String), outOfBoundsError(String)
    case outOfMemory(String), pixelBufferCreationFailed(CVReturn), requestCancelled(String)
    case timeStampNotFound(String), timeout(String), invalidArgument(String), invalidFormat(String)
    case invalidImage(String), invalidModel(String), invalidOperation(String), dataUnavailable(String)
    case unsupportedComputeDevice(String), unsupportedComputeStage(String)
    case unsupportedRequest(String), unsupportedRevision(String)
}

public struct NormalizedPoint: Equatable, Hashable, Codable, Sendable {
    public let x: CGFloat
    public let y: CGFloat
    public init(x: CGFloat, y: CGFloat) { self.x = x; self.y = y }
    public init(normalizedPoint: CGPoint) { self.init(x: normalizedPoint.x, y: normalizedPoint.y) }
    public static var zero: Self { Self(x: 0, y: 0) }
    public func verticallyFlipped() -> Self { Self(x: x, y: 1 - y) }
    public var cgPoint: CGPoint { CGPoint(x: x, y: y) }
}

public struct NormalizedRect: Equatable, Hashable, Codable, Sendable, CustomStringConvertible {
    public let cgRect: CGRect
    public init(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
        cgRect = CGRect(x: x, y: y, width: width, height: height)
    }
    public init(normalizedRect: CGRect) { cgRect = normalizedRect }
    public static var fullImage: NormalizedRect { NormalizedRect(x: 0, y: 0, width: 1, height: 1) }
    public func verticallyFlipped() -> Self {
        Self(x: cgRect.origin.x, y: 1 - cgRect.origin.y - cgRect.size.height,
             width: cgRect.size.width, height: cgRect.size.height)
    }
    public var origin: CGPoint { cgRect.origin }
    public var width: CGFloat { cgRect.width }
    public var height: CGFloat { cgRect.height }
    public var description: String { "\(cgRect)" }
    public static func == (a: NormalizedRect, b: NormalizedRect) -> Bool { a.cgRect == b.cgRect }
    public func hash(into hasher: inout Hasher) {
        for value in [cgRect.origin.x, cgRect.origin.y, cgRect.width, cgRect.height] { hasher.combine(value) }
    }
}

public protocol BoundingBoxProviding {
    var boundingBox: NormalizedRect { get }
}

public protocol QuadrilateralProviding: BoundingBoxProviding {
    var topLeft: NormalizedPoint { get }
    var topRight: NormalizedPoint { get }
    var bottomRight: NormalizedPoint { get }
    var bottomLeft: NormalizedPoint { get }
}

extension QuadrilateralProviding {
    public var boundingBox: NormalizedRect {
        let xs = [topLeft.x, topRight.x, bottomRight.x, bottomLeft.x]
        let ys = [topLeft.y, topRight.y, bottomRight.y, bottomLeft.y]
        let x = xs.min()!, y = ys.min()!
        return NormalizedRect(x: x, y: y, width: xs.max()! - x, height: ys.max()! - y)
    }
}

public protocol VisionObservation: CustomStringConvertible, Codable, Hashable, Sendable {
    var uuid: UUID { get }
    var confidence: Float { get }
    var timeRange: CMTimeRange? { get }
}

public struct RecognizedText: Equatable, Hashable, Codable, @unchecked Sendable, CustomStringConvertible {
    private let text: String
    private let score: Float
    fileprivate init(text: String, score: Float) { self.text = text; self.score = score }
    public var string: String { text }
    public var confidence: Float { score }
    public var description: String { text }
}

public struct RecognizedTextObservation: VisionObservation, QuadrilateralProviding {
    public let topLeft: NormalizedPoint
    public let topRight: NormalizedPoint
    public let bottomRight: NormalizedPoint
    public let bottomLeft: NormalizedPoint
    public let uuid: UUID
    public let confidence: Float
    private let candidates: [RecognizedText]
    public var timeRange: CMTimeRange? { nil }

    fileprivate init(_ line: EncoreTextLine) {
        func point(_ p: CGPoint) -> NormalizedPoint { NormalizedPoint(x: p.x, y: p.y) }
        topLeft = point(line.topLeft)
        topRight = point(line.topRight)
        bottomRight = point(line.bottomRight)
        bottomLeft = point(line.bottomLeft)
        uuid = line.uuid
        confidence = line.confidence
        candidates = line.candidates.map { RecognizedText(text: $0.string, score: $0.confidence) }
    }

    public func topCandidates(_ maxCandidateCount: Int) -> [RecognizedText] {
        Array(candidates.prefix(max(0, maxCandidateCount)))
    }
    public var description: String { "RecognizedTextObservation \(candidates.first?.string ?? "")" }
}

public struct EncoreImageSource: @unchecked Sendable {
    let image: CGImage?
    let pixelBuffer: CVPixelBuffer?
    let ciImage: CIImage?
    let data: Data?
    let url: URL?

    init(image: CGImage? = nil, pixelBuffer: CVPixelBuffer? = nil,
         ciImage: CIImage? = nil, data: Data? = nil, url: URL? = nil) {
        self.image = image
        self.pixelBuffer = pixelBuffer
        self.ciImage = ciImage
        self.data = data
        self.url = url
    }
}

public protocol VisionRequest: CustomStringConvertible, Hashable, Sendable {
    associatedtype Result
}

extension VisionRequest {
    public var description: String { String(describing: Self.self) }
}

public protocol ImageProcessingRequest: VisionRequest {
    var regionOfInterest: NormalizedRect { get set }
    func _encorePerform(on source: EncoreImageSource, orientation: CGImagePropertyOrientation?) async throws -> Result
}

extension ImageProcessingRequest {
    public func perform(on pixelBuffer: CVPixelBuffer,
                        orientation: CGImagePropertyOrientation? = nil) async throws -> Result {
        try await _encorePerform(on: EncoreImageSource(pixelBuffer: pixelBuffer), orientation: orientation)
    }
    public func perform(on image: CGImage,
                        orientation: CGImagePropertyOrientation? = nil) async throws -> Result {
        try await _encorePerform(on: EncoreImageSource(image: image), orientation: orientation)
    }
    public func perform(on image: CIImage,
                        orientation: CGImagePropertyOrientation? = nil) async throws -> Result {
        try await _encorePerform(on: EncoreImageSource(ciImage: image), orientation: orientation)
    }
    public func perform(on data: Data,
                        orientation: CGImagePropertyOrientation? = nil) async throws -> Result {
        try await _encorePerform(on: EncoreImageSource(data: data), orientation: orientation)
    }
    public func perform(on url: URL,
                        orientation: CGImagePropertyOrientation? = nil) async throws -> Result {
        try await _encorePerform(on: EncoreImageSource(url: url), orientation: orientation)
    }
}

// The Objective-C VN requests run synchronously. Keep their mutable
// settings on the worker and transfer only the Swift result across queues.
// A running native operation may finish after cancellation. In that case
// discard its result before returning to the caller.
func encoreVisionWorker17<Output: Sendable>(
    _ operation: @escaping @Sendable () throws -> Output
) async throws -> Output {
    if Task.isCancelled { throw VisionError.requestCancelled("Image request cancelled") }
    let outcome: Swift.Result<Output, Error> = await withCheckedContinuation { continuation in
        DispatchQueue.global(qos: .userInitiated).async {
            continuation.resume(returning: Swift.Result(catching: operation))
        }
    }
    if Task.isCancelled { throw VisionError.requestCancelled("Image request cancelled") }
    return try outcome.get()
}

// MARK: - Text Recognition

public struct RecognizeTextRequest: ImageProcessingRequest {
    public typealias Result = [RecognizedTextObservation]

    public enum Revision: Comparable, Sendable, Equatable, Codable, Hashable {
        case revision3
        public static func < (a: Revision, b: Revision) -> Bool { false }
        public static func == (a: Revision, b: Revision) -> Bool { true }
    }

    public enum RecognitionLevel: CaseIterable, Sendable, Equatable, Codable, Hashable {
        case accurate
        case fast
        public static func == (a: RecognitionLevel, b: RecognitionLevel) -> Bool {
            switch (a, b) {
            case (.accurate, .accurate), (.fast, .fast): return true
            default: return false
            }
        }
    }

    public let revision: Revision
    public static let supportedRevisions: [Revision] = [.revision3]
    public var minimumTextHeightFraction: Float = 0.03125
    public var recognitionLevel: RecognitionLevel = .accurate
    public var automaticallyDetectsLanguage = false
    public var recognitionLanguages: [Locale.Language] = [Locale.Language(identifier: "en-US")]
    public var usesLanguageCorrection = true
    public var customWords: [String] = []
    public var regionOfInterest: NormalizedRect = .fullImage

    public init(_ revision: Revision? = nil) { self.revision = revision ?? .revision3 }

    public var supportedRecognitionLanguages: [Locale.Language] {
        EncoreTextRecognizer.supportedLanguagesFast(recognitionLevel == .fast).map { Locale.Language(identifier: $0) }
    }

    // Pass only supported languages. A single unknown entry can fail recognition.
    private func visionLanguages() -> [String] {
        let supported = EncoreTextRecognizer.supportedLanguagesFast(recognitionLevel == .fast)
        var chosen: [String] = []
        for language in recognitionLanguages {
            let wanted = Locale.Language(identifier: language.maximalIdentifier)
            let sameLanguage = supported.filter {
                Locale.Language(identifier: $0).languageCode == wanted.languageCode
            }
            let sameScript = sameLanguage.filter {
                Locale.Language(identifier: Locale.Language(identifier: $0).maximalIdentifier).script == wanted.script
            }
            let exact = sameScript.first {
                Locale.Language(identifier: $0).maximalIdentifier == wanted.maximalIdentifier
            }
            if let match = exact ?? sameScript.first ?? sameLanguage.first, !chosen.contains(match) {
                chosen.append(match)
            }
        }
        return chosen
    }

    public func _encorePerform(on source: EncoreImageSource,
                               orientation: CGImagePropertyOrientation?) async throws -> Result {
        let raw = orientation?.rawValue ?? CGImagePropertyOrientation.up.rawValue
        return try await encoreVisionWorker17 { [self] in
            let settings = EncoreTextSettings()
            settings.fast = recognitionLevel == .fast
            settings.usesLanguageCorrection = usesLanguageCorrection
            settings.automaticallyDetectsLanguage = automaticallyDetectsLanguage
            settings.minimumTextHeight = minimumTextHeightFraction
            settings.languages = visionLanguages()
            settings.customWords = customWords
            settings.regionOfInterest = regionOfInterest.cgRect
            return try EncoreTextRecognizer.lines(
                in: source.image, pixelBuffer: source.pixelBuffer,
                ciImage: source.ciImage, data: source.data, url: source.url,
                orientation: raw, settings: settings
            ).map { RecognizedTextObservation($0) }
        }
    }

    public static func == (a: RecognizeTextRequest, b: RecognizeTextRequest) -> Bool {
        a.revision == b.revision && a.recognitionLevel == b.recognitionLevel
            && a.minimumTextHeightFraction == b.minimumTextHeightFraction
            && a.automaticallyDetectsLanguage == b.automaticallyDetectsLanguage
            && a.recognitionLanguages == b.recognitionLanguages
            && a.usesLanguageCorrection == b.usesLanguageCorrection
            && a.customWords == b.customWords && a.regionOfInterest == b.regionOfInterest
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(recognitionLevel)
        hasher.combine(minimumTextHeightFraction)
        hasher.combine(recognitionLanguages)
        hasher.combine(regionOfInterest)
    }
}

// MARK: - Barcode Detection

public enum BarcodeSymbology: Hashable, Equatable, Codable, Sendable, CaseIterable {
    case aztec
    case codabar
    case code39
    case code39Checksum
    case code39FullASCII
    case code39FullASCIIChecksum
    case code93
    case code93i
    case code128
    case dataMatrix
    case ean8
    case ean13
    case gs1DataBar
    case gs1DataBarExpanded
    case gs1DataBarLimited
    case i2of5
    case i2of5Checksum
    case itf14
    case microPDF417
    case microQR
    case msiPlessey
    case pdf417
    case qr
    case upce

    fileprivate var vnName: String {
        switch self {
        case .aztec: return "VNBarcodeSymbologyAztec"
        case .codabar: return "VNBarcodeSymbologyCodabar"
        case .code39: return "VNBarcodeSymbologyCode39"
        case .code39Checksum: return "VNBarcodeSymbologyCode39Checksum"
        case .code39FullASCII: return "VNBarcodeSymbologyCode39FullASCII"
        case .code39FullASCIIChecksum: return "VNBarcodeSymbologyCode39FullASCIIChecksum"
        case .code93: return "VNBarcodeSymbologyCode93"
        case .code93i: return "VNBarcodeSymbologyCode93i"
        case .code128: return "VNBarcodeSymbologyCode128"
        case .dataMatrix: return "VNBarcodeSymbologyDataMatrix"
        case .ean8: return "VNBarcodeSymbologyEAN8"
        case .ean13: return "VNBarcodeSymbologyEAN13"
        case .gs1DataBar: return "VNBarcodeSymbologyGS1DataBar"
        case .gs1DataBarExpanded: return "VNBarcodeSymbologyGS1DataBarExpanded"
        case .gs1DataBarLimited: return "VNBarcodeSymbologyGS1DataBarLimited"
        case .i2of5: return "VNBarcodeSymbologyI2of5"
        case .i2of5Checksum: return "VNBarcodeSymbologyI2of5Checksum"
        case .itf14: return "VNBarcodeSymbologyITF14"
        case .microPDF417: return "VNBarcodeSymbologyMicroPDF417"
        case .microQR: return "VNBarcodeSymbologyMicroQR"
        case .msiPlessey: return "VNBarcodeSymbologyMSIPlessey"
        case .pdf417: return "VNBarcodeSymbologyPDF417"
        case .qr: return "VNBarcodeSymbologyQR"
        case .upce: return "VNBarcodeSymbologyUPCE"
        }
    }

    fileprivate init?(vnName: String) {
        for sym in Self.allCases where sym.vnName == vnName {
            self = sym
            return
        }
        return nil
    }
}

public struct BarcodeObservation: VisionObservation, QuadrilateralProviding {
    public let uuid: UUID
    public let confidence: Float
    public let payloadString: String?
    public let symbology: BarcodeSymbology
    public let boundingBox: NormalizedRect
    public let topLeft: NormalizedPoint
    public let topRight: NormalizedPoint
    public let bottomRight: NormalizedPoint
    public let bottomLeft: NormalizedPoint
    public var timeRange: CMTimeRange? { nil }

    fileprivate init(_ item: EncoreBarcodeResult) {
        uuid = item.uuid
        confidence = item.confidence
        payloadString = item.payloadString
        symbology = BarcodeSymbology(vnName: item.symbology) ?? .qr
        boundingBox = NormalizedRect(normalizedRect: item.boundingBox)
        topLeft = NormalizedPoint(x: item.topLeft.x, y: item.topLeft.y)
        topRight = NormalizedPoint(x: item.topRight.x, y: item.topRight.y)
        bottomRight = NormalizedPoint(x: item.bottomRight.x, y: item.bottomRight.y)
        bottomLeft = NormalizedPoint(x: item.bottomLeft.x, y: item.bottomLeft.y)
    }

    public var description: String {
        "BarcodeObservation(\(symbology), \(payloadString ?? ""))"
    }
}

public struct DetectBarcodesRequest: ImageProcessingRequest {
    public typealias Result = [BarcodeObservation]

    public enum Revision: Int, Comparable, Sendable, Equatable, Codable, Hashable {
        case revision1 = 1
        case revision2 = 2
        case revision3 = 3
        case revision4 = 4
        public static func < (a: Revision, b: Revision) -> Bool { a.rawValue < b.rawValue }
    }

    public let revision: Revision
    public static let supportedRevisions: [Revision] = [.revision4, .revision3, .revision2, .revision1]
    public var symbologies: [BarcodeSymbology] = []
    public var coalesceCompositeSymbologies: Bool = false
    public var regionOfInterest: NormalizedRect = .fullImage

    public init(_ revision: Revision? = nil) { self.revision = revision ?? .revision4 }

    public var supportedSymbologies: [BarcodeSymbology] {
        EncoreBarcodeDetector.supportedSymbologies().compactMap { BarcodeSymbology(vnName: $0) }
    }

    public func _encorePerform(on source: EncoreImageSource,
                               orientation: CGImagePropertyOrientation?) async throws -> Result {
        let raw = orientation?.rawValue ?? CGImagePropertyOrientation.up.rawValue
        let syms = symbologies.map { $0.vnName }
        let roi = regionOfInterest.cgRect
        let coalesce = coalesceCompositeSymbologies
        return try await encoreVisionWorker17 {
            try EncoreBarcodeDetector.barcodes(
                in: source.image, pixelBuffer: source.pixelBuffer,
                ciImage: source.ciImage, data: source.data, url: source.url,
                orientation: raw, symbologies: syms,
                regionOfInterest: roi, coalesceCompositeSymbologies: coalesce
            ).map { BarcodeObservation($0) }
        }
    }
}

// MARK: - Rectangle Detection

public struct RectangleObservation: VisionObservation, QuadrilateralProviding {
    public let uuid: UUID
    public let confidence: Float
    public let boundingBox: NormalizedRect
    public let topLeft: NormalizedPoint
    public let topRight: NormalizedPoint
    public let bottomRight: NormalizedPoint
    public let bottomLeft: NormalizedPoint
    public var timeRange: CMTimeRange? { nil }

    fileprivate init(_ item: EncoreRectangleResult) {
        uuid = item.uuid
        confidence = item.confidence
        boundingBox = NormalizedRect(normalizedRect: item.boundingBox)
        topLeft = NormalizedPoint(x: item.topLeft.x, y: item.topLeft.y)
        topRight = NormalizedPoint(x: item.topRight.x, y: item.topRight.y)
        bottomRight = NormalizedPoint(x: item.bottomRight.x, y: item.bottomRight.y)
        bottomLeft = NormalizedPoint(x: item.bottomLeft.x, y: item.bottomLeft.y)
    }

    public var description: String { "RectangleObservation(\(boundingBox))" }
}

public struct DetectRectanglesRequest: ImageProcessingRequest {
    public typealias Result = [RectangleObservation]

    public enum Revision: Int, Comparable, Sendable, Equatable, Codable, Hashable {
        case revision1 = 1
        public static func < (a: Revision, b: Revision) -> Bool { a.rawValue < b.rawValue }
    }

    public let revision: Revision
    public static let supportedRevisions: [Revision] = [.revision1]
    public var minimumAspectRatio: Float = 0.5
    public var maximumAspectRatio: Float = 1.0
    public var quadratureTolerance: Measurement<UnitAngle> = Measurement(value: 30, unit: .degrees)
    public var minimumSize: Float = 0.2
    public var minimumConfidence: Float = 0.0
    public var maximumObservations: Int = 1
    public var regionOfInterest: NormalizedRect = .fullImage

    public init(_ revision: Revision? = nil) { self.revision = revision ?? .revision1 }

    public func _encorePerform(on source: EncoreImageSource,
                               orientation: CGImagePropertyOrientation?) async throws -> Result {
        let raw = orientation?.rawValue ?? CGImagePropertyOrientation.up.rawValue
        return try await encoreVisionWorker17 { [self] in
            let settings = EncoreRectangleSettings()
            settings.minimumAspectRatio = minimumAspectRatio
            settings.maximumAspectRatio = maximumAspectRatio
            settings.quadratureTolerance = Float(quadratureTolerance.converted(to: .degrees).value)
            settings.minimumSize = minimumSize
            settings.minimumConfidence = minimumConfidence
            settings.maximumObservations = UInt(max(0, maximumObservations))
            settings.regionOfInterest = regionOfInterest.cgRect
            return try EncoreRectangleDetector.rectangles(
                in: source.image, pixelBuffer: source.pixelBuffer,
                ciImage: source.ciImage, data: source.data, url: source.url,
                orientation: raw, settings: settings
            ).map { RectangleObservation($0) }
        }
    }
}

// MARK: - Face Rectangle Detection

public struct FaceObservation: VisionObservation, BoundingBoxProviding {
    public struct CaptureQuality: Hashable, Equatable, Codable, Sendable {
        public let score: Float
        public init(score: Float) { self.score = score }
    }

    public let uuid: UUID
    public let confidence: Float
    public let boundingBox: NormalizedRect
    public let roll: Measurement<UnitAngle>?
    public let yaw: Measurement<UnitAngle>?
    public let pitch: Measurement<UnitAngle>?
    public let captureQuality: CaptureQuality?
    public var timeRange: CMTimeRange? { nil }

    fileprivate init(_ item: EncoreFaceResult) {
        uuid = item.uuid
        confidence = item.confidence
        boundingBox = NormalizedRect(normalizedRect: item.boundingBox)
        roll = item.roll.map { Measurement(value: $0.doubleValue, unit: .radians) }
        yaw = item.yaw.map { Measurement(value: $0.doubleValue, unit: .radians) }
        pitch = item.pitch.map { Measurement(value: $0.doubleValue, unit: .radians) }
        captureQuality = item.captureQuality.map { CaptureQuality(score: $0.floatValue) }
    }

    public var description: String { "FaceObservation(\(boundingBox))" }
}

public struct DetectFaceRectanglesRequest: ImageProcessingRequest {
    public typealias Result = [FaceObservation]

    public enum Revision: Int, Comparable, Sendable, Equatable, Codable, Hashable {
        case revision1 = 1
        case revision2 = 2
        case revision3 = 3
        public static func < (a: Revision, b: Revision) -> Bool { a.rawValue < b.rawValue }
    }

    public let revision: Revision
    public static let supportedRevisions: [Revision] = [.revision3, .revision2, .revision1]
    public var regionOfInterest: NormalizedRect = .fullImage

    public init(_ revision: Revision? = nil) { self.revision = revision ?? .revision3 }

    public func _encorePerform(on source: EncoreImageSource,
                               orientation: CGImagePropertyOrientation?) async throws -> Result {
        let raw = orientation?.rawValue ?? CGImagePropertyOrientation.up.rawValue
        let roi = regionOfInterest.cgRect
        return try await encoreVisionWorker17 {
            try EncoreFaceDetector.faces(
                in: source.image, pixelBuffer: source.pixelBuffer,
                ciImage: source.ciImage, data: source.data, url: source.url,
                orientation: raw, regionOfInterest: roi
            ).map { FaceObservation($0) }
        }
    }
}

// MARK: - Image Classification

public struct ClassificationObservation: VisionObservation {
    public let uuid: UUID
    public let confidence: Float
    public let identifier: String
    public var timeRange: CMTimeRange? { nil }

    fileprivate init(_ item: EncoreClassificationResult) {
        uuid = item.uuid
        confidence = item.confidence
        identifier = item.identifier
    }

    public func hasMinimumRecall(_ minimumRecall: Float, forPrecision precision: Float) -> Bool {
        confidence >= precision
    }

    public func hasMinimumPrecision(_ minimumPrecision: Float, forRecall recall: Float) -> Bool {
        confidence >= minimumPrecision
    }

    public var description: String { "ClassificationObservation(\(identifier): \(confidence))" }
}

public struct ClassifyImageRequest: ImageProcessingRequest {
    public typealias Result = [ClassificationObservation]

    public enum Revision: Int, Comparable, Sendable, Equatable, Codable, Hashable {
        case revision1 = 1
        case revision2 = 2
        public static func < (a: Revision, b: Revision) -> Bool { a.rawValue < b.rawValue }
    }

    public let revision: Revision
    public static let supportedRevisions: [Revision] = [.revision2, .revision1]
    public var regionOfInterest: NormalizedRect = .fullImage

    public init(_ revision: Revision? = nil) { self.revision = revision ?? .revision2 }

    public var supportedIdentifiers: [String] {
        EncoreImageClassifier.supportedIdentifiers()
    }

    public func _encorePerform(on source: EncoreImageSource,
                               orientation: CGImagePropertyOrientation?) async throws -> Result {
        let raw = orientation?.rawValue ?? CGImagePropertyOrientation.up.rawValue
        let roi = regionOfInterest.cgRect
        return try await encoreVisionWorker17 {
            try EncoreImageClassifier.classifyImage(
                source.image, pixelBuffer: source.pixelBuffer,
                ciImage: source.ciImage, data: source.data, url: source.url,
                orientation: raw, regionOfInterest: roi
            ).map { ClassificationObservation($0) }
        }
    }
}

// MARK: - Image Feature Print

private final class EncoreFeaturePrintBox: @unchecked Sendable {
    let result: EncoreFeaturePrintResult
    init(_ result: EncoreFeaturePrintResult) { self.result = result }
}

public struct FeaturePrintObservation: VisionObservation {
    public enum ElementType: Int, Hashable, Equatable, Codable, Sendable {
        case unknown = 0
        case float = 1
        case double = 2
    }

    public let uuid: UUID
    public let confidence: Float
    public let elementType: ElementType
    public let elementCount: Int
    public let data: Data
    private let box: EncoreFeaturePrintBox?
    public var timeRange: CMTimeRange? { nil }

    fileprivate init(_ item: EncoreFeaturePrintResult) {
        uuid = item.uuid
        confidence = item.confidence
        elementType = ElementType(rawValue: Int(item.elementType)) ?? .unknown
        elementCount = Int(item.elementCount)
        data = item.data
        box = EncoreFeaturePrintBox(item)
    }

    private func bridgeResult() -> EncoreFeaturePrintResult {
        if let existing = box?.result { return existing }
        let made = EncoreFeaturePrintResult()
        made.uuid = uuid
        made.confidence = confidence
        made.elementType = UInt(elementType.rawValue)
        made.elementCount = UInt(max(0, elementCount))
        made.data = data
        return made
    }

    public func distance(to other: FeaturePrintObservation) throws -> Float {
        var value: Float = 0
        try EncoreFeaturePrintGenerator.computeDistance(&value, from: bridgeResult(), to: other.bridgeResult())
        return value
    }

    public var description: String {
        "FeaturePrintObservation(\(elementCount) x \(elementType))"
    }

    enum CodingKeys: String, CodingKey {
        case uuid, confidence, elementType, elementCount, data
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        uuid = try container.decode(UUID.self, forKey: .uuid)
        confidence = try container.decode(Float.self, forKey: .confidence)
        elementType = try container.decode(ElementType.self, forKey: .elementType)
        elementCount = try container.decode(Int.self, forKey: .elementCount)
        data = try container.decode(Data.self, forKey: .data)
        box = nil
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(uuid, forKey: .uuid)
        try container.encode(confidence, forKey: .confidence)
        try container.encode(elementType, forKey: .elementType)
        try container.encode(elementCount, forKey: .elementCount)
        try container.encode(data, forKey: .data)
    }

    public static func == (a: FeaturePrintObservation, b: FeaturePrintObservation) -> Bool {
        a.uuid == b.uuid && a.confidence == b.confidence
            && a.elementType == b.elementType && a.elementCount == b.elementCount
            && a.data == b.data
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(uuid)
        hasher.combine(confidence)
        hasher.combine(elementType)
        hasher.combine(elementCount)
        hasher.combine(data)
    }
}

public struct GenerateImageFeaturePrintRequest: ImageProcessingRequest {
    public typealias Result = FeaturePrintObservation?

    public enum Revision: Int, Comparable, Sendable, Equatable, Codable, Hashable {
        case revision1 = 1
        case revision2 = 2
        public static func < (a: Revision, b: Revision) -> Bool { a.rawValue < b.rawValue }
    }

    public let revision: Revision
    public static let supportedRevisions: [Revision] = [.revision2, .revision1]
    public var regionOfInterest: NormalizedRect = .fullImage

    public init(_ revision: Revision? = nil) { self.revision = revision ?? .revision2 }

    public func _encorePerform(on source: EncoreImageSource,
                               orientation: CGImagePropertyOrientation?) async throws -> Result {
        let raw = orientation?.rawValue ?? CGImagePropertyOrientation.up.rawValue
        let roi = regionOfInterest.cgRect
        return try await encoreVisionWorker17 {
            let results = try EncoreFeaturePrintGenerator.featurePrints(
                for: source.image, pixelBuffer: source.pixelBuffer,
                ciImage: source.ciImage, data: source.data, url: source.url,
                orientation: raw, regionOfInterest: roi
            )
            return results.first.map { FeaturePrintObservation($0) }
        }
    }
}

// MARK: - Foreground Instance Mask (wraps native iOS 17 VNGenerateForegroundInstanceMaskRequest)

fileprivate final class EncoreForegroundMaskBox: @unchecked Sendable {
    let result: EncoreForegroundMaskResult
    init(_ result: EncoreForegroundMaskResult) { self.result = result }
}

public struct ForegroundInstanceMaskObservation: VisionObservation {
    public let uuid: UUID
    public let confidence: Float
    public let allInstances: IndexSet
    fileprivate let box: EncoreForegroundMaskBox?
    public var timeRange: CMTimeRange? { nil }

    fileprivate init(_ item: EncoreForegroundMaskResult) {
        uuid = item.uuid
        confidence = item.confidence
        allInstances = item.allInstances
        box = EncoreForegroundMaskBox(item)
    }

    public var instanceMask: CVPixelBuffer? {
        box?.result.instanceMaskCF()
    }

    public func generateMaskedImage(for instances: IndexSet,
                                    croppedToInstancesExtent: Bool = false) throws -> CVPixelBuffer {
        guard let result = box?.result else {
            throw NSError(domain: "com.apple.Vision", code: 19,
                          userInfo: [NSLocalizedDescriptionKey: "Foreground instance mask observation is unavailable"])
        }
        let boxed = try result.generateMaskedImage(forInstances: instances, croppedToInstancesExtent: croppedToInstancesExtent)
        return boxed.pixelBufferCF()
    }

    public func generateScaledMask(for instances: IndexSet) throws -> CVPixelBuffer {
        guard let result = box?.result else {
            throw NSError(domain: "com.apple.Vision", code: 19,
                          userInfo: [NSLocalizedDescriptionKey: "Foreground instance mask observation is unavailable"])
        }
        let boxed = try result.generateScaledMask(forInstances: instances)
        return boxed.pixelBufferCF()
    }

    public var description: String {
        "ForegroundInstanceMaskObservation(instances: \(allInstances.count))"
    }

    enum CodingKeys: String, CodingKey {
        case uuid, confidence, allInstances
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        uuid = try container.decode(UUID.self, forKey: .uuid)
        confidence = try container.decode(Float.self, forKey: .confidence)
        allInstances = try container.decode(IndexSet.self, forKey: .allInstances)
        box = nil
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(uuid, forKey: .uuid)
        try container.encode(confidence, forKey: .confidence)
        try container.encode(allInstances, forKey: .allInstances)
    }

    public static func == (a: ForegroundInstanceMaskObservation, b: ForegroundInstanceMaskObservation) -> Bool {
        a.uuid == b.uuid && a.confidence == b.confidence && a.allInstances == b.allInstances
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(uuid)
        hasher.combine(confidence)
        hasher.combine(allInstances)
    }
}

// A handler keeps the original source and its EXIF orientation. A second
// rendering can use a different resolution without changing the observation.
public final class ImageRequestHandler: Sendable {
    fileprivate let source: EncoreImageSource
    fileprivate let orientation: CGImagePropertyOrientation?
    private init(source: EncoreImageSource, orientation: CGImagePropertyOrientation?) {
        self.source = source
        self.orientation = orientation
    }
    public convenience init(_ image: CIImage, orientation: CGImagePropertyOrientation? = nil) {
        self.init(source: EncoreImageSource(ciImage: image), orientation: orientation)
    }
    public convenience init(_ image: CGImage, orientation: CGImagePropertyOrientation? = nil) {
        self.init(source: EncoreImageSource(image: image), orientation: orientation)
    }
    public convenience init(_ image: CVPixelBuffer, orientation: CGImagePropertyOrientation? = nil) {
        self.init(source: EncoreImageSource(pixelBuffer: image), orientation: orientation)
    }
    public convenience init(_ image: Data, orientation: CGImagePropertyOrientation? = nil) {
        self.init(source: EncoreImageSource(data: image), orientation: orientation)
    }
    public convenience init(_ image: URL, orientation: CGImagePropertyOrientation? = nil) {
        self.init(source: EncoreImageSource(url: image), orientation: orientation)
    }

    public func perform<T: VisionRequest>(_ request: T) async throws -> T.Result {
        guard let processor = request as? any ImageProcessingRequest else {
            throw VisionError.unsupportedRequest(request.description)
        }
        let result = try await processor._encorePerform(on: source, orientation: orientation)
        guard let typed = result as? T.Result else {
            throw VisionError.internalError("Unexpected result for \(request)")
        }
        return typed
    }
}

// Mask rows are stored top-to-bottom, with padding between rows. Vision
// normalized coordinates use the lower-left origin and include both edges.
func encoreMaskLabel17(_ point: NormalizedPoint, width: Int, height: Int,
                       stride: Int, bytes: UnsafeRawBufferPointer) -> UInt8? {
    guard width > 0, height > 0, stride >= width, height <= bytes.count / stride,
          (0...1).contains(point.x), (0...1).contains(point.y) else { return nil }
    let x = min(Int(point.x * CGFloat(width)), width - 1)
    let y = min(Int((1 - point.y) * CGFloat(height)), height - 1)
    return bytes[y * stride + x]
}

// Preserve the instance labels, not row padding or references to a locked
// CVPixelBuffer. A decoded observation can still answer hit tests.
public struct PixelBufferObservation: VisionObservation {
    public let uuid: UUID
    public let confidence: Float
    public var timeRange: CMTimeRange? { nil }
    public var pixelFormat: OSType { kCVPixelFormatType_OneComponent8 }
    public var size: CGSize { CGSize(width: width, height: height) }
    public var description: String { "PixelBufferObservation(\(width)x\(height))" }
    private let width: Int
    private let height: Int
    private let labels: Data

    init(uuid: UUID, confidence: Float, width: Int, height: Int, labels: Data) throws {
        guard width > 0, height > 0, height <= labels.count / width, width * height == labels.count else {
            throw VisionError.invalidFormat("Invalid mask dimensions")
        }
        self.uuid = uuid
        self.confidence = confidence
        self.width = width
        self.height = height
        self.labels = labels
    }

    fileprivate init(_ result: EncoreForegroundMaskResult) throws {
        guard let buffer = result.instanceMaskCF(),
              CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_OneComponent8 else {
            throw VisionError.invalidFormat("Expected an 8-bit instance mask")
        }
        guard CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else {
            throw VisionError.dataUnavailable("Cannot lock the instance mask")
        }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer)
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        guard let base = CVPixelBufferGetBaseAddress(buffer), w > 0, h > 0,
              stride >= w, h <= CVPixelBufferGetDataSize(buffer) / stride else {
            throw VisionError.invalidFormat("Truncated instance mask")
        }
        var bytes = Data(capacity: w * h)
        for y in 0..<h {
            bytes.append(base.advanced(by: y * stride).assumingMemoryBound(to: UInt8.self), count: w)
        }
        try self.init(uuid: result.uuid, confidence: result.confidence, width: w, height: h, labels: bytes)
    }

    private enum CodingKeys: String, CodingKey { case uuid, confidence, width, height, labels }
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(uuid: values.decode(UUID.self, forKey: .uuid), confidence: values.decode(Float.self, forKey: .confidence),
                      width: values.decode(Int.self, forKey: .width), height: values.decode(Int.self, forKey: .height),
                      labels: values.decode(Data.self, forKey: .labels))
    }

    public func pixel(at point: NormalizedPoint) -> Float {
        labels.withUnsafeBytes {
            Float(encoreMaskLabel17(point, width: width, height: height, stride: width, bytes: $0) ?? 0)
        }
    }
    public func withUnsafePointer<R>(_ body: (UnsafeRawPointer) -> R) -> R {
        // Both initializers validate non-empty storage.
        labels.withUnsafeBytes { body($0.baseAddress!) }
    }
}

public struct InstanceMaskObservation: VisionObservation {
    private let mask: ForegroundInstanceMaskObservation
    public var uuid: UUID { mask.uuid }
    public var confidence: Float { mask.confidence }
    public var timeRange: CMTimeRange? { mask.timeRange }
    public var allInstances: IndexSet { mask.allInstances }
    public var description: String { "InstanceMaskObservation(instances: \(allInstances.count))" }

    public let allInstancesMask: PixelBufferObservation
    fileprivate init(_ item: EncoreForegroundMaskResult) throws {
        mask = ForegroundInstanceMaskObservation(item)
        allInstancesMask = try PixelBufferObservation(item)
    }

    public func instanceAtPoint(_ point: NormalizedPoint) -> IndexSet {
        let label = Int(allInstancesMask.pixel(at: point))
        guard label != 0, allInstances.contains(label) else { return [] }
        return IndexSet(integer: label)
    }

    private func result(for handler: ImageRequestHandler) throws -> EncoreForegroundMaskResult {
        guard let result = mask.box?.result else {
            throw VisionError.dataUnavailable("Native rescaling needs the original Vision observation")
        }
        let source = handler.source
        return try result.renderSource(image: source.image, pixelBuffer: source.pixelBuffer,
                                       ciImage: source.ciImage, data: source.data, url: source.url,
                                       orientation: handler.orientation?.rawValue ?? CGImagePropertyOrientation.up.rawValue)
    }

    public func generateScaledMask(for instances: IndexSet, scaledToImageFrom handler: ImageRequestHandler) throws -> CVPixelBuffer {
        let output = try result(for: handler).generateScaledMask(forInstances: instances)
        return output.pixelBufferCF()
    }

    public func generateMaskedImage(for instances: IndexSet, imageFrom handler: ImageRequestHandler,
                                    croppedToInstancesExtent: Bool = false) throws -> CVPixelBuffer {
        let output = try result(for: handler).generateMaskedImage(forInstances: instances,
                                                                  croppedToInstancesExtent: croppedToInstancesExtent)
        return output.pixelBufferCF()
    }
}

public struct GenerateForegroundInstanceMaskRequest: ImageProcessingRequest {
    public typealias Result = InstanceMaskObservation?

    public enum Revision: Int, Comparable, Sendable, Equatable, Codable, Hashable {
        case revision1 = 1
        public static func < (a: Revision, b: Revision) -> Bool { a.rawValue < b.rawValue }
    }

    public let revision: Revision
    public static let supportedRevisions: [Revision] = [.revision1]
    public var regionOfInterest: NormalizedRect = .fullImage

    public init(_ revision: Revision? = nil) { self.revision = revision ?? .revision1 }

    public func _encorePerform(on source: EncoreImageSource,
                               orientation: CGImagePropertyOrientation?) async throws -> Result {
        let raw = orientation?.rawValue ?? CGImagePropertyOrientation.up.rawValue
        let roi = regionOfInterest.cgRect
        return try await encoreVisionWorker17 {
            let results = try EncoreForegroundMaskGenerator.foregroundMasks(
                for: source.image, pixelBuffer: source.pixelBuffer,
                ciImage: source.ciImage, data: source.data, url: source.url,
                orientation: raw, regionOfInterest: roi
            )
            return try results.first.map { try InstanceMaskObservation($0) }
        }
    }
}

// MARK: - Coordinate Conversion

public enum CoordinateOrigin: Hashable, Sendable { case upperLeft, lowerLeft }
extension NormalizedRect {
    public func toImageCoordinates(_ imageSize: CGSize, origin: CoordinateOrigin = .lowerLeft) -> CGRect {
        let r = cgRect
        return CGRect(x: r.minX * imageSize.width, y: (origin == .lowerLeft ? r.minY : 1 - r.maxY) * imageSize.height,
                      width: r.width * imageSize.width, height: r.height * imageSize.height)
    }
}
