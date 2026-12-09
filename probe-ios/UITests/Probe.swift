import XCTest

/// Drives the Flutter example on a simulator against Hesabe's sandbox and saves what
/// each screen shows. Scratch tooling: it lives on a probe branch only.
final class Probe: XCTestCase {
    /// Where the pictures go: a folder on the Mac, which a simulator can write to.
    static let folder: URL = {
        let environment = ProcessInfo.processInfo.environment
        let path = environment["SHOTS_DIR"]
            ?? (environment["SIMULATOR_HOST_HOME"] ?? NSTemporaryDirectory()) + "/hesabe-shots"
        let url = URL(fileURLWithPath: path, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        print("SHOT folder \(url.path)")
        return url
    }()

    override func setUp() {
        continueAfterFailure = true
    }

    @MainActor
    func test1KNET() {
        let demo = Demo("1-knet")
        demo.shot("home")
        demo.dump("home")
        guard demo.tap("KNET") else { return }
        demo.watchLoader()
        guard let web = demo.knetPage() else { return }
        let ordered = web.textFields.allElementsBoundByIndex.sorted { $0.frame.minY < $1.frame.minY }
        guard ordered.count == 3 else {
            XCTFail("the KNET page has \(ordered.count) fields")
            return
        }
        demo.type("8888880000000001", into: ordered[0], "card number")
        demo.type("0930", into: ordered[1], "expiry")
        demo.type("1234", into: ordered[2], "PIN")
        demo.dismissKeyboard()
        demo.shot("filled")
        web.buttons["Submit"].tap()
        let confirm = web.buttons["Confirm"]
        if confirm.waitForExistence(timeout: 40) {
            demo.pause(1)
            demo.shot("confirm")
            confirm.tap()
            demo.pause(1)
            demo.shot("after-confirm")
        } else {
            demo.shot("after-submit")
            demo.dump("after-submit")
        }
        _ = demo.result("paid", expecting: "Payment successful")
    }

    @MainActor
    func test2Card() {
        let demo = Demo("2-card")
        guard demo.tap("Card") else { return }
        demo.watchLoader()
        let web = demo.app.webViews.firstMatch
        guard web.textFields.firstMatch.waitForExistence(timeout: 90) else {
            XCTFail("the card form did not open")
            demo.shot("no-form")
            demo.dump("no-form")
            return
        }
        demo.pause(2)
        demo.shot("form")
        demo.dump("form")
        demo.type("Demo Customer", into: demo.field(in: web, "Cardholder name"), "name on card")
        demo.type("5123450000000008", into: demo.field(in: web, "Card number"), "card number")
        demo.type("01/39", into: demo.field(in: web, "Expiry"), "expiry")
        demo.type("100", into: web.secureTextFields.firstMatch, "security code")
        demo.dismissKeyboard()
        demo.shot("filled")
        let pay = web.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "pay")).firstMatch
        guard pay.waitForExistence(timeout: 10) else {
            XCTFail("no Pay button")
            demo.dump("no-pay-button")
            return
        }
        pay.tap()
        // The sandbox's 3-D Secure emulator asks for the result to return.
        let submit = web.buttons["Submit"]
        for _ in 0..<40 {
            if demo.any("Result").exists { break }
            if submit.exists {
                demo.pause(1)
                demo.shot("three-ds")
                demo.dump("three-ds")
                submit.tap()
                break
            }
            demo.pause(1.5)
        }
        _ = demo.result("paid", expecting: "Payment successful")
    }

    @MainActor
    func test3Cancel() {
        let demo = Demo("3-cancel")
        guard demo.tap("KNET") else { return }
        guard demo.knetPage() != nil else { return }
        // KNET's page has a Cancel button of its own inside the web view: the sheet's
        // comes first in the tree.
        let cancel = demo.app.buttons["Cancel"].firstMatch
        guard cancel.waitForExistence(timeout: 10) else {
            demo.fail("no Cancel in the sheet", "no-cancel")
            return
        }
        cancel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        demo.pause(1)
        demo.shot("after-cancel")
        _ = demo.result("canceled", expecting: "Canceled")
    }

    @MainActor
    func test4MethodList() {
        let demo = Demo("4-methods")
        guard demo.tap("Choose a method") else { return }
        let card = demo.any("Visa / Mastercard")
        guard card.waitForExistence(timeout: 60) else {
            XCTFail("the method list did not show")
            demo.shot("no-list")
            demo.dump("no-list")
            return
        }
        demo.pause(4)
        demo.shot("method-list")
        demo.dump("method-list")
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let web = demo.app.webViews.firstMatch
        if web.textFields.firstMatch.waitForExistence(timeout: 90) {
            demo.pause(2)
            demo.shot("card-form")
        } else {
            XCTFail("the card form did not open from the list")
            demo.shot("no-form")
            demo.dump("no-form")
        }
    }
}

/// The example app, launched fresh, and the handful of things every flow does to it.
@MainActor
final class Demo {
    let app = XCUIApplication(bundleIdentifier: "com.hesabe.hesabeExample")
    let name: String
    private var count = 0

