import XCTest
@testable import MeasureTrail

final class APIContractTests: XCTestCase {
    func testProfileUsesServerHeightKeyForReadAndWrite() throws {
        let payload = #"{"heightMm":1750,"targetWeightG":70000,"preferredUnit":"kg","timezone":"Asia/Shanghai"}"#.data(using: .utf8)!
        let profile = try JSONDecoder().decode(APIClient.ProfileResponse.self, from: payload)
        XCTAssertEqual(profile.heightMM, 1_750)
        let encoded = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(profile)) as? [String: Any])
        XCTAssertEqual(encoded["heightMm"] as? Int, 1_750)
        XCTAssertNil(encoded["heightMM"])
        XCTAssertEqual(encoded["targetWeightG"] as? Int, 70_000)
    }

    func testProfileAllowsClearingHeightAndGoal() throws {
        let payload = #"{"heightMm":null,"targetWeightG":null,"preferredUnit":"jin","timezone":"Asia/Shanghai"}"#.data(using: .utf8)!
        let profile = try JSONDecoder().decode(APIClient.ProfileResponse.self, from: payload)
        XCTAssertNil(profile.heightMM)
        XCTAssertNil(profile.targetWeightG)
    }

    func testMeasurementChangeDecodesHealthKitFields() throws {
        let payload = """
        {
          "id": "measurement-1",
          "recordedOn": "2025-09-26",
          "weightG": 76120,
          "waistMm": 810,
          "note": "",
          "source": "healthkit",
          "healthkitUuid": "sample-weight:sample-waist",
          "version": 2,
          "deletedAt": null,
          "updatedAt": "2025-09-26T08:00:00.000Z"
        }
        """.data(using: .utf8)!

        let change = try JSONDecoder().decode(APIClient.MeasurementChange.self, from: payload)

        XCTAssertEqual(change.source, "healthkit")
        XCTAssertEqual(change.healthkitUuid, "sample-weight:sample-waist")
        XCTAssertNil(change.deletedAt)
        XCTAssertEqual(change.weightG, 76_120)
        XCTAssertEqual(change.waistMM, 810)
    }

    func testMeasurementChangeAllowsManualRecordWithoutHealthKitUUID() throws {
        let payload = """
        {
          "id": "measurement-2",
          "recordedOn": "2025-09-27",
          "weightG": 76000,
          "waistMm": null,
          "note": "晨起",
          "source": "manual",
          "version": 3,
          "deletedAt": "2025-09-27T08:00:00.000Z",
          "updatedAt": "2025-09-27T08:00:00.000Z"
        }
        """.data(using: .utf8)!

        let change = try JSONDecoder().decode(APIClient.MeasurementChange.self, from: payload)

        XCTAssertEqual(change.source, "manual")
        XCTAssertNil(change.healthkitUuid)
        XCTAssertNotNil(change.deletedAt)
    }

    func testCreateMeasurementMapsConflictResponseToConflictError() {
        let body = #"{"detail":"记录已在其他设备更新"}"#.data(using: .utf8)!
        let client = APIClient(baseURL: URL(string: "https://measuretrail.example.com")!)

        let error = client.responseError(body, statusCode: 409, fallback: "记录尚未同步。")

        guard case let .conflict(message) = error else {
            return XCTFail("409 应映射为冲突错误，实际为 \(error)")
        }
        XCTAssertEqual(message, "记录已在其他设备更新")
    }
}
