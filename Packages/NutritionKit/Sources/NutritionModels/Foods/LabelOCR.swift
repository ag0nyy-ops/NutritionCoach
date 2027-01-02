import Foundation
import CoreGraphics
import ImageIO
import Vision
import CoreML

/// Reads text off a photo of a Nutrition Facts panel with Vision, as lines top to bottom
/// (words on the same row are joined, so "Total Fat" and "8g" end up together).
public enum LabelOCR {
    private struct Box: @unchecked Sendable { let image: CGImage }

    public static func lines(in image: CGImage, orientation: CGImagePropertyOrientation = .up) async -> [String] {
        let box = Box(image: image)
        return await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            func read() -> [(String, CGRect)] {
                guard (try? VNImageRequestHandler(cgImage: box.image, orientation: orientation).perform([request])) != nil else { return [] }
                return (request.results ?? []).compactMap { o in o.topCandidates(1).first.map { ($0.string, o.boundingBox) } }
            }
            var obs = read()
            // Nothing at all can mean the neural engine isn't usable (virtual machines): try once more on the CPU.
            if obs.isEmpty, let stages = try? request.supportedComputeStageDevices {
                for (stage, devices) in stages {
                    if let cpu = devices.first(where: { if case .cpu = $0 { true } else { false } }) { request.setComputeDevice(cpu, for: stage) }
                }
                obs = read()
            }
            return group(obs)
        }.value
    }

    /// Vision's boxes have a bottom-left origin: higher y = higher on the page.
    static func group(_ obs: [(text: String, box: CGRect)]) -> [String] {
        var rows: [[(text: String, box: CGRect)]] = []
        for o in obs.sorted(by: { $0.box.midY > $1.box.midY }) {
            if let i = rows.firstIndex(where: { abs($0[0].box.midY - o.box.midY) < max(0.008, o.box.height * 0.5) }) { rows[i].append(o) }
            else { rows.append([o]) }
        }
        return rows.map { $0.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: " ") }
    }
}
