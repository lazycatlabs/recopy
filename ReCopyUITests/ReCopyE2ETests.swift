import AppKit
import AVFoundation
import CoreImage
import CryptoKit
import XCTest

/// End-to-end tests: launch the real app (in its `-e2e` mode: a throwaway vault with sample entries, a private
/// clipboard and separate preferences) and use it as a person would. Each test saves screenshots of what it checks.
///
/// Run with `scripts/e2e.sh`, which also collects the screenshots into `e2e-output/` (ignored by git).
final class ReCopyE2ETests: XCTestCase {
    private var app: XCUIApplication!
    private let finder = XCUIApplication(bundleIdentifier: "com.apple.finder")
    private let timeout: TimeInterval = 10

    override func setUp() {
        continueAfterFailure = false
        // Connects the runner to the window server. Without it, the first element screenshot in a fresh runner
        // aborts in CoreGraphics (CGS_REQUIRE_INIT) when more than one display is attached.
        _ = NSScreen.screens
    }

    override func tearDown() {
        app?.terminate()
    }

    // MARK: Clipboard window

    func test01PanelHasNewLookAndAnyDayFilter() {
        launch(open: "panel:image")
        XCTAssertTrue(element("panel.search").waitForExistence(timeout: timeout))
        XCTAssertEqual(element("panel.dateFilter").title, "Any Day", "Date filter reads “Any Day”")
        XCTAssertEqual(element("panel.search").placeholderValue, "Search your clipboard")
        XCTAssertTrue(panel.staticTexts["Pinned"].exists)
        XCTAssertTrue(panel.staticTexts["Today"].exists)
        XCTAssertTrue(panel.staticTexts["1440 × 900"].exists, "Info table shows the image size")
        screenshot(panel, "01-panel-new-look")

        element("panel.dateFilter").click()
        XCTAssertTrue(app.menuItems["Any Day"].waitForExistence(timeout: timeout))
        screenshotAroundPanel("02-date-filter-any-day")
        app.typeKey(.escape, modifierFlags: [])
    }

    func test02ActionsMenuShowsKeyCaps() {
        launch(open: "panel:image")
        XCTAssertTrue(element("panel.search").waitForExistence(timeout: timeout))
        XCTAssertEqual(element("panel.actions").label, "Actions, ⌘, K", "Footer shows ⌘ K as separate key caps")
        panel.typeKey("k", modifierFlags: .command)
        XCTAssertTrue(element("panel.actionsMenu").waitForExistence(timeout: timeout))
        XCTAssertTrue(element("panel.actionsMenu").buttons["Annotate, ⌘, E"].exists, "Annotate shows its ⌘ E key caps")
        screenshot(panel, "03-actions-menu-key-caps")
    }

    func test03PanelDragsAndSnapsToScreenCenter() throws {
        launch(open: "panel", extra: ["-e2eGuides"])
        XCTAssertTrue(element("panel.search").waitForExistence(timeout: timeout))
        let start = panel.frame
        let screen = try XCTUnwrap(visibleFrame(containing: start))

        // Away from the center: the window follows the pointer.
        drag(by: CGVector(dx: -220, dy: 140))
        let moved = panel.frame
        XCTAssertEqual(moved.minX, start.minX - 220, accuracy: 2)
        XCTAssertEqual(moved.minY, start.minY + 140, accuracy: 2)

        // Close to the center: the window snaps onto both center lines.
        let target = CGPoint(x: screen.midX + 9, y: screen.midY - 7)
        drag(by: CGVector(dx: target.x - moved.midX, dy: target.y - moved.midY))
        let snapped = panel.frame
        XCTAssertEqual(snapped.midX, screen.midX, accuracy: 1)
        XCTAssertEqual(snapped.midY, screen.midY, accuracy: 1)
        screenshotAroundPanel("04-panel-snapped-to-center-with-guides")

        // The position is remembered the next time the window opens.
        app.terminate()
        launch(open: "panel", keepDefaults: true)
        XCTAssertTrue(element("panel.search").waitForExistence(timeout: timeout))
        XCTAssertEqual(panel.frame.midX, screen.midX, accuracy: 1)
        XCTAssertEqual(panel.frame.midY, screen.midY, accuracy: 1)
    }

    func test04ClosingPanelGivesFocusBack() {
        launch()
        finder.activate()
        XCTAssertTrue(finder.wait(for: .runningForeground, timeout: timeout))
        send("panel")
        XCTAssertTrue(element("panel.search").waitForExistence(timeout: timeout))
        panel.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(waitUntil { !self.element("panel.search").exists })
        XCTAssertTrue(finder.wait(for: .runningForeground, timeout: timeout), "The app the user was in is in front again")
    }

    // MARK: Settings

