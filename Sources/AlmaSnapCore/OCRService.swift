import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import Vision
import AppKit

public struct OCRLine: Equatable, Codable {
    public let text: String
    /// Normalized (0..1) bounding box, origin bottom-left (Vision convention).
    public let boundingBox: CGRect
    public init(text: String, boundingBox: CGRect) { self.text = text; self.boundingBox = boundingBox }
}

public enum OCRError: Error, LocalizedError {
    case failed(Error)
    case workerFailed(String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .failed(let e): return "文字识别失败：\(e.localizedDescription)"
        case .workerFailed(let msg): return "文字识别失败：\(msg)"
        case .cancelled: return "文字识别已取消。"
        }
    }
}

/// Thread-safe cancellation handle for an in-flight out-of-process OCR job.
public final class OCRCancellationToken: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private weak var process: Process?

    public init() {}

    public var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func attach(_ process: Process) {
        lock.lock()
        let shouldTerminate = cancelled
        self.process = process
        lock.unlock()
        if shouldTerminate && process.isRunning {
            process.terminate()
        }
    }

    public func cancel() {
        lock.lock()
        cancelled = true
        let p = process
        lock.unlock()
        if let p, p.isRunning {
            p.terminate()
        }
    }
}

public enum OCRService {
    public static let workerFlag = "--ocr-worker"

    /// Downsample an image so its longest side is at most `maxSide` pixels (Vision is slow on full-res 4K+ screens).
    public static func downsample(_ image: CGImage, maxSide: Int = 2000) -> CGImage {
        let w = image.width, h = image.height
        let longest = max(w, h)
        guard longest > maxSide, longest > 0 else { return image }
        let ratio = CGFloat(maxSide) / CGFloat(longest)
        let nw = max(1, Int((CGFloat(w) * ratio).rounded()))
        let nh = max(1, Int((CGFloat(h) * ratio).rounded()))
        guard let ctx = CGContext(data: nil, width: nw, height: nh, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: nw, height: nh))
        return ctx.makeImage() ?? image
    }

    /// In-process Vision OCR. Used inside the short-lived `--ocr-worker` subprocess (and directly in unit tests / fallback).
    public static func recognize(image: CGImage, languages: [String] = ["zh-Hans", "en-US"]) throws -> [OCRLine] {
        let input = downsample(image)
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.recognitionLanguages = languages
        req.usesLanguageCorrection = true
        req.automaticallyDetectsLanguage = true
        req.revision = VNRecognizeTextRequestRevision3
        let handler = VNImageRequestHandler(cgImage: input, options: [:])
        do {
            try handler.perform([req])
        } catch {
            throw OCRError.failed(error)
        }
        return (req.results ?? []).compactMap { obs in
            guard let c = obs.topCandidates(1).first else { return nil }
            return OCRLine(text: c.string, boundingBox: obs.boundingBox)
        }
    }

    /// Run Vision OCR inside a short-lived child `AlmaSnap --ocr-worker` process so Vision / Espresso / ANE
    /// model weights (~85–100 MB) are reclaimed completely by macOS as soon as OCR finishes.
    /// Automatically falls back to in-process `recognize(image:languages:)` when no AlmaSnap executable is available (e.g. XCTest).
    public static func recognizeIsolated(
        image: CGImage,
        languages: [String] = ["zh-Hans", "en-US"],
        workerExecutableURL: URL? = nil,
        cancellationToken: OCRCancellationToken? = nil
    ) throws -> [OCRLine] {
        if cancellationToken?.isCancelled == true {
            throw OCRError.cancelled
        }

        guard let execURL = workerExecutableURL ?? defaultWorkerExecutableURL() else {
            return try recognize(image: image, languages: languages)
        }

        let input = downsample(image)
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("almasnap-ocr-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        guard writeFastPNG(input, to: tempURL) else {
            if cancellationToken?.isCancelled == true {
                throw OCRError.cancelled
            }
            return try recognize(image: image, languages: languages)
        }

        let process = Process()
        process.executableURL = execURL
        process.arguments = [workerFlag, tempURL.path, "--languages", languages.joined(separator: ",")]

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        process.standardInput = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            if cancellationToken?.isCancelled == true {
                throw OCRError.cancelled
            }
            // Fall back to in-process OCR if spawning the helper fails for any environment reason.
            return try recognize(image: image, languages: languages)
        }

        cancellationToken?.attach(process)

        var stdoutData = Data()
        var stderrData = Data()
        let readGroup = DispatchGroup()

        readGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
            readGroup.leave()
        }
        readGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            readGroup.leave()
        }

        process.waitUntilExit()
        readGroup.wait()

        if cancellationToken?.isCancelled == true {
            throw OCRError.cancelled
        }

        guard process.terminationStatus == 0 else {
            let errText = String(data: stderrData, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw OCRError.workerFailed(errText.isEmpty ? "OCR 进程异常退出（code \(process.terminationStatus)）" : errText)
        }

        do {
            return try JSONDecoder().decode([OCRLine].self, from: stdoutData)
        } catch {
            throw OCRError.failed(error)
        }
    }

    /// Entry point for `AlmaSnap --ocr-worker <imagePath> [--languages zh-Hans,en-US]`.
    /// Runs without initializing `NSApplication` so it stays headless and exits immediately after writing JSON to stdout.
    public static func runWorkerCLI(arguments: [String]) -> Int32 {
        guard let flagIdx = arguments.firstIndex(of: workerFlag),
              flagIdx + 1 < arguments.count else {
            writeStderr("Missing image path argument")
            return 2
        }

        let imagePath = arguments[flagIdx + 1]
        var languages = ["zh-Hans", "en-US"]
        if let langIdx = arguments.firstIndex(of: "--languages"), langIdx + 1 < arguments.count {
            let parsed = arguments[langIdx + 1]
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            if !parsed.isEmpty {
                languages = parsed
            }
        }

        let url = URL(fileURLWithPath: imagePath)
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            writeStderr("Failed to load input image at \(imagePath)")
            return 3
        }

        do {
            let lines = try recognize(image: cgImage, languages: languages)
            let data = try JSONEncoder().encode(lines)
            FileHandle.standardOutput.write(data)
            return 0
        } catch {
            writeStderr((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
            return 1
        }
    }

    public static func defaultWorkerExecutableURL() -> URL? {
        guard let url = Bundle.main.executableURL,
              url.lastPathComponent == "AlmaSnap",
              FileManager.default.isExecutableFile(atPath: url.path) else {
            return nil
        }
        return url
    }

    private static func writeFastPNG(_ image: CGImage, to url: URL) -> Bool {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            return false
        }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest)
    }

    private static func writeStderr(_ message: String) {
        if let data = (message + "\n").data(using: .utf8) {
            FileHandle.standardError.write(data)
        }
    }

    public static func recognizedText(from image: CGImage, languages: [String] = ["zh-Hans", "en-US"]) throws -> String {
        let lines = try recognize(image: image, languages: languages)
        return lines.map(\.text).joined(separator: "\n")
    }
}
