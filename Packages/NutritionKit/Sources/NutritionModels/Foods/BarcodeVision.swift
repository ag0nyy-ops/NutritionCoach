import Foundation
import CoreGraphics
import ImageIO
import Vision

/// Finds barcodes in a still photo with Vision. The fallback for the on-device model's BarcodeReaderTool, and handy on its own.
public enum BarcodeVision {
    private struct Box: @unchecked Sendable { let image: CGImage }

    public static func codes(in image: CGImage, orientation: CGImagePropertyOrientation = .up) async -> [String] {
        let box = Box(image: image)
        return await Task.detached(priority: .userInitiated) {
            // Revision 1 is the CPU implementation: the default one needs hardware the simulator doesn't have, and it's plenty for still photos.
            for revision in [VNDetectBarcodesRequestRevision1, VNDetectBarcodesRequest.currentRevision] {
                let req = VNDetectBarcodesRequest()
                req.revision = revision
                guard (try? VNImageRequestHandler(cgImage: box.image, orientation: orientation).perform([req])) != nil else { continue }
                var seen = Set<String>()
                let found = (req.results ?? []).compactMap { $0.payloadStringValue }.filter { seen.insert($0).inserted }
                if !found.isEmpty { return found }
            }
            return []
        }.value
    }
}