    func test05SettingsOpensFocused() {
        launch()
        finder.activate()
        XCTAssertTrue(finder.wait(for: .runningForeground, timeout: timeout))
        send("settings")
        XCTAssertTrue(app.windows["settings"].waitForExistence(timeout: timeout))
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: timeout), "Settings comes to the front")
        screenshot(app.windows["settings"], "06-settings-focused")
    }

    func test06ShortcutsCanBeChangedInSettings() {
        launch(open: "settings")
        let settings = app.windows["settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: timeout))
        openSettingsPage("shortcuts", in: settings)
        let actions = settings.buttons["settings.shortcut.actions"]
        reveal(actions, in: settings)
        XCTAssertEqual(actions.title.isEmpty ? actions.label : actions.title, "⌘K")
        XCTAssertTrue(settings.buttons["settings.shortcut.openHistory"].exists)
        screenshot(settings, "07-settings-shortcuts")

        actions.click()
        settings.typeKey("j", modifierFlags: .command)
        XCTAssertTrue(waitUntil { (actions.title.isEmpty ? actions.label : actions.title) == "⌘J" }, "Recorded ⌘J")
        screenshot(settings, "08-settings-shortcut-changed")

        send("panel:image")
        XCTAssertTrue(element("panel.search").waitForExistence(timeout: timeout))
        XCTAssertEqual(element("panel.actions").label, "Actions, ⌘, J", "Footer shows the new keys")
        panel.typeKey("j", modifierFlags: .command)
        XCTAssertTrue(element("panel.actionsMenu").waitForExistence(timeout: timeout), "⌘J opens Actions")
        screenshot(panel, "09-custom-shortcut-opens-actions")
    }

    // MARK: Annotate

    func test07AnnotateOpensFocused() {
        launch()
        finder.activate()
        XCTAssertTrue(finder.wait(for: .runningForeground, timeout: timeout))
        send("annotate")
        XCTAssertTrue(app.windows["annotate"].waitForExistence(timeout: timeout))
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: timeout), "The annotation editor comes to the front")
        screenshot(app.windows["annotate"], "10-annotate-focused")
    }

    func test08AnnotateAddsText() {
        launch(open: "annotate")
        let editor = app.windows["annotate"]
        XCTAssertTrue(editor.waitForExistence(timeout: timeout))
        let textTool = editor.radioButtons["Text"]
        XCTAssertTrue(textTool.waitForExistence(timeout: timeout))
        textTool.click()

        let canvas = element("annotate.canvas")
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.62)).click()
        let field = element("annotate.text")
        XCTAssertTrue(field.waitForExistence(timeout: timeout))
        app.typeText("Best quarter yet!")
        XCTAssertEqual(field.value as? String, "Best quarter yet!")
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(waitUntil { !field.exists }, "↩ keeps the text on the image")
        XCTAssertTrue(editor.exists, "↩ doesn't close the editor while typing")
        screenshot(editor, "11-annotate-text-added")

        editor.buttons["Save as New Entry"].click()
        let toast = app.descendants(matching: .any).matching(NSPredicate(format: "identifier IN {'panel.toast', 'toast'}")).firstMatch
        XCTAssertTrue(toast.waitForExistence(timeout: timeout), "The annotated copy is saved")
        screenshot(panel, "12-annotated-image-saved")
    }

    func test09AnnotateCopiesToClipboard() {
        let clipboard = NSPasteboard(name: NSPasteboard.Name("com.lazycatlabs.recopy.e2e"))
        clipboard.clearContents()
        launch(open: "annotate")
        let editor = app.windows["annotate"]
        XCTAssertTrue(editor.waitForExistence(timeout: timeout))
        editor.radioButtons["Rectangle"].click()
        let canvas = element("annotate.canvas")
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.05))
            .click(forDuration: 0.1, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)))
        screenshot(editor, "13-annotate-copy-button")

        element("annotate.copy").click()
        XCTAssertTrue(waitUntil { !editor.exists }, "Copying closes the editor")
        XCTAssertTrue(waitUntil { NSImage(pasteboard: clipboard) != nil }, "The edited image is on the clipboard")
        if let image = NSImage(pasteboard: clipboard) {
            let attachment = XCTAttachment(image: image)
            attachment.name = "14-copied-annotated-image"
            attachment.lifetime = .keepAlways
            add(attachment)
        }

        // The copy is kept in the history too, next to the sample image it was made from.
        send("panel")
        let imageRows = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'row' AND (label CONTAINS 'Image (' OR value CONTAINS 'Image (')"))
        XCTAssertTrue(waitUntil { imageRows.count == 2 }, "The annotated copy is a new entry in the history")
        screenshot(panel, "14a-copied-annotation-in-history")
    }

    func test09bAnnotateMovesAndResizesMarks() {
        launch(open: "annotate")
        let editor = app.windows["annotate"]
        XCTAssertTrue(editor.waitForExistence(timeout: timeout))
        let canvas = element("annotate.canvas")
        func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { canvas.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
        editor.radioButtons["Rectangle"].click()
        point(0.1, 0.1).click(forDuration: 0.1, thenDragTo: point(0.3, 0.3))

        editor.radioButtons["Select, move and resize"].click()
        // Pressing inside the rectangle selects it and drags it; then its bottom-right handle stretches it.
        point(0.2, 0.2).click(forDuration: 0.1, thenDragTo: point(0.5, 0.5))
        point(0.6, 0.6).click(forDuration: 0.1, thenDragTo: point(0.85, 0.8))
        XCTAssertTrue(editor.buttons["Undo"].isEnabled, "Moving and resizing can be undone")
        screenshot(editor, "14b-annotate-moved-resized")
    }

    // MARK: Quick paste, groups, Settings pages

    func test10HoldingCommandShowsQuickPasteKeys() {
        launch(open: "panel")
        XCTAssertTrue(element("panel.search").waitForExistence(timeout: timeout))
        XCTAssertFalse(element("row.quickKey").exists)
        // XCUITest's own modifier holding doesn't send the ⌘ key-down the app listens for, so it's sent through the app.
        send("command:down")
        XCTAssertTrue(element("row.quickKey").waitForExistence(timeout: timeout), "⌘ shows ⌘1…⌘9 on the rows")
        // Ten sample entries: the first nine get ⌘1…⌘9.
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "row.quickKey").count, 9)
        screenshot(panel, "15-hold-command-quick-paste-keys")
        send("command:up")
        XCTAssertTrue(waitUntil { !self.element("row.quickKey").exists }, "Releasing ⌘ hides them")
    }

    func test11GroupsFilterAndAssign() {
        launch(open: "panel")
        XCTAssertTrue(element("panel.search").waitForExistence(timeout: timeout))
        let rows = { self.panel.scrollViews.firstMatch.staticTexts.count }
        let all = rows()

        // Filter by the "Work" group: only its two entries are left.
        openMenu(element("panel.groupFilter"), showing: "Work").click()
        XCTAssertEqual(element("panel.groupFilter").title, "Work")
        XCTAssertTrue(waitUntil { rows() < all })
        XCTAssertTrue(panel.staticTexts["Work"].exists, "Entries show their group")
        screenshot(panel, "16-groups-filtered-by-work")

        // Back to all, then put the selected entry in "Design" from Actions (⌘K).
        openMenu(element("panel.groupFilter"), showing: "All Groups").click()
        panel.typeKey("k", modifierFlags: .command)
        XCTAssertTrue(element("panel.actionsGroup").waitForExistence(timeout: timeout))
        screenshot(panel, "17-groups-in-actions-menu")
        openMenu(element("panel.actionsGroup"), showing: "Design").click()
        XCTAssertTrue(waitUntil { self.panel.staticTexts["Design"].exists }, "The entry is now in Design")
        screenshot(panel, "18-entry-added-to-design")
    }

    func test12SettingsSidebarPagesAndSearch() {
        launch(open: "settings")
        let settings = app.windows["settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: timeout))
        XCTAssertTrue(element("settings.page.general").waitForExistence(timeout: timeout))
        screenshot(settings, "19-settings-general")

        openSettingsPage("appearance", in: settings)
        XCTAssertTrue(app.buttons["settings.centerWindow"].exists, "Window position can be reset")
        screenshot(settings, "20-settings-appearance")

        // With the toast setting on, a copy's toast shows on screen next to the pointer, not in the clipboard window.
        element("settings.toastAtPointer").click()
        send("panel:image")
        XCTAssertTrue(element("panel.search").waitForExistence(timeout: timeout))
        row(containing: "#FF8C3C").click()
        let pointer = row(containing: "#FF8C3C").frame
        send("toast")
        let toast = element("toast")
        XCTAssertTrue(toast.waitForExistence(timeout: timeout))
        XCTAssertFalse(element("panel.toast").exists)
        XCTAssertTrue(abs(toast.frame.minY - pointer.midY) < 60 && abs(toast.frame.minX - pointer.midX) < 60,
                      "\(toast.frame) is next to the pointer at \(pointer)")
        screenshot(toast, "20b-toast-at-pointer")
        send("hide")
        settings.click()

        openSettingsPage("groups", in: settings)
        XCTAssertEqual(settings.textFields.matching(identifier: "settings.groupName").count, 2)
        settings.buttons["settings.addGroup"].click()
        XCTAssertTrue(waitUntil { settings.textFields.matching(identifier: "settings.groupName").count == 3 }, "Add Group adds one")
        screenshot(settings, "21-settings-groups")

        // Searching for a setting opens the page it's on.
        let search = settings.searchFields.firstMatch
        search.click()
        search.typeText("sound")
        XCTAssertTrue(element("settings.page.pasting").waitForExistence(timeout: timeout), "“sound” finds Pasting")
        screenshot(settings, "22-settings-search")
    }

    func test13UpdatesAndChangelogInSettings() {
        launch(open: "settings")
        let settings = app.windows["settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: timeout))
        openSettingsPage("updates", in: settings)
        // E2E runs see a sample 9.9.0 release instead of the network.
        XCTAssertTrue(settings.buttons["settings.updateInstall"].waitForExistence(timeout: timeout), "A newer version can be installed")
        XCTAssertTrue(element("settings.release.9.9.0").exists, "The changelog lists the new version")
        XCTAssertTrue(element("settings.release.0.1.1").exists, "…and the installed one")
        screenshot(settings, "23-settings-updates-changelog")
    }

    func test14StorageAndDeletingEntriesByType() {
        launch(open: "settings")
        let settings = app.windows["settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: timeout))
        openSettingsPage("history", in: settings)

        let storage = element("settings.storageUsed")
        reveal(storage, in: settings)
        XCTAssertTrue(waitUntil { storage.value as? String != "Calculating…" && (storage.value as? String)?.contains("B") == true },
                      "Shows the space the history takes")

        // Only colours: the two sample colours match.
        let type = settings.popUpButtons["settings.cleanupType"]
        reveal(type, in: settings)
        openMenu(type, showing: "Color").click()
        let matches = element("settings.cleanupMatches")
        reveal(matches, in: settings)
        XCTAssertTrue(settings.staticTexts["2 entries match"].waitForExistence(timeout: timeout), "Two colours match")
        screenshot(settings, "24-settings-storage-and-delete")

        settings.buttons["settings.cleanupDelete"].click()
        // The confirmation's button, in the Settings window (the Touch Bar has one with the same name).
        let confirm = settings.buttons["Delete"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: timeout))
        confirm.click()
        XCTAssertTrue(settings.staticTexts["0 entries match"].waitForExistence(timeout: timeout), "The colours are gone")

        send("panel")
        XCTAssertTrue(element("panel.search").waitForExistence(timeout: timeout))
        XCTAssertFalse(panel.staticTexts["#FF8C3C"].exists, "Deleted entries leave the history")
    }

    func test14bPasteCountShowsTodayMonthAndAllTime() {
        launch(open: "settings")
        let settings = app.windows["settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: timeout))
        openSettingsPage("pasting", in: settings)

        // Seeded by E2EFixtures: two pastes today, one 40 days ago.
        let today = element("settings.pasteStats.today")
        reveal(today, in: settings)
        XCTAssertEqual(today.value as? String, "2", "Today counts today's pastes")
        XCTAssertEqual(element("settings.pasteStats.month").value as? String, "2", "This month leaves out last month's")
        XCTAssertEqual(element("settings.pasteStats.total").value as? String, "3", "All time counts every paste")
        // 3 pastes over 41 days.
        let average = "0.1 pastes a day on average since"
        let footer = settings.staticTexts.matching(NSPredicate(format: "value BEGINSWITH %@ OR label BEGINSWITH %@", average, average))
        XCTAssertTrue(footer.firstMatch.exists, "The footer shows the daily average since the first paste")
        screenshot(settings, "24b-settings-paste-count")

        send("recordPaste")
        XCTAssertTrue(waitUntil { today.value as? String == "3" }, "A new paste shows up at once")
        XCTAssertEqual(element("settings.pasteStats.total").value as? String, "4")
    }

    func test15SelectingSeveralEntriesPastesThemTogether() {
        launch(open: "panel")
        XCTAssertTrue(element("panel.search").waitForExistence(timeout: timeout))
        // Holding ⌘ shows the quick-paste keys, which renames the rows "row.quickKey".
        let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'row'"))
        rows.element(boundBy: 0).click()
        XCUIElement.perform(withKeyModifiers: .command) { rows.element(boundBy: 2).click() }
        XCTAssertTrue(waitUntil { self.element("panel.primary").label.contains("2 Entries") }, "⌘-click adds a second entry")
        screenshot(panel, "25-two-entries-selected")

        XCUIElement.perform(withKeyModifiers: .shift) { rows.element(boundBy: 4).click() }
        XCTAssertTrue(waitUntil { self.element("panel.primary").label.contains("4 Entries") }, "⇧-click selects the range")
        screenshot(panel, "26-range-selected")

        panel.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(waitUntil { !self.element("panel.primary").label.contains("Entries") }, "esc clears the selection")
    }

    func test16NotesAreSavedAndSearchable() {
        launch(open: "panel")
        XCTAssertTrue(element("panel.search").waitForExistence(timeout: timeout))
        let note = element("panel.note")
        XCTAssertTrue(note.waitForExistence(timeout: timeout))
        note.click()
        note.typeText("quarterly invoice")
        screenshot(panel, "27-note-added")

        // esc leaves the note for the search field.
        panel.typeKey(.escape, modifierFlags: [])
        panel.typeText("quarterly")
        let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'row'"))
        XCTAssertTrue(waitUntil { rows.count == 1 }, "Searching finds the entry by its note")
        screenshot(panel, "28-note-found-by-search")
        // The row's texts are combined into its accessibility value.
        XCTAssertTrue(waitUntil { (rows.firstMatch.value as? String)?.contains("quarterly invoice") == true },
                      "The row shows the matching note")
    }

    func test16bFilterShowsOnlyEntriesWithANote() {
        launch(open: "panel")
        XCTAssertTrue(element("panel.search").waitForExistence(timeout: timeout))
        let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'row'"))
        let hsl = row(containing: "hsl(211")
        XCTAssertTrue(hsl.waitForExistence(timeout: timeout))
        hsl.click()
        let note = element("panel.note")
        XCTAssertTrue(note.waitForExistence(timeout: timeout))
        note.click()
        note.typeText("brand blue")
        panel.typeKey(.escape, modifierFlags: [])

        let withNote = openMenu(element("panel.filter"), showing: "With a Note")
        screenshot(panel, "64-type-filter-with-a-note-option")
        withNote.click()
        XCTAssertTrue(waitUntil { rows.count == 1 }, "Only the noted entry: \(rows.count)")
        XCTAssertTrue(text(of: element("panel.filter")).contains("With a Note"))
        XCTAssertTrue(row(containing: "hsl(211").exists, "The noted entry is shown")
        screenshot(panel, "65-filtered-to-entries-with-a-note")
    }

    // MARK: Welcome

    func test17OnboardingShowsOnceBeforeVaultPicker() {
        launch(open: "welcome")
        let welcome = app.windows["welcome"]
        XCTAssertTrue(welcome.waitForExistence(timeout: timeout))
        XCTAssertTrue(element("onboarding.page.welcome").waitForExistence(timeout: timeout), "First launch shows the introduction")
        XCTAssertTrue(welcome.staticTexts["Welcome to ReCopy"].exists)
        XCTAssertTrue(element("onboarding.credit").exists, "The introduction credits Lazycatlabs")
        XCTAssertFalse(element("vault.choose").exists)
        screenshot(welcome, "29-onboarding-welcome")

        // The shortcut page lights its key caps when the shortcut is pressed.
        element("onboarding.next").click()
        XCTAssertTrue(element("onboarding.page.shortcut").waitForExistence(timeout: timeout))
        send("shortcut")
        XCTAssertTrue(element("onboarding.shortcutDone").waitForExistence(timeout: timeout), "Trying the shortcut is confirmed")
        screenshot(welcome, "30-onboarding-shortcut-tried")

        // → turns the page too.
        welcome.typeKey(.rightArrow, modifierFlags: [])
        XCTAssertTrue(element("onboarding.page.sync").waitForExistence(timeout: timeout), "→ goes to the next page")
        screenshot(welcome, "31-onboarding-sync")
        element("onboarding.next").click()
        XCTAssertTrue(element("onboarding.page.organize").waitForExistence(timeout: timeout))
        screenshot(welcome, "32-onboarding-organize")

        element("onboarding.start").click()
        XCTAssertTrue(element("vault.choose").waitForExistence(timeout: timeout), "Get Started leads to the folder picker")
        XCTAssertTrue(element("onboarding.credit").exists)
        screenshot(welcome, "33-onboarding-vault-picker")

        // Seen once: the next welcome window goes straight to the folder picker.
        app.terminate()
        launch(open: "welcome", keepDefaults: true)
        XCTAssertTrue(element("vault.choose").waitForExistence(timeout: timeout))
        XCTAssertFalse(element("onboarding.page.welcome").exists, "The introduction isn't shown again")
    }

    func test18AboutShowsTheLicense() {
        launch(open: "settings")
        let settings = app.windows["settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: timeout))
        openSettingsPage("about", in: settings)
        XCTAssertTrue(element("settings.license").waitForExistence(timeout: timeout), "About links to the GPL-3.0 license")
        XCTAssertTrue(element("settings.sponsor").exists, "About links to GitHub Sponsors")
        XCTAssertTrue(element("settings.sponsor.saweria").exists, "About lists every sponsor platform")
        screenshot(settings, "34-settings-about-license")
    }

    func test19AnnotateShapesSizeAndBlur() {
        launch(open: "annotate")
        let editor = app.windows["annotate"]
        XCTAssertTrue(editor.waitForExistence(timeout: timeout))
        let canvas = element("annotate.canvas")
        XCTAssertTrue(canvas.waitForExistence(timeout: timeout))
        var marks = 0
        func drag(from start: CGVector, to end: CGVector) {
            canvas.coordinate(withNormalizedOffset: start)
                .click(forDuration: 0.2, thenDragTo: canvas.coordinate(withNormalizedOffset: end))
            marks += 1
            XCTAssertTrue(editor.buttons["Undo"].isEnabled, "Mark \(marks) is drawn")
        }

        editor.radioButtons["Blur"].click()
        element("annotate.size").coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)).click()
        drag(from: CGVector(dx: 0.05, dy: 0.05), to: CGVector(dx: 0.45, dy: 0.3))

        editor.radioButtons["Circle"].click()
        XCTAssertTrue(editor.radioButtons["Fill"].waitForExistence(timeout: timeout), "Shapes can be filled")
        editor.radioButtons["Fill"].click()
        drag(from: CGVector(dx: 0.55, dy: 0.1), to: CGVector(dx: 0.75, dy: 0.35))

        editor.radioButtons["Border"].click()
        element("annotate.size").coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).click()
        editor.radioButtons["Triangle"].click()
        drag(from: CGVector(dx: 0.6, dy: 0.5), to: CGVector(dx: 0.9, dy: 0.9))

        editor.radioButtons["Pen"].click()
        XCTAssertFalse(editor.radioButtons["Fill"].exists, "Fill is only offered for shapes")
        screenshot(editor, "35-annotate-shapes-size-blur")
    }

    // MARK: Paste Special

    func test20PasteSpecialShortcutOpensLatestImageAtPointer() throws {
        let point = parkPointer()
        let png = try Data(contentsOf: samplePNG())
        copyInApp { $0.setData(png, forType: .png) }
        send("pasteSpecial")

        let special = element("pasteSpecialPanel")
        XCTAssertTrue(special.waitForExistence(timeout: timeout), "The shortcut opens Paste Special for the copied image")
        XCTAssertFalse(element("panel.search").exists, "Without opening the clipboard window")
        XCTAssertEqual(special.frame.minX, point.x, accuracy: 2, "Opens at the pointer")
        XCTAssertEqual(special.frame.minY, point.y, accuracy: 2, "Opens at the pointer")
        XCTAssertTrue(element("pasteSpecial.paste").exists, "Paste is always offered")
        screenshot(special, "36-paste-special-at-pointer")

        // HEIC at half size: the 800 × 500 image becomes 400 × 250.
        pick("HEIC", in: special)
        pick("50%", in: special)
        XCTAssertTrue(waitUntil { self.text(of: self.element("pasteSpecial.summary")).contains("400×250") }, "The preview shows the new size")
        screenshot(special, "37-paste-special-heic-half-size")

        app.typeKey(.return, modifierFlags: .command)
        XCTAssertTrue(waitUntil { !special.exists }, "⌘↩ copies and closes")
        XCTAssertTrue(waitUntil { self.copiedFiles().first?.pathExtension == "heic" }, "A HEIC file is on the clipboard")
        let image = try XCTUnwrap(copiedFiles().first.flatMap(NSImage.init(contentsOf:)))
        XCTAssertEqual(image.representations.first?.pixelsWide, 400)
        let attachment = XCTAttachment(image: image)
        attachment.name = "38-paste-special-copied-heic"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func test20bPasteSpecialConvertsACopiedImageFileToSVGAndPDF() {
        _ = parkPointer()
        send("copy:imageFile")
        // Recorded on the app's next clipboard check.
        RunLoop.current.run(until: .now.addingTimeInterval(1.5))
        for format in ["SVG", "PDF"] {
            send("pasteSpecial")
            let special = element("pasteSpecialPanel")
            XCTAssertTrue(special.waitForExistence(timeout: timeout), "The shortcut opens Paste Special for the copied file")
            pick(format, in: special)
            XCTAssertFalse(element("pasteSpecial.quality").isEnabled, "\(format) has no quality setting")
            XCTAssertTrue(waitUntil { self.text(of: self.element("pasteSpecial.summary")).contains("1440×900") },
                          "Preview: \(text(of: element("pasteSpecial.summary")))")
            screenshot(special, "40-paste-special-file-to-\(format.lowercased())")
            app.typeKey(.return, modifierFlags: .command)
            XCTAssertTrue(waitUntil { !special.exists })
            XCTAssertTrue(waitUntil { self.copiedFiles().first?.pathExtension == format.lowercased() }, "A \(format) file is on the clipboard")
            XCTAssertEqual(copiedFiles().first?.deletingPathExtension().lastPathComponent, "Sample", "Named after the copied file")
        }
    }

    func test20cPasteSpecialSaysWhenTheLatestCopyIsNotAnImage() {
        // The sample history's latest entry is a link.
        launch()
        send("pasteSpecial")
        let toast = element("toast")
        XCTAssertTrue(toast.waitForExistence(timeout: timeout), "A toast explains why nothing opened")
        XCTAssertTrue(text(of: toast).contains("isn’t an image") || toast.staticTexts["The last copy isn’t an image"].exists)
        XCTAssertFalse(element("pasteSpecialPanel").exists)
        screenshot(toast, "41-paste-special-not-an-image")
    }

    func test20hPasteSpecialFormatsCopiedJSON() {
        _ = parkPointer()
        copyInApp { $0.setString(#"{"name":"ReCopy","tags":["clipboard","mac"]}"#, forType: .string) }
        send("pasteSpecial")

        let special = element("pasteSpecialPanel")
        XCTAssertTrue(special.waitForExistence(timeout: timeout), "The shortcut opens Paste Special for copied text")
        XCTAssertTrue(waitUntil { self.text(of: self.element("pasteSpecial.detected")).contains("JSON") }, "Detected as JSON")
        screenshot(special, "44-paste-special-json")

        pick("Code Block", in: special)
        screenshot(special, "45-paste-special-json-code-block")
        app.typeKey(.return, modifierFlags: .command)
        XCTAssertTrue(waitUntil { !special.exists }, "⌘↩ copies and closes")
        let expected = "```json\n{\n  \"name\": \"ReCopy\",\n  \"tags\": [\n    \"clipboard\",\n    \"mac\"\n  ]\n}\n```"
        XCTAssertTrue(waitUntil { self.clipboard.string(forType: .string) == expected },
                      "Indented JSON in a code fence: \(clipboard.string(forType: .string) ?? "nothing")")
    }

    func test20iPasteSpecialShrinksACopiedVideo() throws {
        _ = parkPointer()
        send("copy:videoFile")
        // Made by the app, then recorded on its next clipboard check.
        RunLoop.current.run(until: .now.addingTimeInterval(4))
        send("pasteSpecial")

        let special = element("pasteSpecialPanel")
        XCTAssertTrue(special.waitForExistence(timeout: timeout), "The shortcut opens Paste Special for the copied video")
        XCTAssertTrue(text(of: element("pasteSpecial.original")).contains("1280×720"), text(of: element("pasteSpecial.original")))
        XCTAssertTrue(element("pasteSpecial.option.avc720").exists)
        XCTAssertFalse(element("pasteSpecial.option.avc1080").exists, "No preset scales the 720p video up")
        let smallest = element("pasteSpecial.option.avc480")
        XCTAssertTrue(waitUntil { self.text(of: smallest).contains("≈") }, "Estimated before picking: \(text(of: smallest))")
        screenshot(special, "48-paste-special-video-estimates")

        smallest.click()
        pick("MOV", in: special)
        let removeAudio = element("pasteSpecial.removeAudio")
        XCTAssertTrue(removeAudio.isEnabled, "The video has sound to remove")
        removeAudio.click()
        screenshot(special, "49-paste-special-video-480p-mov-no-audio")

        app.typeKey(.return, modifierFlags: .command)
        XCTAssertTrue(waitUntil { !special.exists }, "⌘↩ exports, copies and closes")
        let file = try XCTUnwrap(copiedFiles().first)
        XCTAssertEqual(file.lastPathComponent, "Sample.mov", "Named after the copied file, in the chosen type")
        let video = try result {
            let asset = AVURLAsset(url: file)
            let track = try await asset.loadTracks(withMediaType: .video).first
            let size = try await track?.load(.naturalSize) ?? .zero
            return (size, try await asset.loadTracks(withMediaType: .audio).count)
        }
        XCTAssertEqual(video.0, CGSize(width: 640, height: 360), "Scaled down to 480p")
        XCTAssertEqual(video.1, 0, "Without its sound")

        send("panel")
        XCTAssertTrue(element("panel.search").waitForExistence(timeout: timeout))
        RunLoop.current.run(until: .now.addingTimeInterval(1))
        screenshot(panel, "50-video-icon-in-list")
    }

    func test20jPasteSpecialConvertsACopiedAudioFile() throws {
        _ = parkPointer()
        send("copy:audioFile")
        RunLoop.current.run(until: .now.addingTimeInterval(3))
        send("pasteSpecial")

        let special = element("pasteSpecialPanel")
        XCTAssertTrue(special.waitForExistence(timeout: timeout), "The shortcut opens Paste Special for the copied audio file")
        XCTAssertTrue(text(of: element("pasteSpecial.original")).contains("0:03"), text(of: element("pasteSpecial.original")))
        XCTAssertFalse(element("pasteSpecial.container").exists, "No video file types for audio")
        XCTAssertFalse(element("pasteSpecial.removeAudio").exists)
        let aac = element("pasteSpecial.option.aac64")
        XCTAssertTrue(waitUntil { self.text(of: aac).contains("≈") }, "Estimated before picking: \(text(of: aac))")
        screenshot(special, "51-paste-special-audio-estimates")

        aac.click()
        app.typeKey(.return, modifierFlags: .command)
        XCTAssertTrue(waitUntil { !special.exists }, "⌘↩ converts, copies and closes")
        let file = try XCTUnwrap(copiedFiles().first)
        XCTAssertEqual(file.lastPathComponent, "Sample.m4a")
        let audio = try AVAudioFile(forReading: file)
        XCTAssertEqual(Double(audio.length) / audio.fileFormat.sampleRate, 3, accuracy: 0.1)

        send("panel")
        XCTAssertTrue(element("panel.search").waitForExistence(timeout: timeout))
        screenshot(panel, "52-audio-icon-in-list")
    }

    func test20fCodeFilterMarksCodeAndOpensTextPasteSpecial() {
        launch(open: "panel")
        XCTAssertTrue(element("panel.search").waitForExistence(timeout: timeout))
        let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'row'"))
        let codeRows = app.descendants(matching: .any).matching(identifier: "row.code")
        XCTAssertTrue(waitUntil { codeRows.count == 3 }, "The brew command, the Swift snippet and the JSON are marked as code")
        screenshot(panel, "46-code-badges-in-list")

        // Code: the pinned brew command, the Swift snippet and the JSON, but not the other text.
        openMenu(element("panel.filter"), showing: "Code").click()
        XCTAssertTrue(waitUntil { rows.count == 3 }, "Only code entries: \(rows.count)")
        XCTAssertTrue(text(of: element("panel.filter")).contains("Code"))
        screenshot(panel, "47-code-filter")

        // ⌥↩ on code opens the text dialog, with the same shortcut as for images.
        // The pinned brew command is selected; the Swift snippet is next.
        panel.typeKey(.downArrow, modifierFlags: [])
        app.typeKey(.return, modifierFlags: .option)
        let special = element("pasteSpecialPanel")
        XCTAssertTrue(special.waitForExistence(timeout: timeout), "⌥↩ opens Paste Special for the selected code")
        screenshot(special, "48-paste-special-swift-code-block")
        XCTAssertTrue(waitUntil { self.text(of: self.element("pasteSpecial.detected")).contains("Swift") },
                      "Detected as Swift: \(text(of: element("pasteSpecial.detected")))")
        XCTAssertFalse(element("pasteSpecial.format").exists, "The text dialog, not the image one")

        app.typeKey(.return, modifierFlags: .command)
        XCTAssertTrue(waitUntil { !special.exists }, "⌘↩ copies and closes")
        XCTAssertTrue(waitUntil { self.clipboard.string(forType: .string)?.hasPrefix("```swift\nstruct ContentView") == true },
                      "A Swift code block: \(clipboard.string(forType: .string) ?? "nothing")")
    }

    func test20gPasteSpecialRefusesSeveralEntriesOfMixedKinds() {
        launch(open: "panel")
        XCTAssertTrue(element("panel.search").waitForExistence(timeout: timeout))
        row(containing: "Image (").click()
        XCUIElement.perform(withKeyModifiers: .command) {
            self.row(containing: "ContentView").click()
        }
        XCTAssertTrue(waitUntil { self.element("panel.primary").label.contains("2 Entries") })
        app.typeKey(.return, modifierFlags: .option)

        let toast = element("panel.toast")
        XCTAssertTrue(toast.waitForExistence(timeout: timeout), "A toast explains why nothing opened")
        XCTAssertTrue(waitUntil { self.text(of: toast).contains("several images") || toast.staticTexts.count > 0 })
        XCTAssertFalse(element("pasteSpecialPanel").exists, "No dialog for an image and a text together")
        screenshot(panel, "49-paste-special-mixed-selection")
    }

    func test20iCodeBlockLanguageCanBeSearched() {
        _ = parkPointer()
        copyInApp { $0.setString("puts 'Hello, ReCopy'", forType: .string) }
        send("pasteSpecial")

        let special = element("pasteSpecialPanel")
        XCTAssertTrue(special.waitForExistence(timeout: timeout))
        XCTAssertTrue(waitUntil { self.text(of: self.element("pasteSpecial.detected")) == "Plain text" }, "No language detected")
        pick("Code Block", in: special)
        let language = element("pasteSpecial.language")
        XCTAssertEqual(text(of: language), "None", "No language until one is picked")
        language.click()
        let options = app.descendants(matching: .any).matching(identifier: "pasteSpecial.languageOption")
        XCTAssertTrue(waitUntil { options.count > 1 }, "Clicking the field lists the languages")
        special.typeText("rub")
        XCTAssertTrue(waitUntil { options.count == 1 }, "Only Ruby matches: \(options.count), field: \(text(of: language))")
        screenshot(special, "50-paste-special-language-search")

        special.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(waitUntil { self.text(of: self.element("pasteSpecial.language")).contains("Ruby") }, "↩ picks Ruby")
        XCTAssertTrue(special.exists, "↩ in the search picks a language instead of pasting")
        screenshot(special, "51-paste-special-ruby-code-block")

        app.typeKey(.return, modifierFlags: .command)
        XCTAssertTrue(waitUntil { !special.exists }, "⌘↩ copies and closes")
        XCTAssertTrue(waitUntil { self.clipboard.string(forType: .string) == "```ruby\nputs 'Hello, ReCopy'\n```" },
                      "A Ruby code block: \(clipboard.string(forType: .string) ?? "nothing")")
    }

    func test20jCopyButtonCopiesTheCodeBlock() {
        _ = parkPointer()
        copyInApp { $0.setString("targets:\n  $default:\n    builders:\n      enabled: true", forType: .string) }
        send("pasteSpecial")
        let special = element("pasteSpecialPanel")
        XCTAssertTrue(special.waitForExistence(timeout: timeout))
        pick("Code Block", in: special)
        element("pasteSpecial.language").click()
        special.typeText("yaml")
        special.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(waitUntil { self.text(of: self.element("pasteSpecial.language")).contains("YAML") })

        element("pasteSpecial.copy").click()
        XCTAssertTrue(waitUntil { !special.exists }, "Copy closes")
        let expected = "```yaml\ntargets:\n  $default:\n    builders:\n      enabled: true\n```"
        XCTAssertTrue(waitUntil { self.clipboard.string(forType: .string) == expected },
                      "The code block is copied: \(clipboard.string(forType: .string) ?? "nothing")")

        // It's in the history too, as the latest entry, tagged YAML.
        send("panel")
        XCTAssertTrue(element("panel.search").waitForExistence(timeout: timeout))
        XCTAssertTrue(row(containing: "```yaml").waitForExistence(timeout: timeout), "The code block is a new entry")
        XCTAssertTrue(text(of: row(containing: "```yaml")).contains("YAML"),
                      "Its badge names the block's own language: \(text(of: row(containing: "```yaml")))")
        screenshot(panel, "52-paste-special-result-in-history")

        // Paste Special on that code block again: another language replaces the tag instead of wrapping it again.
        send("pasteSpecial")
        XCTAssertTrue(special.waitForExistence(timeout: timeout))
        XCTAssertTrue(waitUntil { self.text(of: self.element("pasteSpecial.language")).contains("YAML") }, "It keeps its language")
        element("pasteSpecial.language").click()
        special.typeText("c#")
        special.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(waitUntil { self.text(of: self.element("pasteSpecial.language")).contains("C#") })
        screenshot(special, "53-paste-special-code-block-language-replaced")
        element("pasteSpecial.copy").click()
        XCTAssertTrue(waitUntil { !special.exists })
        let replaced = "```csharp\ntargets:\n  $default:\n    builders:\n      enabled: true\n```"
        XCTAssertTrue(waitUntil { self.clipboard.string(forType: .string) == replaced },
                      "One block, tagged C#: \(clipboard.string(forType: .string) ?? "nothing")")
    }

    func test20dPasteSpecialOpensForTheSelectedEntry() {
        launch(open: "panel:image")
        XCTAssertTrue(element("panel.search").waitForExistence(timeout: timeout))
        // A pointer action first: an app-wide key press before any sets off an assertion inside XCTest.
        let pointer = panel.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3))
        pointer.hover()
        let point = pointer.screenPoint
        app.typeKey(.return, modifierFlags: .option)

        let special = element("pasteSpecialPanel")
        XCTAssertTrue(special.waitForExistence(timeout: timeout), "⌥↩ opens Paste Special for the selected image")
        XCTAssertEqual(special.frame.minX, point.x, accuracy: 2, "Opens at the pointer")
        XCTAssertTrue(waitUntil { self.text(of: self.element("pasteSpecial.summary")).contains("1440×900") },
                      "It's the selected sample image, not the latest copy")
        screenshot(special, "42-paste-special-selected-entry")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(waitUntil { !special.exists }, "esc closes it")
    }

    func test20eSeveralSelectedImagesAreConvertedTogether() throws {
        launch()
        let png = try Data(contentsOf: samplePNG())
        copyInApp { $0.setData(png, forType: .png) }
        send("panel")
        XCTAssertTrue(element("panel.search").waitForExistence(timeout: timeout))
        // Only images: the sample chart and the one just copied.
        openMenu(element("panel.filter"), showing: "Image").click()
        let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'row'"))
        XCTAssertTrue(waitUntil { rows.count == 2 })
        rows.element(boundBy: 0).click()
        XCUIElement.perform(withKeyModifiers: .command) { rows.element(boundBy: 1).click() }
        XCTAssertTrue(waitUntil { self.element("panel.primary").label.contains("2 Entries") })
        app.typeKey(.return, modifierFlags: .option)

        let special = element("pasteSpecialPanel")
        XCTAssertTrue(special.waitForExistence(timeout: timeout), "⌥↩ opens Paste Special for both")
        pick("PNG", in: special)
        XCTAssertTrue(waitUntil { self.text(of: self.element("pasteSpecial.summary")).contains("2 images") }, "The preview totals both")
        screenshot(special, "43-paste-special-two-images")
        app.typeKey(.return, modifierFlags: .command)
        XCTAssertTrue(waitUntil { self.copiedFiles().count == 2 }, "Both converted files are on the clipboard")
        XCTAssertEqual(Set(copiedFiles().map(\.lastPathComponent)), ["Image.png", "Image 2.png"])
    }

    func test21PasteSpecialShortcutsCanBeChanged() {
        launch(open: "settings")
        let settings = app.windows["settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: timeout))
        openSettingsPage("shortcuts", in: settings)
        let latest = settings.buttons["settings.shortcut.pasteSpecialLatest"]
        let selected = settings.buttons["settings.shortcut.pasteSpecial"]
        reveal(selected, in: settings)
        XCTAssertEqual(text(of: latest), "⌃⌘V", "Paste Special of the latest copy defaults to ⌃⌘V")
        XCTAssertEqual(text(of: selected), "⌥↩", "Paste Special of the selected entry defaults to ⌥↩")
        latest.click()
        settings.typeKey("v", modifierFlags: [.command, .option])
        XCTAssertTrue(waitUntil { self.text(of: latest) == "⌥⌘V" }, "Recorded ⌥⌘V")
        screenshot(settings, "39-settings-paste-special-shortcuts")
    }

    // MARK: Helpers

    private func openSettingsPage(_ page: String, in settings: XCUIElement) {
        let item = settings.descendants(matching: .any)["settings.nav.\(page)"].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: timeout))
        item.click()
        XCTAssertTrue(element("settings.page.\(page)").waitForExistence(timeout: timeout))
    }

    private var panel: XCUIElement { app.dialogs["clipboardPanel"] }

    /// The list entry whose text contains this.
    private func row(containing text: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'row' AND (label CONTAINS %@ OR value CONTAINS %@)", text, text))
            .firstMatch
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func launch(open: String? = nil, extra: [String] = [], keepDefaults: Bool = false) {
        app = XCUIApplication()
        app.launchArguments = ["-e2e", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
            + (open.map { ["-e2eOpen", $0] } ?? []) + (keepDefaults ? ["-e2eKeepDefaults"] : []) + extra
        app.launch()
    }

    /// Sends a command to the running app (see `E2EFixtures`), without bringing it to the front.
    private func send(_ command: String) {
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name("com.lazycatlabs.recopy.e2e"), object: command, userInfo: nil, deliverImmediately: true)
    }

    /// Drags the window by its bottom bar.
    private func drag(by offset: CGVector) {
        let handle = panel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98))
        handle.click(forDuration: 0.2, thenDragTo: handle.withOffset(offset))
    }

    /// The visible area of the screen holding `frame`, in the same top-left coordinates XCUITest uses.
    private func visibleFrame(containing frame: CGRect) -> CGRect? {
        guard let primary = NSScreen.screens.first?.frame else { return nil }
        return NSScreen.screens.map { screen in
            let visible = screen.visibleFrame
            return CGRect(x: visible.minX, y: primary.maxY - visible.maxY, width: visible.width, height: visible.height)
        }
        .first { $0.contains(CGPoint(x: frame.midX, y: frame.midY)) }
    }

    /// Scrolls the window's list in small steps until the element is inside it. Big steps get accelerated by macOS
    /// and overshoot.
    private func reveal(_ element: XCUIElement, in window: XCUIElement) {
        // The page, not the sidebar.
        let list = window.scrollViews.matching(NSPredicate(format: "identifier BEGINSWITH 'settings.page.'")).firstMatch
        let visible = list.frame.insetBy(dx: 0, dy: 40)
        for _ in 0..<80 where !visible.contains(element.frame) {
            list.scroll(byDeltaX: 0, deltaY: element.frame.midY > visible.midY ? -8 : 8)
        }
        XCTAssertTrue(window.frame.contains(element.frame), "Scrolled into view")
    }

    /// The app's private clipboard in E2E runs.
    private var clipboard: NSPasteboard { NSPasteboard(name: NSPasteboard.Name("com.lazycatlabs.recopy.e2e")) }

    private func copiedFiles() -> [URL] {
        clipboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    /// Copies something as another app would, then waits for ReCopy to record it (it checks every half second).
    private func copyInApp(_ write: (NSPasteboard) -> Void) {
        clipboard.clearContents()
        write(clipboard)
        RunLoop.current.run(until: .now.addingTimeInterval(1.5))
    }

    /// Opens the clipboard window, rests the pointer on it and closes it again, so Paste Special has a known pointer
    /// position. Also a pointer action before any app-wide key press, which otherwise trips an assertion in XCTest.
    private func parkPointer() -> CGPoint {
        launch(open: "panel")
        XCTAssertTrue(element("panel.search").waitForExistence(timeout: timeout))
        let pointer = panel.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3))
        pointer.hover()
        let point = pointer.screenPoint
        send("hide")
        XCTAssertTrue(waitUntil { !self.element("panel.search").exists })
        return point
    }

    /// An 800 × 500 PNG file named Sample.png.
    private func samplePNG() throws -> URL {
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 800, pixelsHigh: 500, bitsPerSample: 8,
                                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                                 bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.systemOrange.setFill()
        NSRect(x: 0, y: 0, width: 800, height: 500).fill()
        NSColor.systemIndigo.setFill()
        NSBezierPath(ovalIn: NSRect(x: 250, y: 100, width: 300, height: 300)).fill()
        NSGraphicsContext.restoreGraphicsState()
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "Sample.png")
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: url)
        return url
    }

    /// Clicks one of Paste Special's choices until it's selected: a click right as the window appears can be lost.
    private func pick(_ title: String, in special: XCUIElement) {
        let button = special.radioButtons[title]
        XCTAssertTrue(button.waitForExistence(timeout: timeout))
        // Segments report their state as a value of 1 or 0, not as isSelected.
        let isPicked = { (button.value as? NSNumber)?.boolValue == true || button.isSelected }
        XCTAssertTrue(waitUntil {
            if isPicked() { return true }
            button.click()
            return isPicked()
        }, "Picked \(title) (value: \(String(describing: button.value)))")
    }

    /// Runs async work (e.g. AVFoundation's loading) from a test, keeping the run loop going until it's done.
    private func result<T: Sendable>(of work: @escaping @Sendable () async throws -> T) throws -> T {
        let box = ResultBox<T>()
        Task {
            do { box.value = .success(try await work()) } catch { box.value = .failure(error) }
        }
        XCTAssertTrue(waitUntil { box.value != nil }, "Finished")
        return try XCTUnwrap(box.value).get()
    }

    /// A button's or text's visible text, whichever XCUITest fills in.
    private func text(of element: XCUIElement) -> String {
        [element.title, element.label, element.value as? String ?? ""].first { !$0.isEmpty } ?? ""
    }

    /// Opens a menu and returns one of its items once the menu stays open. Xcode's "Automation Running" overlay quits a
    /// few seconds into a test, and that moves the focus and closes any open menu.
    private func openMenu(_ button: XCUIElement, showing title: String) -> XCUIElement {
        let item = app.menuItems[title]
        for _ in 0..<3 {
            button.click()
            guard item.waitForExistence(timeout: 2) else { continue }
            RunLoop.current.run(until: .now.addingTimeInterval(0.5))
            if item.exists { return item }
        }
        XCTFail("The menu with “\(title)” doesn't stay open")
        return item
    }

    /// Lets an animation end before a screenshot.
    private func settle() { RunLoop.current.run(until: .now.addingTimeInterval(0.4)) }

    /// Checks right away and often, unlike `waitForExistence`, which first looks after a second: a toast may be gone by then.
    private func waitUntil(_ condition: @escaping () -> Bool) -> Bool {
        let deadline = Date.now.addingTimeInterval(timeout)
        while Date.now < deadline {
            if condition() { return true }
            RunLoop.current.run(until: .now.addingTimeInterval(0.2))
        }
        return condition()
    }

    /// The screen around the clipboard window only (menus and guides reach past it), so nothing else the user
    /// has open ends up in the report.
    private func screenshotAroundPanel(_ name: String) {
        let shot = XCUIScreen.main.screenshot().image
        let frame = panel.frame.insetBy(dx: -120, dy: -120)
        guard let cg = shot.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let primary = NSScreen.screens.first?.frame else { return screenshot(panel, name) }
        let scale = CGFloat(cg.width) / primary.width
        let crop = CGRect(x: frame.minX * scale, y: frame.minY * scale, width: frame.width * scale, height: frame.height * scale)
            .intersection(CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        guard let cropped = cg.cropping(to: crop) else { return screenshot(panel, name) }
        let attachment = XCTAttachment(image: NSImage(cgImage: cropped, size: .zero))
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Kept in the test report; scripts/e2e.sh copies it to e2e-output/screenshots/<name>.png.
    private func screenshot(_ source: XCUIScreenshotProviding, _ name: String) {
        let attachment = XCTAttachment(screenshot: source.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

/// Holds the result of async work for `result(of:)`; written once by the task, then read by the test.
private final class ResultBox<T>: @unchecked Sendable {
    var value: Result<T, Error>?
}

// The tutorial. An extension, so the class body stays under SwiftLint's limit.
extension ReCopyE2ETests {
    func test27TutorialShowsOnceAfterTheFirstInstall() {
        launch(open: "welcome")
        XCTAssertTrue(app.windows["welcome"].waitForExistence(timeout: timeout))
        send("vaultPicked")
        let tutorial = app.windows["tutorial"]
        XCTAssertTrue(tutorial.waitForExistence(timeout: timeout), "Picking the first vault leads to the tutorial")
        XCTAssertTrue(waitUntil { !self.app.windows["welcome"].exists })
        XCTAssertTrue(element("tutorial.todo.copy").exists)
        XCTAssertFalse(element("tutorial.field").isEnabled, "Pasting comes last")
        settle()
        screenshot(tutorial, "80-tutorial-copy")

        // Opening the window before copying doesn't skip a step.
        send("panel")
        XCTAssertTrue(element("panel.search").waitForExistence(timeout: timeout))
        send("hide")
        XCTAssertTrue(waitUntil { !self.element("panel.search").exists })
        XCTAssertTrue(element("tutorial.todo.copy").exists)

        let sample = "ReCopy remembers everything I copy."
        XCTAssertEqual(text(of: element("tutorial.sample")), sample)
        copyInApp { $0.setString(sample, forType: .string) }
        XCTAssertTrue(element("tutorial.done.copy").waitForExistence(timeout: timeout), "The copy is noticed")
        settle()
        screenshot(tutorial, "81-tutorial-open")

        // From another app: the entry still goes to the tutorial, not back there.
        finder.activate()
        XCTAssertTrue(finder.wait(for: .runningForeground, timeout: timeout))
        send("panel")
        XCTAssertTrue(waitUntil { self.element("panel.toast").exists }, "The clipboard window says what to press")
        XCTAssertTrue(row(containing: sample).exists, "The copy is in the history")
        settle()
        screenshot(panel, "82-tutorial-clipboard-window")
        clipboard.clearContents()
        // From the pinned entry, which comes first, to the copy. (A click selects only after the double-click interval.)
        panel.typeKey(.downArrow, modifierFlags: [])
        // Copies instead of ↩, which needs Accessibility.
        panel.typeKey(.return, modifierFlags: .command)
        XCTAssertTrue(waitUntil { !self.element("panel.search").exists })
        XCTAssertTrue(element("tutorial.done.open").waitForExistence(timeout: timeout))
        settle()
        screenshot(tutorial, "83-tutorial-paste")

        // The practice field has the keyboard without a click. Typing isn't pasting.
        app.typeText("a")
        XCTAssertTrue(waitUntil { self.element("tutorial.field").value as? String == "a" }, "The field has the keyboard")
        XCTAssertTrue(element("tutorial.todo.paste").exists)
        app.typeKey(.delete, modifierFlags: [])
        send("paste")
        XCTAssertTrue(element("tutorial.done.paste").waitForExistence(timeout: timeout), "The paste is noticed")
        XCTAssertEqual(element("tutorial.field").value as? String, sample)
        XCTAssertTrue(element("tutorial.tips").exists, "Then come tips")
        settle()
        screenshot(tutorial, "84-tutorial-done")
        element("tutorial.finish").click()
        XCTAssertTrue(waitUntil { !tutorial.exists })

        // Seen once: picking a vault again doesn't bring it back.
        app.terminate()
        launch(open: "welcome", keepDefaults: true)
        XCTAssertTrue(app.windows["welcome"].waitForExistence(timeout: timeout))
        send("vaultPicked")
        XCTAssertTrue(waitUntil { !self.app.windows["welcome"].exists })
        XCTAssertFalse(app.windows["tutorial"].exists, "The tutorial isn't shown again")
    }

    func test27bTutorialCanBeStartedAgainFromSettings() {
        launch(open: "settings")
        let settings = app.windows["settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: timeout))
        openSettingsPage("general", in: settings)
        let start = element("settings.tutorial")
        XCTAssertTrue(start.waitForExistence(timeout: timeout))
        reveal(start, in: settings)
        settle()
        screenshot(settings, "85-tutorial-in-settings")
        start.click()
        let tutorial = app.windows["tutorial"]
        XCTAssertTrue(tutorial.waitForExistence(timeout: timeout))
        copyInApp { $0.setString("First try", forType: .string) }
        XCTAssertTrue(element("tutorial.done.copy").waitForExistence(timeout: timeout))
        element("tutorial.skip").click()
        XCTAssertTrue(waitUntil { !tutorial.exists }, "Skip closes it at any step")

        // As often as wanted, from the first step.
        start.click()
        XCTAssertTrue(tutorial.waitForExistence(timeout: timeout))
        XCTAssertTrue(element("tutorial.todo.copy").waitForExistence(timeout: timeout), "It starts over")
    }
}

// Delete Entries' note and group filters. An extension, so the class body stays under SwiftLint's limit.
extension ReCopyE2ETests {
    func test14cDeletingKeepsNotedAndGroupedEntries() {
        // Settings first, where test14 opens it, so it's on screen. Then a note on an entry; the sample vault
        // already has two entries in Work.
        launch(open: "settings")
        let settings = app.windows["settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: timeout))
        send("panel")
        // Not the first entry: it's pinned, and pinned entries are kept anyway.
        let hsl = row(containing: "hsl(211")
        XCTAssertTrue(hsl.waitForExistence(timeout: timeout))
        hsl.click()
        let note = element("panel.note")
        XCTAssertTrue(note.waitForExistence(timeout: timeout))
        note.click()
        note.typeText("keep me")
        send("hide")
        XCTAssertTrue(waitUntil { !self.panel.exists }, "The window closes")
        send("settings")
        openSettingsPage("history", in: settings)
        let noted = settings.checkBoxes["settings.cleanupIncludeNoted"]
        let grouped = settings.checkBoxes["settings.cleanupIncludeGrouped"]
        reveal(grouped, in: settings)
        let kept = matchCount(in: settings)
        XCTAssertGreaterThan(kept, 0, "Reads the count")
        screenshot(settings, "54-settings-delete-keeps-noted-and-grouped")

        // Including them adds the noted entry and the two in Work.
        noted.click()
        grouped.click()
        XCTAssertTrue(waitUntil { noted.value as? Int == 1 && grouped.value as? Int == 1 }, "Both switches are on")
        XCTAssertTrue(waitUntil { self.matchCount(in: settings) == kept + 3 }, "Noted and grouped entries are included")
        screenshot(settings, "55-settings-delete-includes-noted-and-grouped")

        noted.click()
        grouped.click()
        XCTAssertTrue(waitUntil { self.matchCount(in: settings) == kept }, "Off again, they are kept")
        settings.buttons["settings.cleanupDelete"].click()
        let confirm = settings.buttons["Delete"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: timeout))
        confirm.click()
        XCTAssertTrue(waitUntil { self.matchCount(in: settings) == 0 }, "The rest is gone")

        send("panel")
        XCTAssertTrue(element("panel.search").waitForExistence(timeout: timeout))
        XCTAssertTrue(row(containing: "Meeting moved").waitForExistence(timeout: timeout), "Entries in a group are kept")
        XCTAssertTrue(row(containing: "admin@lazycatlabs.com").exists, "Entries in a group are kept")
        XCTAssertFalse(row(containing: "#FF8C3C").exists, "Other entries are deleted")
        screenshot(panel, "56-noted-and-grouped-entries-kept")
        // Rows show a note only when the search matches it.
        panel.typeText("keep me")
        XCTAssertTrue(row(containing: "keep me").waitForExistence(timeout: timeout), "The noted entry is kept")
    }

    /// The number in Delete Entries' "N entries match", or -1 while it isn't shown.
    private func matchCount(in settings: XCUIElement) -> Int {
        // A static text's words are its value on macOS.
        let text = settings.staticTexts
            .matching(NSPredicate(format: "value MATCHES '^[0-9]+ entr(y|ies) match(es)?$'")).firstMatch
        guard text.exists, let value = text.value as? String else { return -1 }
        return Int(value.prefix { $0.isNumber }) ?? -1
    }
}

// Paste Special for what's in an image.
extension ReCopyE2ETests {
    func test23PasteSpecialExtractsTextFromAnImage() {
        openPasteSpecialForImage()
        element("pasteSpecial.removeBackground").click()
        let summary = element("pasteSpecial.summary")
        XCTAssertTrue(waitUntil { self.text(of: summary).contains("No subject") || self.text(of: summary).contains("→") })
        screenshot(element("pasteSpecialPanel"), "60-paste-special-remove-background")
        element("pasteSpecial.removeBackground").click()
        element("pasteSpecial.extractText").click()
        // macOS prepares the accurate text model the first time, which takes up to a minute.
        let read = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in self.text(of: summary).contains("characters") }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [read], timeout: 120), .completed, "The text is read")
        screenshot(element("pasteSpecialPanel"), "61-paste-special-extract-text")
        app.typeKey(.return, modifierFlags: .command)
        XCTAssertTrue(waitUntil { self.clipboard.string(forType: .string)?.contains("Revenue") == true }, "And copied")
    }

    func test23bPasteSpecialOpensAnnotate() {
        openPasteSpecialForImage()
        screenshot(element("pasteSpecialPanel"), "62-paste-special-annotate")
        element("pasteSpecial.annotate").click()
        XCTAssertTrue(app.windows["annotate"].waitForExistence(timeout: timeout), "The image opens in the editor")
        screenshot(app.windows["annotate"], "63-annotate-from-paste-special")
    }

    private func openPasteSpecialForImage() {
        launch(open: "panel:image")
        XCTAssertTrue(element("panel.search").waitForExistence(timeout: timeout))
        app.typeKey(.return, modifierFlags: .option)
        XCTAssertTrue(element("pasteSpecialPanel").waitForExistence(timeout: timeout))
    }
}

// Share with QR Code. An extension, so the class body stays under SwiftLint's limit.
extension ReCopyE2ETests {
    func test22ShareImageWithQRCode() throws {
        launch(open: "panel:image")
        let base = try shareSelectedEntry(screenshotName: "50-share-image-qr")
        let meta = try unsealed(base, "meta")
        XCTAssertTrue(meta.contains("Save Image.png"), "Saved under a readable name, not the vault's")
        XCTAssertFalse(try fetch(base).text.contains("Image.png"), "The page itself says nothing about the entry")
        XCTAssertNotNil(NSImage(data: try unsealedData(base, "f/0/0")), "The picture itself is served")
        let wrong = try fetch(base.deletingLastPathComponent().appending(path: "wrong-token/"))
        XCTAssertEqual(wrong.status, 404, "Another token gets nothing")
        element("share.stop").click()
        XCTAssertTrue(waitUntil { !self.app.windows["share"].exists }, "Stop Sharing closes the window")
        XCTAssertThrowsError(try fetch(base), "Nothing is served once it's closed")
    }

    func test22bShareTextWithQRCode() throws {
        launch(open: "panel")
        XCTAssertTrue(element("panel.search").waitForExistence(timeout: timeout))
        let hsl = row(containing: "hsl(211")
        XCTAssertTrue(hsl.waitForExistence(timeout: timeout))
        hsl.click()
        let base = try shareSelectedEntry(screenshotName: "51-share-text-qr")
        XCTAssertTrue(try unsealed(base, "meta").contains("hsl(211"), "The page gets the text to copy")
    }

    /// Opens Share with QR Code from Actions (⌘K) and checks the QR code holds the URL shown under it.
    private func shareSelectedEntry(screenshotName: String) throws -> URL {
        XCTAssertTrue(element("panel.search").waitForExistence(timeout: timeout))
        panel.typeKey("k", modifierFlags: .command)
        let menu = element("panel.actionsMenu")
        XCTAssertTrue(menu.waitForExistence(timeout: timeout))
        // Its label ends with the shortcut's keys.
        menu.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Share with QR Code'")).firstMatch.click()
        return try shareURL(screenshotName: screenshotName)
    }

    /// The URL in the share window, once the server's ready, checking the QR code holds it.
    private func shareURL(screenshotName: String) throws -> URL {
        let window = app.windows["share"]
        XCTAssertTrue(window.waitForExistence(timeout: timeout), "The share window opens")
        let label = element("share.url")
        XCTAssertTrue(label.waitForExistence(timeout: timeout), "The server starts")
        let url = try XCTUnwrap(URL(string: text(of: label)))
        screenshot(window, screenshotName)
        let shot = element("share.qr").screenshot().image
        var rect = CGRect(origin: .zero, size: shot.size)
        let cgImage = try XCTUnwrap(shot.cgImage(forProposedRect: &rect, context: nil, hints: nil))
        let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: nil)
        let decoded = detector?.features(in: CIImage(cgImage: cgImage)).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
        XCTAssertEqual(decoded, [url.absoluteString], "A camera reads the URL from the QR code")
        return url
    }

    func test22cReceiveTextAndAPhotoFromAPhone() throws {
        launch(open: "receive")
        let base = try shareURL(screenshotName: "52-receive-qr")
        XCTAssertTrue(try unsealed(base, "meta").contains("Send Photos or Files"), "The phone gets a page to send from")

        try upload(base, id: "a", kind: "text", name: "", Data("Sent from my phone".utf8))
        XCTAssertTrue(waitUntil { self.clipboard.string(forType: .string) == "Sent from my phone" }, "The text is copied")
        try upload(base, id: "b", kind: "file", name: "IMG_0001.png", Data(contentsOf: samplePNG()))
        XCTAssertTrue(waitUntil { self.text(of: self.element("share.received")) == "2 items received" })
        XCTAssertTrue(waitUntil { NSImage(pasteboard: self.clipboard)?.size.width == 800 }, "The photo is copied as an image")
        screenshot(app.windows["share"], "53-receive-two-items")

        send("panel")
        XCTAssertTrue(element("panel.search").waitForExistence(timeout: timeout))
        XCTAssertTrue(row(containing: "Sent from my phone").exists, "The text is in the history")
        XCTAssertTrue(row(containing: "Image (800").exists, "So is the photo")
        screenshot(panel, "54-received-in-history")
    }

    /// The global shortcut's action (global shortcuts are off in E2E runs), and the window's own ⇧⌘S.
    func test22dShareShortcuts() throws {
        launch()
        send("shareLatest")
        _ = try shareURL(screenshotName: "55-share-latest")
        element("share.stop").click()
        XCTAssertTrue(waitUntil { !self.app.windows["share"].exists })
        send("panel:image")
        XCTAssertTrue(element("panel.search").waitForExistence(timeout: timeout))
        panel.typeKey("s", modifierFlags: [.shift, .command])
        let base = try shareURL(screenshotName: "56-share-selected")
        XCTAssertTrue(try unsealed(base, "meta").contains("Image.png"), "⇧⌘S shares the selected entry")
    }

    private func upload(_ base: URL, id: String, kind: String, name: String, _ data: Data) throws {
        let start = #"{"kind":"\#(kind)","name":"\#(name)","size":\#(data.count)}"#
        for (index, piece) in [Data(start.utf8), data].enumerated() {
            let path = "up/\(id)/\(index)"
            var request = URLRequest(url: base.appending(path: path))
            request.httpMethod = "POST"
            request.httpBody = try ChaChaPoly.seal(piece, using: key(of: base), authenticating: Data(path.utf8)).combined
            let response = try result { try await URLSession.shared.data(for: request).1 }
            XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        }
    }

    private func key(of base: URL) throws -> SymmetricKey {
        let fragment = try XCTUnwrap(base.fragment).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        return SymmetricKey(data: try XCTUnwrap(Data(base64Encoded: fragment + "=")))
    }

    private func unsealedData(_ base: URL, _ path: String) throws -> Data {
        let box = try ChaChaPoly.SealedBox(combined: try fetch(base.appending(path: path)).data)
        return try ChaChaPoly.open(box, using: key(of: base), authenticating: Data(path.utf8))
    }

    private func unsealed(_ base: URL, _ path: String) throws -> String {
        String(bytes: try unsealedData(base, path), encoding: .utf8) ?? ""
    }

    private func fetch(_ url: URL) throws -> (data: Data, text: String, type: String?, status: Int) {
        let (data, response) = try result { try await URLSession.shared.data(from: url) }
        let http = response as? HTTPURLResponse
        return (data, String(bytes: data, encoding: .utf8) ?? "", http?.value(forHTTPHeaderField: "Content-Type"), http?.statusCode ?? 0)
    }
}

// Extract Text, feedback for groups, and hiding what an entry holds.
extension ReCopyE2ETests {
    func test24ExtractTextToCopyAPartOfIt() {
        launch(open: "panel")
        XCTAssertTrue(element("panel.search").waitForExistence(timeout: timeout))
        send("copy:textImage")
        let image = row(containing: "1,200×800")
        XCTAssertTrue(image.waitForExistence(timeout: timeout))
        image.click()
        XCTAssertTrue(waitUntil { !self.element("panel.toast").exists })
        settle()
        clipboard.clearContents()
        let extract = element("panel.extractText")
        XCTAssertTrue(extract.waitForExistence(timeout: timeout), "The button is under the image")
        screenshot(panel, "66-extract-text-under-the-image")
        extract.click()
        // macOS prepares the accurate text model the first time, which takes up to a minute.
        let text = element("panel.extractedText")
        XCTAssertTrue(text.waitForExistence(timeout: 120), "The text takes the image's place")
        let all = text.value as? String
        XCTAssertEqual(all?.contains("Design Workshop"), true)
        XCTAssertEqual(all?.contains("RSVP: admin@lazycatlabs.com"), true, "Down to the last line")
        XCTAssertNil(clipboard.string(forType: .string), "Nothing is copied yet")
        settle()
        screenshot(panel, "67-extracted-text")

        // A part of it: the first word, then the first line.
        let start = text.coordinate(withNormalizedOffset: .zero)
        let copy = element("panel.copyExtracted")
        XCTAssertEqual(copy.label, "Copy All")
        start.withOffset(CGVector(dx: 12, dy: 8)).doubleClick()
        XCTAssertTrue(waitUntil { copy.label == "Copy Selection" })
        settle()
        screenshot(panel, "76-part-of-the-text-selected")
        app.typeKey("c", modifierFlags: .command)
        XCTAssertTrue(waitUntil { self.clipboard.string(forType: .string) == "Design" }, "⌘C copies the selection")
        start.withOffset(CGVector(dx: 1, dy: 8)).click(forDuration: 0.2, thenDragTo: start.withOffset(CGVector(dx: 300, dy: 8)))
        copy.click()
        XCTAssertTrue(waitUntil { self.clipboard.string(forType: .string) == "Design Workshop" }, "So does the button")
        XCTAssertTrue(waitUntil { self.element("panel.toast").exists }, "A toast confirms it")
        XCTAssertTrue(waitUntil { self.row(containing: "Design Workshop").exists }, "The part is its own entry")
        XCTAssertTrue(text.exists, "Still there, to copy another part")
        settle()
        screenshot(panel, "77-part-copied")

        // esc goes back to the image, not out of the window.
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(waitUntil { !text.exists && extract.exists })
        XCTAssertTrue(panel.exists)

        // Only images have the button, and the Actions menu doesn't repeat it.
        panel.typeKey("k", modifierFlags: .command)
        XCTAssertTrue(element("panel.actionsMenu").waitForExistence(timeout: timeout))
        XCTAssertFalse(element("panel.actionsMenu").buttons["Extract Text"].exists)
        app.typeKey(.escape, modifierFlags: [])
        row(containing: "#FF8C3C").click()
        XCTAssertTrue(waitUntil { !extract.exists })
    }

    func test25GroupsSayWhenTheyAreAdded() {
        launch(open: "panel")
        XCTAssertTrue(element("panel.search").waitForExistence(timeout: timeout))
        panel.typeKey("k", modifierFlags: .command)
        XCTAssertTrue(element("panel.actionsGroup").waitForExistence(timeout: timeout))
        openMenu(element("panel.actionsGroup"), showing: "Design").click()
        let toast = element("panel.toast")
        XCTAssertTrue(waitUntil { toast.exists }, "A toast says the entry was added")
        settle()
        screenshot(panel, "68-toast-added-to-group")
        send("hide")

        send("settings")
        let settings = app.windows["settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: timeout))
        openSettingsPage("groups", in: settings)
        settings.buttons["settings.addGroup"].click()
        let names = settings.textFields.matching(identifier: "settings.groupName")
        XCTAssertTrue(waitUntil { names.count == 3 })
        let added = names.element(boundBy: 2)
        RunLoop.current.run(until: .now.addingTimeInterval(0.5))
        screenshot(settings, "69-new-group-name-selected")
        // Typed without a click: the new group's name is already selected.
        app.typeText("Work")
        XCTAssertTrue(waitUntil { added.value as? String == "Work" }, "Typing names the new group")
        XCTAssertTrue(settings.staticTexts["Another group has this name"].waitForExistence(timeout: timeout))
        screenshot(settings, "70-group-name-taken")

        // ↩ adds the group: the hint says so, and a toast confirms it.
        app.typeText("shop")
        XCTAssertTrue(settings.staticTexts["Press ↩ to add the group"].waitForExistence(timeout: timeout))
        XCTAssertTrue(element("settings.groupConfirm").exists, "The field shows the ↩ key")
        screenshot(settings, "74-group-press-return-to-add")
        app.typeKey(.return, modifierFlags: [])
        let confirmation = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'Group “Workshop” added' OR value CONTAINS 'Group “Workshop” added'")).firstMatch
        XCTAssertTrue(waitUntil { confirmation.exists }, "A toast says the group was added")
        XCTAssertTrue(waitUntil { !self.element("settings.groupConfirm").exists }, "The name is done")
        XCTAssertEqual(added.value as? String, "Workshop")
    }

    /// Deleting a group right after it's added used to crash ReCopy, which was about to select its name.
    func test25bDeletingAGroupRightAfterAddingIt() {
        launch(open: "settings")
        let settings = app.windows["settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: timeout))
        openSettingsPage("groups", in: settings)
        let names = settings.textFields.matching(identifier: "settings.groupName")
        XCTAssertTrue(waitUntil { names.count == 2 })
        func shows(_ toast: String) -> Bool {
            waitUntil { self.app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ OR value == %@", toast, toast)).firstMatch.exists }
        }
        send("deleteNextGroup")
        XCTAssertTrue(shows("E2E ready"))
        settings.buttons["settings.addGroup"].click()
        XCTAssertTrue(shows("E2E deleted"), "Deleted while its name was about to take the keyboard")
        RunLoop.current.run(until: .now.addingTimeInterval(1))
        XCTAssertEqual(names.count, 2, "The new group is gone")
        XCTAssertFalse(element("settings.groupConfirm").exists, "No other name is being edited")
        XCTAssertEqual(names.element(boundBy: 0).value as? String, "Work")
        XCTAssertEqual(names.element(boundBy: 1).value as? String, "Design")
    }

    func test26HidingAnEntryMasksIt() {
        launch(open: "panel")
        let entry = row(containing: "admin@lazycatlabs.com")
        XCTAssertTrue(entry.waitForExistence(timeout: timeout))
        entry.click()
        let address = {
            self.panel.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS 'admin@' OR value CONTAINS 'admin@'")).count
        }
        XCTAssertTrue(waitUntil { address() > 1 }, "The list and the details show the address")
        panel.typeKey("k", modifierFlags: .command)
        let hide = element("panel.actionsMenu").buttons["Hide Content"]
        XCTAssertTrue(hide.waitForExistence(timeout: timeout))
        screenshot(panel, "71-hide-content-in-actions")
        hide.click()

        XCTAssertTrue(element("panel.reveal").waitForExistence(timeout: timeout), "The preview is masked")
        XCTAssertTrue(waitUntil { !entry.exists && address() == 0 }, "Nothing in the window shows the address")
        screenshot(panel, "72-content-hidden")

        element("panel.reveal").click()
        XCTAssertTrue(waitUntil { !self.element("panel.reveal").exists }, "The mask is gone")
        screenshot(panel, "73-content-shown-for-now")
        XCTAssertTrue(waitUntil { address() > 0 }, "Shown for now")
        XCTAssertFalse(entry.exists, "The list still masks it")

        // Selecting another entry masks it again.
        row(containing: "#FF8C3C").click()
        // Not so soon that the two clicks count as a double-click, which copies and closes the window.
        RunLoop.current.run(until: .now.addingTimeInterval(2 * NSEvent.doubleClickInterval))
        row(containing: "Email ••••").click()
        XCTAssertTrue(element("panel.reveal").waitForExistence(timeout: timeout), "Masked again")

        // It still copies.
        clipboard.clearContents()
        panel.typeKey(.return, modifierFlags: .command)
        XCTAssertTrue(waitUntil { self.clipboard.string(forType: .string) == "admin@lazycatlabs.com" }, "The content is copied")
    }
}
