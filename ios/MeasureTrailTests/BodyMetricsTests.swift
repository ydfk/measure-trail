import XCTest
@testable import MeasureTrail

final class BodyMetricsTests: XCTestCase {
    func testBMIUsesMetersAndKilogramsRegardlessOfDisplayUnit() throws {
        XCTAssertEqual(try XCTUnwrap(BodyMetrics.bmi(weightG: 80_000, heightMM: 1_750)), 26.12244898, accuracy: 0.00001)
        XCTAssertEqual(try XCTUnwrap(BodyMetrics.waistHeightRatio(waistMM: 850, heightMM: 1_750)), 0.485714, accuracy: 0.00001)
        XCTAssertNil(BodyMetrics.bmi(weightG: 80_000, heightMM: nil))
        XCTAssertNil(BodyMetrics.bmi(weightG: 80_000, heightMM: 0))
        XCTAssertNil(BodyMetrics.waistHeightRatio(waistMM: nil, heightMM: 1_750))
        XCTAssertNil(InsightsView.Metric.ratio.value(weightG: 80_000, waistMM: nil, heightMM: 1_750))
    }

    func testProfileInputRoundTripsHeightAndTargetUnits() throws {
        XCTAssertEqual(try XCTUnwrap(ProfileInput.heightInMillimeters("175.5")), 1_755)
        XCTAssertEqual(ProfileInput.displayHeight(1_755), (175.5).formatted(.number.precision(.fractionLength(1))))
        XCTAssertEqual(try XCTUnwrap(ProfileInput.weightInGrams("140", unit: "jin")), 70_000)
        XCTAssertEqual(try XCTUnwrap(ProfileInput.weightInGrams("70", unit: "kg")), 70_000)
        XCTAssertNil(try XCTUnwrap(ProfileInput.heightInMillimeters("")))
        XCTAssertNil(try XCTUnwrap(ProfileInput.weightInGrams("", unit: "kg")))
        XCTAssertTrue(ProfileInput.heightInMillimeters("175cm") == nil)
        XCTAssertTrue(ProfileInput.weightInGrams("70kg", unit: "kg") == nil)
    }

    func testMalformedAndOverflowingInputIsRejected() {
        for input in ["76kg", "1.2.3", "1e100", "NaN", "∞", String(repeating: "9", count: 100)] {
            XCTAssertThrowsError(try MeasurementInput.make(weightText: input, waistText: "", note: ""))
        }
        XCTAssertThrowsError(try MeasurementInput.make(weightText: "76", waistText: "80cm", note: ""))
    }

    func testCalendarDatesRoundTripWithoutUTCShiftingTheDay() throws {
        for zone in ["Asia/Shanghai", "America/Los_Angeles", "Pacific/Kiritimati"] {
            let timeZone = try XCTUnwrap(TimeZone(identifier: zone))
            let date = try XCTUnwrap(MeasurementDate.parse("2026-12-12", timeZone: timeZone))
            XCTAssertEqual(MeasurementDate.string(date, timeZone: timeZone), "2026-12-12")
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            XCTAssertEqual(calendar.component(.hour, from: date), 0)
            XCTAssertEqual(calendar.component(.day, from: date), 12)
        }
        XCTAssertNotNil(MeasurementDate.timestamp("2026-12-12T08:00:00.123Z"))
        XCTAssertNotNil(MeasurementDate.timestamp("2026-12-12T08:00:00Z"))
    }
}
