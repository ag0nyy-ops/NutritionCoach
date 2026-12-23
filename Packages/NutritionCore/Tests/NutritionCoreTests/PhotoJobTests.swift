import XCTest
@testable import NutritionCore

final class PhotoJobTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 2_000_000_000)

    private func job(_ state: PhotoJob.State, age: TimeInterval = 0, attempts: Int = 0) -> PhotoJob {
        var j = PhotoJob(created: now.addingTimeInterval(-age), meal: "lunch", day: now, state: state)
        j.attempts = attempts
        return j
    }

    func testAJobCaughtMidRunGoesBackInLine() {
        XCTAssertEqual(PhotoQueueRules.recovered([job(.working, attempts: 1)], now: now).map(\.state), [.queued])
    }

    func testAJobThatKeepsTakingTheAppDownFails() {
        let out = PhotoQueueRules.recovered([job(.working, attempts: PhotoQueueRules.maxAttempts)], now: now)
        XCTAssertEqual(out.map(\.state), [.failed])
        XCTAssertNotNil(out.first?.failureDetail)
    }

    func testOldJobsAreDroppedAndOthersKeepTheirState() {
        let out = PhotoQueueRules.recovered([job(.ready, age: PhotoQueueRules.keepFor + 1), job(.ready), job(.waiting)], now: now)
        XCTAssertEqual(out.map(\.state), [.ready, .waiting])
    }

    func testWaitingJobsOnlyRunInTheForeground() {
        let waiting = job(.waiting, age: 10), queued = job(.queued)
        XCTAssertEqual(PhotoQueueRules.next(in: [queued, waiting], inForeground: true)?.id, waiting.id)
        XCTAssertEqual(PhotoQueueRules.next(in: [queued, waiting], inForeground: false)?.id, queued.id)
        XCTAssertNil(PhotoQueueRules.next(in: [waiting, job(.ready), job(.failed)], inForeground: false))
    }

    func testSummary() {
        XCTAssertEqual(PhotoQueueRules.summary(foods: 1, kcal: 0, unmatched: 1), "1 food, 1 to pick by hand")
        XCTAssertEqual(PhotoQueueRules.summary(foods: 3, kcal: 619.6, unmatched: 0), "3 foods, about 620 kcal")
    }

    func testAJobSurvivesARoundTripToDisk() throws {
        var j = job(.ready)
        j.items = [AIPhotoItem(name: "jasmine rice", estimatedGrams: 180, confidence: .medium)]
        XCTAssertEqual(try JSONDecoder().decode(PhotoJob.self, from: JSONEncoder().encode(j)), j)
    }
}
