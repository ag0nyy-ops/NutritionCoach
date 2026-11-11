import XCTest
@testable import NutritionCore

final class AIPhotoSizeTests: XCTestCase {
    func test_longEdgeBecomesMaxAndRatioIsKept() {
        let s = AIPhoto.scaledSize(width: 4032, height: 3024)
        XCTAssertEqual(s.width, 1024); XCTAssertEqual(s.height, 768)
        let p = AIPhoto.scaledSize(width: 3024, height: 4032)
        XCTAssertEqual(p.width, 768); XCTAssertEqual(p.height, 1024)
    }
    func test_smallPhotosAreNotUpscaled() {
        let s = AIPhoto.scaledSize(width: 800, height: 600)
        XCTAssertEqual(s.width, 800); XCTAssertEqual(s.height, 600)
    }
    func test_extremeAspectKeepsAtLeastOnePoint() {
        let s = AIPhoto.scaledSize(width: 20000, height: 10)
        XCTAssertEqual(s.width, 1024); XCTAssertGreaterThanOrEqual(s.height, 1)
    }
}
