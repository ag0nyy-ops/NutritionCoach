import XCTest
import CoreGraphics
import CoreText
import CoreImage
import NutritionCore
@testable import NutritionModels

/// The camera isn't testable off-device, but the Vision -> parser path is: render a nutrition panel to an image and read it back.
final class LabelOCRTests: XCTestCase {
    private func render(_ rows: [(String, String)]) -> CGImage {
        let w = 900, h = 120 + rows.count * 64
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, 40, nil)
        func draw(_ s: String, x: CGFloat, y: CGFloat) {
            let attr = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: CGColor(gray: 0, alpha: 1)])
            ctx.textPosition = CGPoint(x: x, y: y)
            CTLineDraw(CTLineCreateWithAttributedString(attr), ctx)
        }
        for (i, (left, right)) in rows.enumerated() {
            let y = CGFloat(h - 100 - i * 64)
            draw(left, x: 40, y: y)
            if !right.isEmpty { draw(right, x: 640, y: y) }
        }
        return ctx.makeImage()!
    }

    func test_visionReadsARenderedNutritionPanelAndTheParserUnderstandsIt() async throws {
        let panel: [(String, String)] = [
            ("Nutrition Facts", ""), ("Serving size 2/3 cup (55g)", ""), ("Calories 230", ""),
            ("Total Fat 8g", "10%"), ("Sodium 160mg", "7%"), ("Total Carbohydrate 37g", "13%"),
            ("Dietary Fiber 4g", "14%"), ("Total Sugars 12g", ""), ("Protein 3g", ""),
        ]
        let lines = await LabelOCR.lines(in: render(panel))
        XCTAssertFalse(lines.isEmpty, "Vision returned no text")
        let label = LabelParser.parse(lines: lines)
        XCTAssertEqual(label.kcal, 230, "lines: \(lines)")
        XCTAssertEqual(label.fat, 8, "lines: \(lines)")
        XCTAssertEqual(label.carbs, 37, "lines: \(lines)")
        XCTAssertEqual(label.protein, 3, "lines: \(lines)")
        XCTAssertEqual(label.sodiumMg, 160, "lines: \(lines)")
        XCTAssertEqual(label.servingGrams, 55, "lines: \(lines)")
        XCTAssertTrue(label.isUsable)
    }

    func test_rowGroupingJoinsWordsOnTheSameLine() {
        let obs: [(text: String, box: CGRect)] = [("8g", CGRect(x: 0.6, y: 0.50, width: 0.1, height: 0.04)),
                                                  ("Total Fat", CGRect(x: 0.1, y: 0.502, width: 0.3, height: 0.04)),
                                                  ("Calories 230", CGRect(x: 0.1, y: 0.7, width: 0.4, height: 0.04))]
        XCTAssertEqual(LabelOCR.group(obs), ["Calories 230", "Total Fat 8g"])
    }
}

final class BarcodeVisionTests: XCTestCase {
    func test_visionFindsAGeneratedCode128() async throws {
        let filter = CIFilter(name: "CICode128BarcodeGenerator")!
        filter.setValue(Data("0643843714477".utf8), forKey: "inputMessage")
        filter.setValue(10, forKey: "inputQuietSpace")
        let ci = try XCTUnwrap(filter.outputImage).transformed(by: CGAffineTransform(scaleX: 4, y: 4))
        let cg = try XCTUnwrap(CIContext().createCGImage(ci, from: ci.extent))
        let codes = await BarcodeVision.codes(in: cg)
        XCTAssertEqual(codes, ["0643843714477"])
    }
}
