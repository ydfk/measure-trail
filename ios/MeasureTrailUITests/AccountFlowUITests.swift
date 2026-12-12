import XCTest

@MainActor
final class AccountFlowUITests: XCTestCase {
    private let endpoint = "http://127.0.0.1:21123"

    func testHomeDateSwitchingPrefillsAndHistoryOpensEditorDirectly() async throws {
        try await requireTestBackend()
        let token = try await testAccessToken()
        try await clearFixtureRecords(token: token)
        _ = try await fixtureRequest("PATCH", path: "/api/v1/profile", token: token, body: ["heightMm": 1750, "targetWeightG": 70000, "preferredUnit": "kg", "timezone": "Asia/Shanghai"])
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: .now)!
        try await seedRecord(date: yesterday, weightG: 75_000, waistMM: 800, note: "昨天的记录", token: token)
        try await seedRecord(date: .now, weightG: 80_000, waistMM: 850, note: "今天的记录", token: token)
        let app = launchAndLogin()
        let weight = app.staticTexts["dashboard-weight"]
        XCTAssertTrue(weight.waitForExistence(timeout: 10))
        XCTAssertEqual(weight.label, "80.0 kg")
        let action = app.buttons["dashboard-record"]
        XCTAssertTrue(action.isHittable)
        XCTAssertLessThan(action.frame.maxY, app.frame.height / 2)
        XCTAssertLessThanOrEqual(action.frame.height, 50)
        XCTAssertLessThan(weight.frame.minY, app.frame.height / 2)
        capture(app, name: "Compact native dashboard")
        action.tap()
        assertPrefill(app, weight: "80.0", waist: "85.0", note: "今天的记录")
        app.navigationBars.buttons["取消"].tap()
        selectDateAction("上一条记录", in: app)
        XCTAssertEqual(weight.label, "75.0 kg")
        XCTAssertTrue(app.staticTexts["dashboard-note"].label.contains("昨天的记录"))
        action.tap()
        assertPrefill(app, weight: "75.0", waist: "80.0", note: "昨天的记录")
        capture(app, name: "Selected historical record editor")
        app.navigationBars.buttons["取消"].tap()
        selectDateAction("下一条记录", in: app)
        XCTAssertEqual(weight.label, "80.0 kg")
        selectDateAction("上一条记录", in: app)
        selectDateAction("回到今天", in: app)
        XCTAssertEqual(weight.label, "80.0 kg")
        app.tabBars.buttons["历史"].tap()
        XCTAssertLessThan(app.navigationBars["历史"].frame.height, 64)
        capture(app, name: "Compact history")
        app.buttons["筛选与搜索"].tap()
        app.buttons["搜索记录"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("85.0")
        XCTAssertTrue(app.buttons["history-record-" + dateString(.now)].exists)
        XCTAssertFalse(app.buttons["history-record-" + dateString(yesterday)].exists)
        app.buttons["关闭"].tap()
        XCTAssertTrue(app.buttons["history-record-" + dateString(yesterday)].waitForExistence(timeout: 5))
        app.buttons["history-record-" + dateString(.now)].tap()
        assertPrefill(app, weight: "80.0", waist: "85.0", note: "今天的记录")
        XCTAssertFalse(app.navigationBars.buttons["编辑"].exists)
        app.navigationBars.buttons["取消"].tap()
        app.terminate()
        try await clearFixtureRecords(token: token)
    }

