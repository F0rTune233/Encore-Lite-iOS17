import CoreGraphics
import CoreImage
import Foundation
import ImageIO

// Host test for Vision 18.0 requests & image sources (CIImage, Data, URL, CGImage)
// backed by VisionBridge.m + Vision.swift.
@main struct Vision18Tests {
    private static func makeQRCode(payload: String) -> (ciImage: CIImage, cgImage: CGImage, pngData: Data) {
        let filter = CIFilter(name: "CIQRCodeGenerator")!
        filter.setValue(Data(payload.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        let raw = filter.outputImage!
        // Scale up and add a white quiet-zone border so Vision detects reliably.
        let scaled = raw.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        let paddedExtent = scaled.extent.insetBy(dx: -40, dy: -40)
        let whiteBackground = CIImage(color: CIColor(red: 1, green: 1, blue: 1, alpha: 1))
            .cropped(to: paddedExtent)
        let composed = scaled.composited(over: whiteBackground)
            .transformed(by: CGAffineTransform(translationX: -paddedExtent.origin.x, y: -paddedExtent.origin.y))
        let context = CIContext()
        let cgImage = context.createCGImage(composed, from: composed.extent)!
        let mutableData = NSMutableData()
        let dest = CGImageDestinationCreateWithData(mutableData, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, cgImage, nil)
        precondition(CGImageDestinationFinalize(dest))
        return (composed, cgImage, mutableData as Data)
    }

    private static func checkCancellation() async throws {
        let (events, signal) = AsyncStream<Void>.makeStream()
        let resume = DispatchSemaphore(value: 0)
        let work = Task {
            try await encoreVisionWorker17 {
                signal.yield(())
                signal.finish()
                precondition(resume.wait(timeout: .now() + 10) == .success)
                return 42
            }
        }
        for await _ in events { break }
        work.cancel()
        resume.signal()
        do {
            _ = try await work.value
            preconditionFailure("Delivered a stale result after cancellation")
        } catch VisionError.requestCancelled {}
    }

    static func main() async throws {
        try await checkCancellation()
        let point = NormalizedPoint(normalizedPoint: CGPoint(x: 0.125, y: 0.25))
        precondition(point.verticallyFlipped().cgPoint == CGPoint(x: 0.125, y: 0.75))
        precondition(NormalizedPoint.zero.verticallyFlipped().y == 1)
        let roi = NormalizedRect(x: 0.25, y: 0.125, width: 0.5, height: 0.25)
        precondition(roi.verticallyFlipped().origin.y == 0.625 && roi.verticallyFlipped().verticallyFlipped() == roi)
        // A 3x2 mask with one padding byte at the end of each row.
        let labels: [UInt8] = [1, 0, 3, 255, 4, 5, 6, 255]
        labels.withUnsafeBytes { bytes in
            func label(_ x: CGFloat, _ y: CGFloat) -> UInt8? {
                encoreMaskLabel17(NormalizedPoint(x: x, y: y), width: 3, height: 2, stride: 4, bytes: bytes)
            }
            precondition(label(0, 1) == 1 && label(1, 1) == 3)
            precondition(label(0, 0) == 4 && label(1, 0) == 6)
            precondition(label(0.5, 0.75) == 0 && label(0.5, 0.25) == 5)
            precondition(label(-0.01, 0) == nil && label(.nan, 1) == nil && label(1, .infinity) == nil)
            precondition(encoreMaskLabel17(.zero, width: 3, height: 2, stride: 5, bytes: bytes) == nil)
        }
        let pixelMask = try PixelBufferObservation(uuid: UUID(), confidence: 1, width: 3, height: 2,
                                                  labels: Data([1, 0, 3, 4, 5, 6]))
        let encodedMask = try JSONEncoder().encode(pixelMask)
        let decodedMask = try JSONDecoder().decode(PixelBufferObservation.self, from: encodedMask)
        precondition(decodedMask == pixelMask && decodedMask.pixel(at: .zero) == 4)
        precondition(decodedMask.pixel(at: NormalizedPoint(x: 0.5, y: 0.75)) == 0)
        precondition(decodedMask.withUnsafePointer { $0.load(as: UInt8.self) } == 1)
        do {
            _ = try PixelBufferObservation(uuid: UUID(), confidence: 1, width: .max, height: 2, labels: Data([1]))
            preconditionFailure("A truncated mask should not decode")
        } catch VisionError.invalidFormat {}
        let expected = "https://encore.example/vision18"
        let qr = makeQRCode(payload: expected)

        var barcodeRequest = DetectBarcodesRequest()
        barcodeRequest.symbologies = [.qr]
        precondition(!barcodeRequest.supportedSymbologies.isEmpty)

        // 1. perform(on: CIImage)
        let fromCI = try await ImageRequestHandler(qr.ciImage).perform(barcodeRequest)
        precondition(fromCI.count == 1, "Expected 1 barcode from CIImage, got \(fromCI.count)")
        precondition(fromCI[0].symbology == .qr)
        precondition(fromCI[0].payloadString == expected)
        precondition(fromCI[0].boundingBox.width > 0 && fromCI[0].boundingBox.height > 0)

        // Unsupported filters must not silently turn into an all-formats scan.
        let unsupported = try EncoreBarcodeDetector.barcodes(
            in: qr.cgImage, pixelBuffer: nil, ciImage: nil, data: nil, url: nil,
            orientation: CGImagePropertyOrientation.up.rawValue,
            symbologies: ["EncoreUnknownFormat"], regionOfInterest: NormalizedRect.fullImage.cgRect,
            coalesceCompositeSymbologies: false)
        precondition(unsupported.isEmpty)
        barcodeRequest.symbologies = [.qr, .msiPlessey]

        // 2. perform(on: Data)
        let fromData = try await barcodeRequest.perform(on: qr.pngData)
        precondition(fromData.count == 1, "Expected 1 barcode from Data, got \(fromData.count)")
        precondition(fromData[0].payloadString == expected)

        // 3. perform(on: URL)
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("encore-vision18-\(UUID().uuidString).png")
        try qr.pngData.write(to: tempURL)
        defer { try? FileManager.default.removeItem(at: tempURL) }
        let fromURL = try await barcodeRequest.perform(on: tempURL)
        precondition(fromURL.count == 1, "Expected 1 barcode from URL, got \(fromURL.count)")
        precondition(fromURL[0].payloadString == expected)

        // 4. perform(on: CGImage)
        let fromCG = try await barcodeRequest.perform(on: qr.cgImage)
        precondition(fromCG.count == 1 && fromCG[0].payloadString == expected)

        // 5. Feature print generation & self-distance
        let fpRequest = GenerateImageFeaturePrintRequest()
        if let fp1 = try await fpRequest.perform(on: qr.cgImage),
           let fp2 = try await fpRequest.perform(on: qr.pngData) {
            let selfDist = try fp1.distance(to: fp1)
            precondition(selfDist >= 0 && selfDist < 0.001, "Expected zero self feature print distance, got \(selfDist)")
            let d = try fp1.distance(to: fp2)
            precondition(d >= 0 && d < 0.1, "Expected small CGImage-vs-PNG feature print distance, got \(d)")
            // Verify Codable round-trip & fallback distance
            let encoded = try JSONEncoder().encode(fp1)
            let decoded = try JSONDecoder().decode(FeaturePrintObservation.self, from: encoded)
            precondition(decoded == fp1)
            let fallbackDist = try decoded.distance(to: decoded)
            precondition(fallbackDist == 0)
        }

        // 6. Rectangle & face requests execute cleanly on synthetic image
        let rects = try await DetectRectanglesRequest().perform(on: qr.cgImage)
        _ = rects
        let faces = try await DetectFaceRectanglesRequest().perform(on: qr.cgImage)
        precondition(faces.isEmpty)

        print("Vision 18.0 requests (CIImage, Data, URL, CGImage, barcodes, feature print) verified")
    }
}