    init(_ name: String) {
        self.name = name
        app.launch()
        XCTAssertTrue(any("Your order").waitForExistence(timeout: 120), "the home screen")
        // The logos are fetched after the screen appears.
        pause(6)
    }

    func pause(_ seconds: TimeInterval) {
        Thread.sleep(forTimeInterval: seconds)
    }

    /// Any element whose label is this text, or starts with it as its first line.
    /// Flutter's widgets reach the simulator as accessibility elements of several types.
    func any(_ label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(
            format: "label == %@ OR label BEGINSWITH %@", label, label + "\n")).firstMatch
    }

    func shot(_ label: String) {
        count += 1
        save(XCUIScreen.main.screenshot().pngRepresentation, "\(name)-\(count)-\(label).png")
    }

    /// Keeps a screenshot of the loader over the first page, when it can be caught.
    func watchLoader() {
        let loader = app.descendants(matching: .any).matching(NSPredicate(
            format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "Opening", "Connecting")).firstMatch
        if loader.waitForExistence(timeout: 20) { shot("loader") }
    }

    /// The accessibility tree, to see what a screen is made of when a tap misses.
    func dump(_ label: String) {
        save(Data(app.debugDescription.utf8), "\(name)-\(label).txt")
    }

    private func save(_ data: Data, _ file: String) {
        do {
            try data.write(to: Probe.folder.appendingPathComponent(file))
            print("SHOT saved \(file)")
        } catch {
            print("SHOT failed \(file): \(error)")
        }
    }

    /// Scrolls until the element is on screen, then taps its middle.
    @discardableResult
    func tap(_ title: String) -> Bool {
        let target = any(title)
        for _ in 0..<5 where !(target.exists && target.isHittable) {
            app.swipeUp()
            pause(1)
        }
        guard target.waitForExistence(timeout: 10) else {
            XCTFail("nothing to tap: \(title)")
            shot("missing-\(title)")
            dump("missing-\(title)")
            return false
        }
        target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        return true
    }

    /// KNET's page, once its three fields are there.
    func knetPage() -> XCUIElement? {
        let web = app.webViews.firstMatch
        let started = Date()
        guard web.textFields.firstMatch.waitForExistence(timeout: 150) else {
            fail("the KNET page did not open in 150 s", "no-page")
            return nil
        }
        print("SHOT timing: KNET page after \(Int(Date().timeIntervalSince(started))) s")
        pause(2)
        shot("page")
        dump("page")
        return web
    }

    /// Saves the screen and the tree, stops the app, then fails the test. The failure
    /// triage snapshots the app, and a stopped app answers at once.
    func fail(_ message: String, _ label: String) {
        print("SHOT FAIL \(name): \(message)")
        shot(label)
        dump(label)
        app.terminate()
        XCTFail(message)
    }

    func type(_ text: String, into field: XCUIElement, _ what: String) {
        guard field.waitForExistence(timeout: 60) else {
            XCTFail("no field: \(what)")
            return
        }
        // On a slow simulator the keys can arrive after the focus has moved on, so the
        // field is read back, and typed again when the digits are not all there.
        let wanted = text.filter(\.isNumber)
        for attempt in 1...4 {
            field.tap()
            _ = app.keyboards.firstMatch.waitForExistence(timeout: 20)
            pause(attempt == 1 ? 2 : 5)
            let before = (field.value as? String) ?? ""
            if !before.filter(\.isNumber).isEmpty {
                field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: before.count + 2))
                pause(1)
            }
            field.typeText(text)
            pause(3)
            let after = ((field.value as? String) ?? "").filter(\.isNumber)
            print("SHOT typing \(what): attempt \(attempt), \(after.count) of \(wanted.count) digits, match \(after == wanted)")
            if after == wanted, !wanted.isEmpty || !((field.value as? String) ?? "").isEmpty { return }
        }
        XCTFail("could not type: \(what)")
    }

    func field(in web: XCUIElement, _ label: String) -> XCUIElement {
        web.textFields.matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch
    }

    /// A web view's keyboard has a Done button above it, and the keyboard covers the
    /// page's own button until it is gone.
    func dismissKeyboard() {
        let done = app.toolbars.buttons["Done"]
        if done.exists {
            done.tap()
            pause(1)
        }
    }

    /// Waits for the result screen, checks its headline, then saves it from top to bottom.
    func result(_ label: String, expecting headline: String) -> Bool {
        guard any("Result").waitForExistence(timeout: 150) else {
            XCTFail("no result screen: \(label)")
            shot("\(label)-no-result")
            dump("\(label)-no-result")
            return false
        }
        // The server's own lookup arrives a moment after the screen.
        pause(8)
        shot("\(label)-result")
        dump("\(label)-result")
        let shown = app.descendants(matching: .any).matching(NSPredicate(
            format: "label BEGINSWITH %@", headline)).firstMatch.exists
        XCTAssertTrue(shown, "the result screen does not say \(headline)")
        print("SHOT result \(label): \(shown ? headline : "something else")")
        for _ in 0..<3 {
            app.swipeUp()
            pause(1)
            shot("\(label)-result-more")
        }
        dump("\(label)-result-lower")
        return shown
    }
}