    func testProfileGoalAndBodyMetricsSurviveReopening() async throws {
        try await requireTestBackend()
        let token = try await testAccessToken()
        try await clearFixtureRecords(token: token)
        let app = launchAndLogin()
        app.tabBars.buttons["我的"].tap()
        capture(app, name: "Native settings")
        app.buttons["资料与目标"].tap()
        let height = app.textFields["profile-height"]
        XCTAssertTrue(height.waitForExistence(timeout: 5))
        let loaded = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: app.navigationBars.buttons["保存"])
        XCTAssertEqual(XCTWaiter.wait(for: [loaded], timeout: 8), .completed)
        capture(app, name: "Profile form")
        app.buttons["公斤（kg）"].tap()
        replace(height, with: "175")
        replace(app.textFields["profile-target-weight"], with: "70")
        app.navigationBars.buttons["保存"].tap()
        XCTAssertTrue(app.staticTexts["资料已保存。"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["资料与目标"].tap()
        let reloaded = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "175.0"), object: height)
        XCTAssertEqual(XCTWaiter.wait(for: [reloaded], timeout: 5), .completed)
        XCTAssertEqual(app.textFields["profile-target-weight"].value as? String, "70.0")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.tabBars.buttons["概览"].tap()
        let record = app.buttons["dashboard-record"]
        XCTAssertTrue(record.isHittable)
        record.tap()
        let weight = app.textFields["record-weight"]
        XCTAssertTrue(weight.waitForExistence(timeout: 5))
        replace(weight, with: "80")
        replace(app.textFields["record-waist"], with: "85")
        app.navigationBars.buttons["保存"].tap()
        XCTAssertTrue(app.staticTexts["dashboard-weight"].waitForExistence(timeout: 8))
        capture(app, name: "Dashboard latest record")
        app.swipeUp()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "BMI", "26.1")).firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "腰高比", "0.49")).firstMatch.exists)
        capture(app, name: "Dashboard body metrics")
        app.tabBars.buttons["趋势"].tap()
        XCTAssertLessThan(app.navigationBars["趋势"].frame.height, 64)
        XCTAssertTrue(app.buttons["trend-range"].exists)
        app.buttons["BMI"].tap()
        XCTAssertTrue(app.otherElements.matching(NSPredicate(format: "label CONTAINS %@", "BMI趋势图")).firstMatch.waitForExistence(timeout: 5))
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "BMI trend"
        attachment.lifetime = .keepAlways
        add(attachment)
        app.tabBars.buttons["历史"].tap()
        let row = app.buttons["history-record-" + dateString(.now)]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(app.textFields["record-weight"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.navigationBars.buttons["编辑"].exists)
        XCTAssertEqual(app.textFields["record-weight"].value as? String, "80.0")
        replace(app.textFields["record-weight"], with: "79")
        app.navigationBars.buttons["保存"].tap()
        let edited = app.buttons["history-record-" + dateString(.now)]
        let updated = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "79.0 kg"), object: edited)
        XCTAssertEqual(XCTWaiter.wait(for: [updated], timeout: 8), .completed)
        edited.swipeLeft()
        app.buttons["删除"].tap()
        XCTAssertTrue(app.staticTexts["还没有历史记录"].waitForExistence(timeout: 8))
        try await verifyCloudDeletion()
    }

    func testHistoryScrollPaginationAndDateFilters() async throws {
        try await requireTestBackend()
        let token = try await testAccessToken()
        try await clearFixtureRecords(token: token)
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let older = calendar.date(byAdding: .day, value: -64, to: today)!
        let previousYear = calendar.component(.year, from: today) - 1
        let previousYearDate = calendar.date(from: DateComponents(year: previousYear, month: 2, day: 15))!
        for offset in 0..<65 {
            try await seedRecord(date: calendar.date(byAdding: .day, value: -offset, to: today)!, weightG: 80_000, waistMM: 850, note: "分页记录", token: token)
        }
        try await seedRecord(date: previousYearDate, weightG: 75_000, waistMM: 800, note: "去年记录", token: token)
        let app = launchAndLogin()
        app.tabBars.buttons["历史"].tap()
        let oldestDailyRow = app.buttons["history-record-" + dateString(older)]
        let list = app.collectionViews.firstMatch
        for _ in 0..<35 {
            if oldestDailyRow.exists && oldestDailyRow.isHittable { break }
            list.swipeUp()
        }
        XCTAssertTrue(oldestDailyRow.isHittable, "滑动应能跨过 30、60 条分页，加载第 65 条记录")
        capture(app, name: "History scroll pagination")
        oldestDailyRow.tap()
        assertPrefill(app, weight: "80.0", waist: "85.0", note: "分页记录")
        app.navigationBars.buttons["取消"].tap()
        app.buttons["筛选与搜索"].tap()
        app.buttons["日期范围"].tap()
        app.segmentedControls["history-date-mode"].buttons["按年"].tap()
        app.buttons["history-year"].tap()
        app.buttons["\(previousYear) 年"].tap()
        capture(app, name: "History year filter")
        app.buttons["history-apply-dates"].tap()
        let previousYearRow = app.buttons["history-record-" + dateString(previousYearDate)]
        XCTAssertTrue(previousYearRow.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["history-record-" + dateString(today)].exists)
        app.buttons["history-active-dates"].tap()
        app.segmentedControls["history-date-mode"].buttons["按月"].tap()
        app.buttons["history-year"].tap()
        app.buttons["\(calendar.component(.year, from: today)) 年"].tap()
        capture(app, name: "History month filter")
        app.buttons["history-apply-dates"].tap()
        XCTAssertTrue(app.buttons["history-record-" + dateString(today)].waitForExistence(timeout: 5))
        XCTAssertFalse(previousYearRow.exists)
        let monthTitle = app.buttons["history-active-dates"].label
        app.buttons["history-active-dates"].tap()
        app.segmentedControls["history-date-mode"].buttons["自定义"].tap()
        XCTAssertTrue(app.datePickers["history-start-date"].exists)
        XCTAssertTrue(app.datePickers["history-end-date"].exists)
        capture(app, name: "History custom date range")
        app.navigationBars.buttons["取消"].tap()
        XCTAssertEqual(app.buttons["history-active-dates"].label, monthTitle, "取消不应应用草稿日期")
        app.buttons["history-active-dates"].tap()
        app.segmentedControls["history-date-mode"].buttons["自定义"].tap()
        app.buttons["history-apply-dates"].tap()
        XCTAssertTrue(app.buttons["history-record-" + dateString(today)].waitForExistence(timeout: 5))
        XCTAssertFalse(oldestDailyRow.exists)
        app.buttons["筛选与搜索"].tap()
        app.buttons["清除日期筛选"].tap()
        XCTAssertFalse(app.buttons["history-active-dates"].exists)
        app.terminate()
        try await clearFixtureRecords(token: token)
    }

    private func launchAndLogin() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestingResetOnboarding", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launchEnvironment["MEASURETRAIL_API_BASE_URL"] = endpoint
        app.launch()
        XCTAssertTrue(app.buttons["继续"].waitForExistence(timeout: 5))
        app.buttons["继续"].tap()
        let username = app.textFields["authentication-username"]
        XCTAssertTrue(username.waitForExistence(timeout: 5))
        capture(app, name: "Native sign in")
        username.tap()
        username.typeText("qa-user")
        let password = app.secureTextFields["authentication-password"]
        password.tap()
        password.typeText("qa-pass-123")
        app.buttons["authentication-submit"].tap()
        XCTAssertTrue(app.tabBars.buttons["我的"].waitForExistence(timeout: 10))
        // 重启验证 Keychain 会话恢复，同时结束系统保存密码的临时弹窗。
        app.terminate()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["我的"].waitForExistence(timeout: 10))
        return app
    }

    private func replace(_ field: XCUIElement, with value: String) {
        field.tap()
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.85)).tap()
        let previous = field.value as? String ?? ""
        if previous.first?.isNumber == true {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: previous.count))
        }
        field.typeText(value)
    }

    private func selectDateAction(_ title: String, in app: XCUIApplication) {
        app.buttons["dashboard-date"].tap()
        XCTAssertTrue(app.buttons[title].waitForExistence(timeout: 5))
        app.buttons[title].tap()
    }

    private func assertPrefill(_ app: XCUIApplication, weight: String, waist: String, note: String) {
        XCTAssertTrue(app.textFields["record-weight"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["record-weight"].value as? String, weight)
        XCTAssertEqual(app.textFields["record-waist"].value as? String, waist)
        let noteField = app.descendants(matching: .any).matching(identifier: "record-note").firstMatch
        XCTAssertEqual(noteField.value as? String, note)
    }

    private func testAccessToken() async throws -> String {
        var login = URLRequest(url: URL(string: endpoint + "/api/v1/auth/login")!)
        login.httpMethod = "POST"
        login.setValue("application/json", forHTTPHeaderField: "Content-Type")
        login.httpBody = Data(#"{"username":"qa-user","password":"qa-pass-123","deviceLabel":"UI test verification"}"#.utf8)
        let (credentials, response) = try await URLSession.shared.data(for: login)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        let session = try XCTUnwrap(JSONSerialization.jsonObject(with: credentials) as? [String: Any])
        return try XCTUnwrap(session["accessToken"] as? String)
    }

    private func fixtureRequest(_ method: String, path: String, token: String, body: [String: Any]? = nil) async throws -> Data {
        var request = URLRequest(url: URL(string: endpoint + path)!)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = try XCTUnwrap((response as? HTTPURLResponse)?.statusCode)
        guard (200...299).contains(status) else { throw NSError(domain: "MeasureTrailUITests.fixture", code: status) }
        return data
    }

    private func seedRecord(date: Date, weightG: Int, waistMM: Int, note: String, token: String) async throws {
        _ = try await fixtureRequest("PUT", path: "/api/v1/measurements/by-date/" + dateString(date), token: token, body: ["weightG": weightG, "waistMm": waistMM, "note": note, "clientMutationId": UUID().uuidString])
    }

    private func dateString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private func clearFixtureRecords(token: String) async throws {
        while true {
            let data = try await fixtureRequest("GET", path: "/api/v1/measurements?limit=100", token: token)
            let response = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            let records = (response["measurements"] as? [[String: Any]]) ?? []
            if records.isEmpty { return }
            for record in records {
                let id = try XCTUnwrap(record["id"] as? String)
                let version = try XCTUnwrap(record["version"] as? Int)
                _ = try await fixtureRequest("DELETE", path: "/api/v1/measurements/" + id, token: token, body: ["expectedVersion": version, "clientMutationId": UUID().uuidString])
            }
        }
    }

    private func capture(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func requireTestBackend() async throws {
        var request = URLRequest(url: URL(string: endpoint + "/api/health")!)
        request.timeoutInterval = 2
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        } catch {
            throw XCTSkip("需要在 21123 端口启动临时数据库的专用测试后端（qa-user）。")
        }
    }

    private func verifyCloudDeletion() async throws {
        let token = try await testAccessToken()
        var request = URLRequest(url: URL(string: endpoint + "/api/v1/measurements")!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        for _ in 0..<40 {
            let (data, _) = try await URLSession.shared.data(for: request)
            let response = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            if (response["measurements"] as? [[String: Any]])?.isEmpty == true { return }
            try await Task.sleep(for: .milliseconds(200))
        }
        XCTFail("本机删除必须同步到真实后端")
    }
}
