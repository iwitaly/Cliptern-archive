import AppKit
import Carbon
import XCTest

/// Run with the Debug app. Each launch gets an in-memory store, isolated
/// preferences and a named pasteboard shared only with this test case.
@MainActor
final class MaccyUITests: XCTestCase {
  private let app = XCUIApplication()
  private let board = NSPasteboard(name: .init("io.iwitaly.MaccyExtended.uitest.\(UUID().uuidString)"))
  private let timeout: TimeInterval = 5

  private var shelf: XCUIElement { app.buttons["Clipboard"] }
  private var search: XCUIElement { element("shelf-search") }

  override func setUp() async throws {
    try await super.setUp()
    continueAfterFailure = false
    app.launchArguments = ["enable-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launchEnvironment["MACCY_UI_PASTEBOARD"] = board.name.rawValue
    setShortcut("popup", keyCode: kVK_ANSI_V, modifiers: cmdKey | shiftKey)
    setShortcut("pin", keyCode: kVK_ANSI_P, modifiers: optionKey)
    setShortcut("delete", keyCode: kVK_Delete, modifiers: optionKey)
    app.launch()
    openShelf()
  }

  override func tearDown() async throws {
    app.terminate()
    board.releaseGlobally()
    try await super.tearDown()
  }

  func testMenuBarAndShortcutDismissal() {
    app.typeKey("v", modifierFlags: [.command, .shift])
    assertDismissed()
    openShelf()
    app.typeKey(.escape, modifierFlags: [])
    assertDismissed()
  }

  func testNewCopiesAppearFromLeftToRight() {
    addClip("kiwi", count: 1)
    addClip("melon", count: 2)
    XCTAssertLessThan(card(0).frame.midX, card(1).frame.midX)
    XCTAssertEqual(card(0).frame.midY, card(1).frame.midY, accuracy: 2)
    app.typeKey(.escape, modifierFlags: [])
    assertDismissed()
    openShelf()
    app.typeKey("c", modifierFlags: .command)
    assertDismissed()
    XCTAssertEqual(board.string(forType: .string), "melon")
  }

  func testSearchFiltersAndCopiesTheVisibleClip() {
    addClip("kiwi", count: 1)
    addClip("melon", count: 2)
    app.typeKey("f", modifierFlags: .command)
    XCTAssertTrue(search.waitForExistence(timeout: timeout))
    for character in "kiwi" { app.typeKey(String(character), modifierFlags: []) }
    XCTAssertTrue(card(1).waitForNonExistence(timeout: timeout))
    XCTAssertEqual(search.value as? String, "kiwi")
    XCTAssertTrue(card(0).exists)
    app.typeKey("c", modifierFlags: .command)
    assertDismissed()
    XCTAssertEqual(board.string(forType: .string), "kiwi")
  }

  func testSpaceOpensPreviewAndEscapeDismissesItBeforeShelf() {
    addClip("preview", count: 1)
    addClip("other", count: 2)
    app.typeKey(.downArrow, modifierFlags: .command)
    app.typeKey(.space, modifierFlags: [])
    app.typeKey(.escape, modifierFlags: [])
    XCTAssertTrue(shelf.exists)
    app.typeKey("c", modifierFlags: .command)
    assertDismissed()
    XCTAssertEqual(board.string(forType: .string), "preview")
  }

  func testArrowNavigationAndShiftSelection() {
    addClip("one", count: 1)
    addClip("two", count: 2)
    addClip("three", count: 3)
    app.typeKey(.upArrow, modifierFlags: .command)
    app.typeKey(.rightArrow, modifierFlags: [])
    app.typeKey(.rightArrow, modifierFlags: .shift)
    XCTAssertTrue(app.staticTexts["2 selected"].waitForExistence(timeout: timeout))
    app.typeKey("c", modifierFlags: .command)
    assertDismissed()
    XCTAssertEqual(board.string(forType: .string), "two\none")
  }

  func testReverseSelectionJoinsInSelectionOrder() {
    addClip("one", count: 1)
    addClip("two", count: 2)
    app.typeKey(.downArrow, modifierFlags: .command)
    app.typeKey(.leftArrow, modifierFlags: .shift)
    XCTAssertTrue(app.staticTexts["2 selected"].waitForExistence(timeout: timeout))
    app.typeKey(.return, modifierFlags: [])
    assertDismissed()
    XCTAssertEqual(board.string(forType: .string), "one\ntwo")
  }

  func testReturnPreservesRichText() throws {
    let rtf = try richTextFixture()
    app.typeKey(.return, modifierFlags: [])
    assertDismissed()
    XCTAssertEqual(board.data(forType: .rtf), rtf)
  }

  func testShiftReturnRemovesFormatting() throws {
    _ = try richTextFixture()
    app.typeKey(.return, modifierFlags: .shift)
    assertDismissed()
    XCTAssertEqual(board.string(forType: .string), "styled")
    XCTAssertNil(board.data(forType: .rtf))
  }

  func testPinFilterAndDelete() {
    addClip("keep", count: 1)
    addClip("other", count: 2)
    app.typeKey(.downArrow, modifierFlags: .command)
    app.typeKey("p", modifierFlags: .option)
    app.buttons["Pinned"].click()
    XCTAssertTrue(card(1).waitForNonExistence(timeout: timeout))
    XCTAssertTrue(card(0).exists)
    shelf.click()
    XCTAssertTrue(card(1).waitForExistence(timeout: timeout))
    app.typeKey(.rightArrow, modifierFlags: [])
    app.typeKey(.delete, modifierFlags: .option)
    XCTAssertTrue(card(1).waitForNonExistence(timeout: timeout))
    app.typeKey("c", modifierFlags: .command)
    assertDismissed()
    XCTAssertEqual(board.string(forType: .string), "keep")
  }

  func testShelfSettings() {
    app.typeKey(",", modifierFlags: .command)
    assertDismissed()
    let toolbar = app.toolbars.firstMatch
    XCTAssertTrue(toolbar.waitForExistence(timeout: timeout))
    func tab(_ title: String) -> XCUIElement {
      toolbar.descendants(matching: .any)
        .matching(NSPredicate(format: "label == %@ OR title == %@", title, title)).firstMatch
    }

    for title in ["General", "Appearance", "History", "Privacy"] {
      XCTAssertTrue(tab(title).waitForExistence(timeout: timeout), "Missing \(title) tab")
    }
    for title in ["Storage", "Ignore", "Advanced"] { XCTAssertFalse(tab(title).exists) }

    func assertSection(_ text: String) {
      // Settings can append a colon to the label on macOS.
      let predicate = NSPredicate(format: "label BEGINSWITH %@ OR value BEGINSWITH %@", text, text)
      XCTAssertTrue(app.staticTexts.matching(predicate).firstMatch.waitForExistence(timeout: timeout), text)
    }
    tab("General").click()
    assertSection("Paste format")
    tab("History").click()
    assertSection("Pinned clips")
    tab("Privacy").click()
    XCTAssertTrue(element("ignore-passwords").waitForExistence(timeout: timeout))
    tab("Appearance").click()
    assertSection("Theme")
    XCTAssertTrue(app.sliders["Card width"].exists)
    XCTAssertTrue(app.sliders["Panel height"].exists)
    for title in ["Popup at", "History layout", "Compact list", "Image height", "Preview delay"] {
      let obsolete = NSPredicate(format: "label BEGINSWITH[c] %@ OR title BEGINSWITH[c] %@", title, title)
      XCTAssertFalse(app.descendants(matching: .any).matching(obsolete).firstMatch.exists, title)
    }
  }

  private func element(_ identifier: String) -> XCUIElement {
    app.descendants(matching: .any).matching(identifier: identifier).firstMatch
  }

  private func card(_ index: Int) -> XCUIElement { element("shelf-item-\(index)") }

  private func openShelf() {
    let icon = app.statusItems.firstMatch
    XCTAssertTrue(icon.waitForExistence(timeout: timeout))
    icon.click()
    XCTAssertTrue(shelf.waitForExistence(timeout: timeout))
  }

  private func assertDismissed() {
    XCTAssertTrue(shelf.waitForNonExistence(timeout: timeout))
  }

  private func addClip(_ text: String, count: Int, rtf: Data? = nil) {
    let item = NSPasteboardItem()
    XCTAssertTrue(item.setString(text, forType: .string))
    if let rtf { XCTAssertTrue(item.setData(rtf, forType: .rtf)) }
    board.clearContents()
    XCTAssertTrue(board.writeObjects([item]))
    XCTAssertTrue(card(count - 1).waitForExistence(timeout: timeout))
  }

  private func richTextFixture() throws -> Data {
    let styled = NSAttributedString(string: "styled", attributes: [.font: NSFont.boldSystemFont(ofSize: 14)])
    let rtf = try XCTUnwrap(styled.rtf(from: NSRange(location: 0, length: styled.length), documentAttributes: [:]))
    addClip("styled", count: 1, rtf: rtf)
    // The board now holds plain text, so the expected result requires an actual copy.
    addClip("other", count: 2)
    app.typeKey(.downArrow, modifierFlags: .command)
    return rtf
  }

  // Override the app's shortcut preferences in the launch argument domain.
  private func setShortcut(_ name: String, keyCode: Int, modifiers: Int) {
    app.launchArguments.append(contentsOf: [
      "-KeyboardShortcuts_\(name)",
      #""{\"carbonKeyCode\":\#(keyCode),\"carbonModifiers\":\#(modifiers)}""#
    ])
  }
}
