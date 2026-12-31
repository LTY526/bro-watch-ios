import XCTest

final class BroWatchUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launchApp(appearance: String, scenario: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["BRO_WATCH_TEST_STORE"] = "uitest-\(UUID().uuidString)"
        app.launchEnvironment["BRO_WATCH_APPEARANCE"] = appearance
        app.launchEnvironment["BRO_WATCH_UI_MOCK_SCENARIO"] = scenario
        app.launch()
        return app
    }

    /// Taps a tab bar item, first expanding the iOS 26 scroll-minimized tab bar pill when collapsed.
    @MainActor
    private func tapTab(_ title: String, in app: XCUIApplication) {
        let target = app.tabBars.buttons[title]
        if !target.exists {
            let collapsedPill = app.tabBars.buttons.matching(
                NSPredicate(format: "value == %@", "Collapsed")
            ).firstMatch
            if collapsedPill.waitForExistence(timeout: 2) {
                collapsedPill.tap()
            }
        }
        XCTAssertTrue(target.waitForExistence(timeout: 5), "Expected tab '\(title)' to exist")
        target.tap()
    }

    @MainActor
    func testConnectValidationAdminChromeInboxCreditsAccountAndSignOut() {
        let app = launchApp(appearance: "dark", scenario: "admin")

        XCTAssertTrue(app.descendants(matching: .any)["connect.hero"].waitForExistence(timeout: 5))

        // Invalid URL shows inline error without advancing
        let urlField = app.textFields["connect.urlField"]
        XCTAssertTrue(urlField.waitForExistence(timeout: 3))
        urlField.tap()
        urlField.typeText("watch.example.com/subpath")

        let connectButton = app.buttons["connect.submitButton"]
        connectButton.tap()
        XCTAssertTrue(app.descendants(matching: .any)["connect.errorBanner"].waitForExistence(timeout: 3))

        // Clear and enter valid URL -> routes to LoginView
        urlField.tap()
        if let existing = urlField.value as? String {
            let deleteString = String(repeating: XCUIKeyboardKey.delete.rawValue, count: existing.count)
            urlField.typeText(deleteString)
        }
        urlField.typeText("https://watch.example.com")
        connectButton.tap()

        XCTAssertTrue(app.descendants(matching: .any)["login.hero"].waitForExistence(timeout: 5))

        // Wrong password stays on LoginView with inline error
        let usernameField = app.textFields["login.usernameField"]
        let passwordField = app.secureTextFields["login.passwordField"]
        usernameField.tap()
        usernameField.typeText("admin")
        passwordField.tap()
        passwordField.typeText("wrong")
        app.buttons["login.submitButton"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["login.errorBanner"].waitForExistence(timeout: 3))

        // Valid password enters 4-tab Admin AppShell
        passwordField.tap()
        passwordField.typeText("12345")
        app.buttons["login.submitButton"].tap()

        XCTAssertTrue(app.tabBars.buttons["Discover"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.tabBars.buttons["Requests"].exists)
        XCTAssertTrue(app.tabBars.buttons["Downloads"].exists)
        XCTAssertTrue(app.tabBars.buttons["Admin"].exists)
        XCTAssertFalse(app.tabBars.buttons["Account"].exists)

        // Open Credit History Sheet from global toolbar pill
        let creditsButton = app.buttons["toolbar.creditsButton"]
        XCTAssertTrue(creditsButton.waitForExistence(timeout: 5))
        creditsButton.tap()
        XCTAssertTrue(app.descendants(matching: .any)["credits.summaryCard"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["credits.ledgerRow.2"].waitForExistence(timeout: 5))
        app.buttons["credits.doneButton"].tap()

        // Verify unread badge label, open Notification Inbox Sheet, mark all read, confirm badge clears
        let bellButton = app.buttons["toolbar.notificationsButton"]
        XCTAssertTrue(bellButton.waitForExistence(timeout: 5))
        XCTAssertEqual(bellButton.label, "Notifications, 1 unread")
        bellButton.tap()
        let markAllButton = app.buttons["notifications.markAllReadButton"]
        XCTAssertTrue(markAllButton.waitForExistence(timeout: 5))
        markAllButton.tap()
        XCTAssertFalse(markAllButton.waitForExistence(timeout: 2))
        app.buttons["notifications.doneButton"].tap()
        let clearedPredicate = NSPredicate(format: "label == %@", "Notifications")
        expectation(for: clearedPredicate, evaluatedWith: bellButton)
        waitForExpectations(timeout: 5)

        // Navigate Admin -> Account & Preferences, verify email targets, appearance, and sign out
        app.tabBars.buttons["Admin"].tap()
        let accountLink = app.buttons["shell.admin.accountLink"]
        XCTAssertTrue(accountLink.waitForExistence(timeout: 5))
        accountLink.tap()

        XCTAssertTrue(app.descendants(matching: .any)["account.emailTargetsCard"].waitForExistence(timeout: 5))

        // Add a new email target and verify it renders
        let addTargetButton = app.buttons["account.addTargetButton"]
        XCTAssertTrue(addTargetButton.waitForExistence(timeout: 3))
        addTargetButton.tap()

        let emailField = app.textFields["account.newTarget.emailField"]
        XCTAssertTrue(emailField.waitForExistence(timeout: 3))
        emailField.tap()
        emailField.typeText("alerts@example.com")
        app.buttons["account.newTarget.saveButton"].tap()
        XCTAssertTrue(app.staticTexts["alerts@example.com"].waitForExistence(timeout: 5))

        // Scroll to Appearance & Sign Out
        let appearanceLink = app.buttons["account.appearanceLink"]
        if !appearanceLink.waitForExistence(timeout: 3) || !appearanceLink.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(appearanceLink.waitForExistence(timeout: 5))
        appearanceLink.tap()

        XCTAssertTrue(app.descendants(matching: .any)["appearance.preview"].waitForExistence(timeout: 5))
        let lightButton = app.buttons["appearance.mode.light"]
        XCTAssertTrue(lightButton.waitForExistence(timeout: 5))
        lightButton.tap()
        XCTAssertTrue(lightButton.isSelected)

        let evergreenPreset = app.buttons["appearance.preset.evergreen"]
        if !evergreenPreset.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(evergreenPreset.waitForExistence(timeout: 5))
        evergreenPreset.tap()
        XCTAssertTrue(evergreenPreset.isSelected)

        app.navigationBars.buttons.element(boundBy: 0).tap()

        let signOutButton = app.buttons["shell.signOutButton"]
        if !signOutButton.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(signOutButton.waitForExistence(timeout: 3))
        signOutButton.tap()
        XCTAssertTrue(app.descendants(matching: .any)["login.hero"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testStandardUserSeesThreeTabAppShellChromeInboxCreditsAccountAndSignOut() {
        let app = launchApp(appearance: "light", scenario: "user")

        let urlField = app.textFields["connect.urlField"]
        XCTAssertTrue(urlField.waitForExistence(timeout: 5))
        urlField.tap()
        urlField.typeText("https://watch.example.com")
        app.buttons["connect.submitButton"].tap()

        let usernameField = app.textFields["login.usernameField"]
        XCTAssertTrue(usernameField.waitForExistence(timeout: 5))
        usernameField.tap()
        usernameField.typeText("alex")

        let passwordField = app.secureTextFields["login.passwordField"]
        passwordField.tap()
        passwordField.typeText("password123")
        app.buttons["login.submitButton"].tap()

        XCTAssertTrue(app.tabBars.buttons["Discover"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.tabBars.buttons["Requests"].exists)
        XCTAssertTrue(app.tabBars.buttons["Account"].exists)
        XCTAssertFalse(app.tabBars.buttons["Downloads"].exists)
        XCTAssertFalse(app.tabBars.buttons["Admin"].exists)

        // Open Credit History Sheet from global toolbar pill
        let creditsButton = app.buttons["toolbar.creditsButton"]
        XCTAssertTrue(creditsButton.waitForExistence(timeout: 5))
        creditsButton.tap()
        XCTAssertTrue(app.descendants(matching: .any)["credits.summaryCard"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["credits.ledgerRow.2"].waitForExistence(timeout: 5))
        app.buttons["credits.doneButton"].tap()

        // Open Notification Inbox Sheet and mark single notification read
        let bellButton = app.buttons["toolbar.notificationsButton"]
        XCTAssertTrue(bellButton.waitForExistence(timeout: 5))
        XCTAssertEqual(bellButton.label, "Notifications, 1 unread")
        bellButton.tap()
        let markSingleButton = app.buttons["notifications.markRead.101"]
        XCTAssertTrue(markSingleButton.waitForExistence(timeout: 5))
        markSingleButton.tap()
        XCTAssertFalse(app.buttons["notifications.markAllReadButton"].waitForExistence(timeout: 2))
        app.buttons["notifications.doneButton"].tap()
        let userClearedPredicate = NSPredicate(format: "label == %@", "Notifications")
        expectation(for: userClearedPredicate, evaluatedWith: bellButton)
        waitForExpectations(timeout: 5)

        // Account tab renders AccountView directly without admin alerts toggle
        app.tabBars.buttons["Account"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["account.emailTargetsCard"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.switches["account.target.adminAlerts.1"].exists)

        // Add a new email target as a normal user (verify admin-alerts toggle is absent in sheet)
        let addTargetButton = app.buttons["account.addTargetButton"]
        XCTAssertTrue(addTargetButton.waitForExistence(timeout: 3))
        addTargetButton.tap()
        XCTAssertFalse(app.switches["account.newTarget.adminAlertsToggle"].exists)

        let emailField = app.textFields["account.newTarget.emailField"]
        XCTAssertTrue(emailField.waitForExistence(timeout: 3))
        emailField.tap()
        emailField.typeText("user-alerts@example.com")
        app.buttons["account.newTarget.saveButton"].tap()
        XCTAssertTrue(app.staticTexts["user-alerts@example.com"].waitForExistence(timeout: 5))

        // Delete the newly added email target (ID 500 from mock) and confirm alert
        let deleteNewTargetButton = app.buttons["account.target.delete.500"]
        XCTAssertTrue(deleteNewTargetButton.waitForExistence(timeout: 3))
        deleteNewTargetButton.tap()
        let confirmDeleteButton = app.alerts.buttons["Delete"]
        XCTAssertTrue(confirmDeleteButton.waitForExistence(timeout: 3))
        confirmDeleteButton.tap()
        XCTAssertFalse(app.staticTexts["user-alerts@example.com"].waitForExistence(timeout: 2))

        // Switch Appearance and Sign Out
        let appearanceLink = app.buttons["account.appearanceLink"]
        if !appearanceLink.waitForExistence(timeout: 3) || !appearanceLink.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(appearanceLink.waitForExistence(timeout: 5))
        appearanceLink.tap()

        XCTAssertTrue(app.descendants(matching: .any)["appearance.preview"].waitForExistence(timeout: 5))
        let darkButton = app.buttons["appearance.mode.dark"]
        XCTAssertTrue(darkButton.waitForExistence(timeout: 5))
        darkButton.tap()
        XCTAssertTrue(darkButton.isSelected)

        let indigoPreset = app.buttons["appearance.preset.indigo"]
        if !indigoPreset.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(indigoPreset.waitForExistence(timeout: 5))
        indigoPreset.tap()
        XCTAssertTrue(indigoPreset.isSelected)

        app.navigationBars.buttons.element(boundBy: 0).tap()

        let signOutButton = app.buttons["shell.signOutButton"]
        if !signOutButton.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(signOutButton.waitForExistence(timeout: 3))
        signOutButton.tap()
        XCTAssertTrue(app.descendants(matching: .any)["login.hero"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testRequestsListFilteringAdminActionsAndDeepLink() {
        let app = launchApp(appearance: "dark", scenario: "admin")

        let urlField = app.textFields["connect.urlField"]
        XCTAssertTrue(urlField.waitForExistence(timeout: 5))
        urlField.tap()
        urlField.typeText("https://watch.example.com")
        app.buttons["connect.submitButton"].tap()

        let usernameField = app.textFields["login.usernameField"]
        XCTAssertTrue(usernameField.waitForExistence(timeout: 5))
        usernameField.tap()
        usernameField.typeText("admin")
        let passwordField = app.secureTextFields["login.passwordField"]
        passwordField.tap()
        passwordField.typeText("password123")
        app.buttons["login.submitButton"].tap()

        // Tap notification row #101 -> deep-links directly into Request #42 detail view
        let bellButton = app.buttons["toolbar.notificationsButton"]
        XCTAssertTrue(bellButton.waitForExistence(timeout: 5))
        bellButton.tap()

        let notifRow = app.buttons["notifications.row.101"]
        XCTAssertTrue(notifRow.waitForExistence(timeout: 5))
        notifRow.tap()

        // Detail view for Request #42 opens with overlap warning and admin actions
        XCTAssertTrue(app.descendants(matching: .any)["requests.detail.headerCard"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["requests.detail.overlapsCard"].waitForExistence(timeout: 5))

        // Open Fulfill Externally sheet and mark fulfilled
        let fulfillExternalButton = app.buttons["requests.detail.fulfillExternalButton"]
        XCTAssertTrue(fulfillExternalButton.waitForExistence(timeout: 5))
        fulfillExternalButton.tap()

        XCTAssertTrue(app.descendants(matching: .any)["requests.externalSheet"].waitForExistence(timeout: 5))
        app.buttons["requests.externalSheet.submitButton"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["requests.detail.feedbackBanner"].waitForExistence(timeout: 5))

        // Navigate back to Requests list, filter to Partial / Failed, open Severance (#41), and Reopen declined episode
        app.navigationBars.buttons.element(boundBy: 0).tap()

        let partialFilter = app.buttons["requests.filter.partial_failed"]
        XCTAssertTrue(partialFilter.waitForExistence(timeout: 5))
        partialFilter.tap()

        let severanceCard = app.buttons["requests.card.41"]
        XCTAssertTrue(severanceCard.waitForExistence(timeout: 5))
        severanceCard.tap()

        XCTAssertTrue(app.descendants(matching: .any)["requests.detail.timelineCard"].waitForExistence(timeout: 5))
        let reopenButton = app.buttons["requests.detail.reopenButton"]
        XCTAssertTrue(reopenButton.waitForExistence(timeout: 5))
        reopenButton.tap()
        XCTAssertTrue(app.descendants(matching: .any)["requests.detail.feedbackBanner"].waitForExistence(timeout: 5))

        // Decline the newly reopened pending episode via DeclineRequestSheet
        let declineButton = app.buttons["requests.detail.declineButton"]
        if !declineButton.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(declineButton.waitForExistence(timeout: 5))
        declineButton.tap()

        XCTAssertTrue(app.descendants(matching: .any)["requests.declineSheet"].waitForExistence(timeout: 5))
        let reasonField = app.textFields["requests.declineSheet.reasonField"]
        if reasonField.waitForExistence(timeout: 3) {
            reasonField.tap()
            reasonField.typeText("Duplicate release")
        } else {
            let reasonTextView = app.textViews["requests.declineSheet.reasonField"]
            XCTAssertTrue(reasonTextView.waitForExistence(timeout: 3))
            reasonTextView.tap()
            reasonTextView.typeText("Duplicate release")
        }
        app.buttons["requests.declineSheet.submitButton"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["requests.detail.feedbackBanner"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testDiscoverCustomizeSearchPersistenceTitleDetailAndRequestCreation() {
        let app = launchApp(appearance: "dark", scenario: "user")

        let urlField = app.textFields["connect.urlField"]
        XCTAssertTrue(urlField.waitForExistence(timeout: 5))
        urlField.tap()
        urlField.typeText("https://watch.example.com")
        app.buttons["connect.submitButton"].tap()

        let usernameField = app.textFields["login.usernameField"]
        XCTAssertTrue(usernameField.waitForExistence(timeout: 5))
        usernameField.tap()
        usernameField.typeText("alex")

        let passwordField = app.secureTextFields["login.passwordField"]
        passwordField.tap()
        passwordField.typeText("password123")
        app.buttons["login.submitButton"].tap()

        // Discover shelves render with cards & Requested badge (M1) + See All grid (M6)
        XCTAssertTrue(app.descendants(matching: .any)["discover.shelvesList"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["discover.card.tt15239678"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["discover.requestedBadge.tt15239678"].waitForExistence(timeout: 5))

        let seeAllButton = app.buttons["discover.seeAll.default-movie-top"]
        XCTAssertTrue(seeAllButton.waitForExistence(timeout: 5))
        seeAllButton.tap()
        XCTAssertTrue(app.descendants(matching: .any)["discover.seeAll.view"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["discover.seeAll.card.tt15239678"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // Open Series Title Detail from Discover shelf to verify availability banner & Season 00 Specials
        let severanceCard = app.buttons["discover.card.tt11280740"]
        if !severanceCard.waitForExistence(timeout: 3) || !severanceCard.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(severanceCard.waitForExistence(timeout: 5))
        severanceCard.tap()
        XCTAssertTrue(app.descendants(matching: .any)["title.availabilityBanner"].waitForExistence(timeout: 5))
        let seasonsCard = app.descendants(matching: .any)["title.seasonsCard"]
        if !seasonsCard.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(seasonsCard.waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // Open Catalog Customize Sheet: Save is disabled until dirty (M4), make a change, save and return
        let customizeButton = app.buttons["discover.customizeButton"]
        XCTAssertTrue(customizeButton.waitForExistence(timeout: 5))
        customizeButton.tap()
        let saveCustomizeButton = app.buttons["customize.saveButton"]
        XCTAssertTrue(saveCustomizeButton.waitForExistence(timeout: 5))
        XCTAssertFalse(saveCustomizeButton.isEnabled, "Save must be disabled when no shelf edits have been made")

        let seriesToggle = app.switches["customize.toggle.default-series-top"]
        XCTAssertTrue(seriesToggle.waitForExistence(timeout: 5))
        seriesToggle.switches.firstMatch.exists ? seriesToggle.switches.firstMatch.tap() : seriesToggle.tap()
        XCTAssertTrue(saveCustomizeButton.isEnabled)
        saveCustomizeButton.tap()
        XCTAssertTrue(app.descendants(matching: .any)["discover.shelvesList"].waitForExistence(timeout: 5))

        // Search via .searchable, open Title Detail, return and confirm search state persists
        let searchField = app.searchFields.firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: 5))
        searchField.tap()
        searchField.typeText("Dune\n")

        let duneResult = app.buttons["discover.searchResult.tt15239678"]
        XCTAssertTrue(duneResult.waitForExistence(timeout: 5))
        duneResult.tap()

        // Title Detail hero, IMDb link (M2), credits, and single user Request CTA (H1/M1)
        XCTAssertTrue(app.descendants(matching: .any)["title.heroCard"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["title.imdbLink"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["title.creditsCard"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["title.adminDownloadButton"].exists)

        // Open Create Request Sheet, submit, and verify post-submit summary
        let requestButton = app.buttons["title.requestButton"]
        XCTAssertTrue(requestButton.waitForExistence(timeout: 5))
        requestButton.tap()

        XCTAssertTrue(app.descendants(matching: .any)["requestSheet.creditsCard"].waitForExistence(timeout: 5))
        let submitButton = app.buttons["requestSheet.submitButton"]
        XCTAssertTrue(submitButton.waitForExistence(timeout: 5))
        submitButton.tap()

        XCTAssertTrue(app.descendants(matching: .any)["requestSheet.summaryCard"].waitForExistence(timeout: 5))
        app.buttons["requestSheet.doneButton"].tap()

        // Navigate back to Discover and verify persisted search results remain visible
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["discover.searchResult.tt15239678"].waitForExistence(timeout: 5))

        // Switch to Requests tab ("My Requests" for standard user, L9), open pending request #42, and cancel it
        tapTab("Requests", in: app)
        XCTAssertTrue(app.navigationBars["My Requests"].waitForExistence(timeout: 5))
        let pendingCard = app.buttons["requests.card.42"]
        XCTAssertTrue(pendingCard.waitForExistence(timeout: 5))
        pendingCard.tap()
        XCTAssertFalse(app.descendants(matching: .any)["requests.detail.itemMethod.4201"].exists)

        let cancelButton = app.buttons["requests.detail.cancelButton"]
        if !cancelButton.waitForExistence(timeout: 3) || !cancelButton.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(cancelButton.waitForExistence(timeout: 5))
        cancelButton.tap()

        let confirmCancelButton = app.sheets.buttons["Cancel Request"]
        if confirmCancelButton.waitForExistence(timeout: 3) {
            confirmCancelButton.tap()
        } else {
            let alertCancelButton = app.alerts.buttons["Cancel Request"]
            XCTAssertTrue(alertCancelButton.waitForExistence(timeout: 3))
            alertCancelButton.tap()
        }
        XCTAssertTrue(app.descendants(matching: .any)["requests.detail.feedbackBanner"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testAdminHubUsersCreditsSettingsAndOutbox() {
        let app = launchApp(appearance: "dark", scenario: "admin")

        let urlField = app.textFields["connect.urlField"]
        XCTAssertTrue(urlField.waitForExistence(timeout: 5))
        urlField.tap()
        urlField.typeText("https://watch.example.com")
        app.buttons["connect.submitButton"].tap()

        let usernameField = app.textFields["login.usernameField"]
        XCTAssertTrue(usernameField.waitForExistence(timeout: 5))
        usernameField.tap()
        usernameField.typeText("admin")
        let passwordField = app.secureTextFields["login.passwordField"]
        passwordField.tap()
        passwordField.typeText("password123")
        app.buttons["login.submitButton"].tap()

        // Navigate to Admin Hub
        XCTAssertTrue(app.tabBars.buttons["Admin"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Admin"].tap()

        // 1. Users & Credits: create a user and inspect per-user credits
        let usersLink = app.buttons["admin.hub.usersLink"]
        XCTAssertTrue(usersLink.waitForExistence(timeout: 5))
        usersLink.tap()

        XCTAssertTrue(app.descendants(matching: .any)["admin.users.row.2"].waitForExistence(timeout: 5))

        // Inspect registered emails sheet for alex (#2)
        let alexEmailsButton = app.buttons["admin.users.emails.2"]
        XCTAssertTrue(alexEmailsButton.waitForExistence(timeout: 5))
        alexEmailsButton.tap()
        XCTAssertTrue(app.descendants(matching: .any)["admin.userEmails.row.2"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["admin.userEmails.row.3"].waitForExistence(timeout: 5))
        app.buttons["admin.userEmails.doneButton"].tap()

        app.buttons["admin.users.addButton"].tap()

        let newUsername = app.textFields["admin.users.create.usernameField"]
        XCTAssertTrue(newUsername.waitForExistence(timeout: 5))
        newUsername.tap()
        newUsername.typeText("maya")
        let newPassword = app.secureTextFields["admin.users.create.passwordField"]
        newPassword.tap()
        newPassword.typeText("secretpass99")
        app.buttons["admin.users.create.submitButton"].tap()
        XCTAssertTrue(app.staticTexts["maya"].waitForExistence(timeout: 5))

        // Open Credits sheet for alex (#2), adjust credits, and set daily allowance override
        app.buttons["admin.users.credits.2"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["admin.userCredits.summaryCard"].waitForExistence(timeout: 5))

        let presetPlusOne = app.buttons["admin.userCredits.preset.1"]
        XCTAssertTrue(presetPlusOne.waitForExistence(timeout: 5))
        presetPlusOne.tap()
        app.buttons["admin.userCredits.applyAdjustButton"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["admin.userCredits.feedbackBanner"].waitForExistence(timeout: 5))

        let overrideField = app.textFields["admin.userCredits.overrideField"]
        if !overrideField.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(overrideField.waitForExistence(timeout: 5))
        overrideField.tap()
        overrideField.typeText("8")
        let saveOverrideButton = app.buttons["admin.userCredits.saveOverrideButton"]
        if !saveOverrideButton.isHittable {
            app.swipeUp()
        }
        saveOverrideButton.tap()
        XCTAssertTrue(app.staticTexts["Daily allowance override set to 8."].waitForExistence(timeout: 5))

        app.buttons["admin.userCredits.doneButton"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // 2. Server Settings: verify Fulfillment Providers and remaining settings sub-pages
        let settingsLink = app.buttons["admin.hub.settingsLink"]
        XCTAssertTrue(settingsLink.waitForExistence(timeout: 5))
        settingsLink.tap()

        let providersLink = app.buttons["admin.settings.providersLink"]
        XCTAssertTrue(providersLink.waitForExistence(timeout: 5))
        providersLink.tap()
        XCTAssertTrue(app.descendants(matching: .any)["admin.settings.providers.root"].waitForExistence(timeout: 5))
        let aioProviderRow = app.buttons["admin.settings.providers.row.aiostreams"]
        XCTAssertTrue(aioProviderRow.waitForExistence(timeout: 5))
        aioProviderRow.tap()
        XCTAssertTrue(app.descendants(matching: .any)["admin.settings.provider.secretBadge.manifestUrl"].waitForExistence(timeout: 5))
        let aioTestButton = app.buttons["admin.settings.provider.testButton"]
        if !aioTestButton.isHittable { app.swipeUp() }
        XCTAssertTrue(aioTestButton.waitForExistence(timeout: 5))
        aioTestButton.tap()
        XCTAssertTrue(app.descendants(matching: .any)["admin.settings.provider.testResult"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()

        let jellyfinLink = app.buttons["admin.settings.jellyfinLink"]
        XCTAssertTrue(jellyfinLink.waitForExistence(timeout: 5))
        jellyfinLink.tap()
        let jellyfinTestButton = app.buttons["admin.settings.jellyfin.testButton"]
        if !jellyfinTestButton.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(jellyfinTestButton.waitForExistence(timeout: 5))
        jellyfinTestButton.tap()
        XCTAssertTrue(app.descendants(matching: .any)["admin.settings.jellyfin.testResult"].waitForExistence(timeout: 5))
        let mountsCard = app.descendants(matching: .any)["admin.settings.jellyfin.detectedMountsCard"]
        if !mountsCard.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(mountsCard.waitForExistence(timeout: 5))

        let browseFolderButton = app.buttons["admin.settings.jellyfin.browseFolderButton"]
        XCTAssertTrue(browseFolderButton.waitForExistence(timeout: 5))
        for _ in 0..<5 where !browseFolderButton.isHittable || browseFolderButton.frame.maxY > app.frame.height - 160 {
            app.swipeUp()
        }
        browseFolderButton.tap()

        let folderPicker = app.descendants(matching: .any)["containerFolderPicker.root"]
        XCTAssertTrue(folderPicker.waitForExistence(timeout: 5))
        let confirmFolderButton = app.buttons["containerFolderPicker.confirmButton"]
        XCTAssertTrue(confirmFolderButton.waitForExistence(timeout: 5))
        XCTAssertFalse(confirmFolderButton.isEnabled)

        let mediaDir = app.buttons["containerFolderPicker.dir.media"]
        XCTAssertTrue(mediaDir.waitForExistence(timeout: 5))
        mediaDir.tap()

        let tvDir = app.buttons["containerFolderPicker.dir.tv"]
        XCTAssertTrue(tvDir.waitForExistence(timeout: 5))
        tvDir.tap()

        let enabledPredicate = NSPredicate(format: "isEnabled == true")
        expectation(for: enabledPredicate, evaluatedWith: confirmFolderButton)
        waitForExpectations(timeout: 5)
        confirmFolderButton.tap()
        XCTAssertTrue(app.buttons["admin.settings.jellyfin.browseRoot.tv"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()

        let downloaderLink = app.buttons["admin.settings.downloaderLink"]
        XCTAssertTrue(downloaderLink.waitForExistence(timeout: 5))
        downloaderLink.tap()
        XCTAssertTrue(app.descendants(matching: .any)["admin.settings.downloader.concurrentStepper"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["admin.settings.downloader.splitStepper"].waitForExistence(timeout: 5))
        let overridesCard = app.descendants(matching: .any)["admin.settings.downloader.providerOverridesCard"]
        if !overridesCard.isHittable { app.swipeUp() }
        XCTAssertTrue(overridesCard.waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()

        let creditsSettingsLink = app.buttons["admin.settings.creditsLink"]
        XCTAssertTrue(creditsSettingsLink.waitForExistence(timeout: 5))
        creditsSettingsLink.tap()
        XCTAssertTrue(app.textFields["admin.settings.credits.dailyField"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["admin.settings.credits.timezoneField"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()

        let notificationsLink = app.buttons["admin.settings.notificationsLink"]
        XCTAssertTrue(notificationsLink.waitForExistence(timeout: 5))
        notificationsLink.tap()
        XCTAssertTrue(app.descendants(matching: .any)["admin.settings.notifications.fromAddressField"].waitForExistence(timeout: 5))
        let personalTargetsCard = app.descendants(matching: .any)["admin.settings.notifications.personalTargetsCard"]
        if !personalTargetsCard.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(personalTargetsCard.waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // 3. Outbox Jobs: verify failed/dead badge on Hub, default Active filter shows dead job #201, filter Dead and retry
        XCTAssertTrue(app.descendants(matching: .any)["admin.hub.outboxBadge"].waitForExistence(timeout: 5))
        let outboxLink = app.buttons["admin.hub.outboxLink"]
        XCTAssertTrue(outboxLink.waitForExistence(timeout: 5))
        outboxLink.tap()

        XCTAssertTrue(app.buttons["admin.outbox.filter.active"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["admin.outbox.job.201"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["admin.outbox.job.202"].exists)

        let deadFilter = app.buttons["admin.outbox.filter.dead"]
        XCTAssertTrue(deadFilter.waitForExistence(timeout: 5))
        deadFilter.tap()

        let retryButton = app.buttons["admin.outbox.retry.201"]
        XCTAssertTrue(retryButton.waitForExistence(timeout: 5))
        retryButton.tap()
        XCTAssertTrue(app.descendants(matching: .any)["admin.outbox.feedbackBanner"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testAdminDownloadsTabSourcePickerFolderBrowserAndFulfillWithDownload() {
        let app = launchApp(appearance: "dark", scenario: "admin")

        let urlField = app.textFields["connect.urlField"]
        XCTAssertTrue(urlField.waitForExistence(timeout: 5))
        urlField.tap()
        urlField.typeText("https://watch.example.com")
        app.buttons["connect.submitButton"].tap()

        let usernameField = app.textFields["login.usernameField"]
        XCTAssertTrue(usernameField.waitForExistence(timeout: 5))
        usernameField.tap()
        usernameField.typeText("admin")
        let passwordField = app.secureTextFields["login.passwordField"]
        passwordField.tap()
        passwordField.typeText("password123")
        app.buttons["login.submitButton"].tap()

        // Open Downloads tab -> verify Active card, Pause, Resume, and History Retry/Delete
        let downloadsTab = app.tabBars.buttons["Downloads"]
        XCTAssertTrue(downloadsTab.waitForExistence(timeout: 5))
        downloadsTab.tap()

        XCTAssertTrue(app.descendants(matching: .any)["downloads.card.601"].waitForExistence(timeout: 5))
        // M23: Download card title navigates to TitleDetailView
        let titleLink = app.buttons["downloads.titleLink.601"]
        XCTAssertTrue(titleLink.waitForExistence(timeout: 5))
        titleLink.tap()
        XCTAssertTrue(app.descendants(matching: .any)["title.heroCard"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()

        let pauseButton = app.buttons["downloads.pause.601"]
        XCTAssertTrue(pauseButton.waitForExistence(timeout: 5))
        pauseButton.tap()

        let resumeButton = app.buttons["downloads.resume.601"]
        XCTAssertTrue(resumeButton.waitForExistence(timeout: 5))
        resumeButton.tap()
        XCTAssertTrue(app.buttons["downloads.pause.601"].waitForExistence(timeout: 5))

        // Switch to History segment, delete completed record #603, retry failed record #602
        let historySegment = app.segmentedControls["downloads.segmentPicker"].buttons.element(boundBy: 1)
        XCTAssertTrue(historySegment.waitForExistence(timeout: 5))
        historySegment.tap()

        XCTAssertTrue(app.descendants(matching: .any)["downloads.card.602"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["downloads.error.602"].waitForExistence(timeout: 5))

        let deleteCompleted = app.buttons["downloads.delete.603"]
        if !deleteCompleted.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(deleteCompleted.waitForExistence(timeout: 5))
        deleteCompleted.tap()
        XCTAssertFalse(app.descendants(matching: .any)["downloads.card.603"].waitForExistence(timeout: 2))

        let retryFailed = app.buttons["downloads.retry.602"]
        if !retryFailed.isHittable {
            app.swipeDown()
        }
        XCTAssertTrue(retryFailed.waitForExistence(timeout: 5))
        retryFailed.tap()

        // Retry auto-switches to Active segment where #602 is now queued with a Cancel action
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: retryFailed)
        waitForExpectations(timeout: 5)
        XCTAssertTrue(app.descendants(matching: .any)["downloads.card.602"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["downloads.cancel.602"].waitForExistence(timeout: 5))

        // Direct Download from Discover -> Title Detail -> SourcePickerSheet -> FolderBrowserSheet
        tapTab("Discover", in: app)
        let duneCard = app.buttons["discover.card.tt15239678"]
        XCTAssertTrue(duneCard.waitForExistence(timeout: 5))
        duneCard.tap()

        let adminDownloadBtn = app.buttons["title.adminDownloadButton"]
        XCTAssertTrue(adminDownloadBtn.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["title.requestButton"].exists, "Admin must never see dual Request CTA on Title Detail")
        adminDownloadBtn.tap()

        XCTAssertTrue(app.descendants(matching: .any)["sourcePicker.root"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["sourcePicker.stream.stream-4k-cached"].waitForExistence(timeout: 5))

        // Open FolderBrowserSheet, create subfolder, confirm
        let browseBtn = app.buttons["sourcePicker.browseFolderButton"]
        if !browseBtn.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(browseBtn.waitForExistence(timeout: 5))
        browseBtn.tap()

        XCTAssertTrue(app.descendants(matching: .any)["folderBrowser.root"].waitForExistence(timeout: 5))
        let newFolderField = app.textFields["folderBrowser.newFolderField"]
        if !newFolderField.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(newFolderField.waitForExistence(timeout: 5))
        newFolderField.tap()
        newFolderField.typeText("SciFi")
        app.buttons["folderBrowser.createFolderButton"].tap()
        app.buttons["folderBrowser.confirmButton"].tap()

        // Queue direct download from SourcePickerSheet
        let submitBtn = app.buttons["sourcePicker.submitButton"]
        XCTAssertTrue(submitBtn.waitForExistence(timeout: 5))
        submitBtn.tap()

        XCTAssertTrue(app.descendants(matching: .any)["title.downloadFeedbackBanner"].waitForExistence(timeout: 5))

        // Fulfill with Download from Requests tab -> Request #42 -> SourcePickerSheet
        app.tabBars.buttons["Requests"].tap()
        let reqCard = app.buttons["requests.card.42"]
        XCTAssertTrue(reqCard.waitForExistence(timeout: 5))
        reqCard.tap()

        let fulfillDownloadBtn = app.buttons["requests.detail.fulfillDownloadButton"]
        XCTAssertTrue(fulfillDownloadBtn.waitForExistence(timeout: 5))
        fulfillDownloadBtn.tap()

        XCTAssertTrue(app.descendants(matching: .any)["sourcePicker.root"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["sourcePicker.stream.stream-4k-cached"].waitForExistence(timeout: 5))
        let fulfillSubmitBtn = app.buttons["sourcePicker.submitButton"]
        XCTAssertTrue(fulfillSubmitBtn.waitForExistence(timeout: 5))
        fulfillSubmitBtn.tap()

        XCTAssertTrue(app.descendants(matching: .any)["requests.detail.feedbackBanner"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testFirstRunSetupValidationAndCompletion() {
        let app = launchApp(appearance: "dark", scenario: "setup")

        let urlField = app.textFields["connect.urlField"]
        XCTAssertTrue(urlField.waitForExistence(timeout: 5))
        urlField.tap()
        urlField.typeText("https://watch.example.com")
        app.buttons["connect.submitButton"].tap()

        XCTAssertTrue(app.descendants(matching: .any)["setup.hero"].waitForExistence(timeout: 5))

        let usernameField = app.textFields["setup.usernameField"]
        let passwordField = app.secureTextFields["setup.passwordField"]
        let confirmField = app.secureTextFields["setup.confirmPasswordField"]

        usernameField.tap()
        usernameField.typeText("admin")
        passwordField.tap()
        passwordField.typeText("password123")
        confirmField.tap()
        confirmField.typeText("mismatch123")
        app.buttons["setup.submitButton"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["setup.errorBanner"].waitForExistence(timeout: 3))

        confirmField.tap()
        let clearConfirm = String(repeating: XCUIKeyboardKey.delete.rawValue, count: 16)
        confirmField.typeText(clearConfirm)
        confirmField.typeText("password123")
        app.buttons["setup.submitButton"].tap()

        XCTAssertTrue(app.tabBars.buttons["Discover"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.tabBars.buttons["Requests"].exists)
        XCTAssertTrue(app.tabBars.buttons["Downloads"].exists)
        XCTAssertTrue(app.tabBars.buttons["Admin"].exists)
    }

    @MainActor
    func testRequestHideRestoreAndBottomHiddenToggle() {
        let app = launchApp(appearance: "dark", scenario: "admin")

        let urlField = app.textFields["connect.urlField"]
        XCTAssertTrue(urlField.waitForExistence(timeout: 5))
        urlField.tap()
        urlField.typeText("https://watch.example.com")
        app.buttons["connect.submitButton"].tap()

        let usernameField = app.textFields["login.usernameField"]
        XCTAssertTrue(usernameField.waitForExistence(timeout: 5))
        usernameField.tap()
        usernameField.typeText("admin")
        let passwordField = app.secureTextFields["login.passwordField"]
        passwordField.tap()
        passwordField.typeText("password123")
        app.buttons["login.submitButton"].tap()

        app.tabBars.buttons["Requests"].tap()
        let severanceCard = app.buttons["requests.card.41"]
        XCTAssertTrue(severanceCard.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["requests.toggleHiddenButton"].exists)

        // Open finished Severance (#41) and tap Hide Request
        severanceCard.tap()
        let hideButton = app.buttons["requests.detail.hideButton"]
        if !hideButton.waitForExistence(timeout: 3) || !hideButton.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(hideButton.waitForExistence(timeout: 5))
        hideButton.tap()
        XCTAssertTrue(app.buttons["requests.detail.restoreButton"].waitForExistence(timeout: 5))

        // Return to Requests list: #41 is hidden from active, bottom Hidden (1) toggle appears
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertFalse(app.buttons["requests.card.41"].waitForExistence(timeout: 2))
        let toggleHidden = app.buttons["requests.toggleHiddenButton"]
        if !toggleHidden.waitForExistence(timeout: 3) || !toggleHidden.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(toggleHidden.waitForExistence(timeout: 5))
        toggleHidden.tap()

        // Hidden mode bypasses top status chips and shows #41
        XCTAssertTrue(app.descendants(matching: .any)["requests.hiddenModeBanner"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["requests.filter.all"].exists)
        let hiddenCard = app.buttons["requests.card.41"]
        XCTAssertTrue(hiddenCard.waitForExistence(timeout: 5))

        // Restore #41 from Detail -> auto-returns list to active
        hiddenCard.tap()
        let restoreButton = app.buttons["requests.detail.restoreButton"]
        if !restoreButton.waitForExistence(timeout: 3) || !restoreButton.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(restoreButton.waitForExistence(timeout: 5))
        restoreButton.tap()
        XCTAssertTrue(app.buttons["requests.detail.hideButton"].waitForExistence(timeout: 5))

        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["requests.filter.all"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["requests.card.41"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testRequestSortingAndBulkHideRestoreFlow() {
        let app = launchApp(appearance: "light", scenario: "admin")

        let urlField = app.textFields["connect.urlField"]
        XCTAssertTrue(urlField.waitForExistence(timeout: 5))
        urlField.tap()
        urlField.typeText("https://watch.example.com")
        app.buttons["connect.submitButton"].tap()

        let usernameField = app.textFields["login.usernameField"]
        XCTAssertTrue(usernameField.waitForExistence(timeout: 5))
        usernameField.tap()
        usernameField.typeText("admin")
        let passwordField = app.secureTextFields["login.passwordField"]
        passwordField.tap()
        passwordField.typeText("password123")
        app.buttons["login.submitButton"].tap()

        app.tabBars.buttons["Requests"].tap()
        XCTAssertTrue(app.buttons["requests.card.41"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["requests.card.42"].waitForExistence(timeout: 5))

        // Sort controls are visible and interactive
        let sortDirection = app.buttons["requests.sortDirectionButton"]
        XCTAssertTrue(sortDirection.waitForExistence(timeout: 5))
        sortDirection.tap()

        // Enter multi-select mode -> pending #42 is disabled, finished #41 is selectable
        let selectBtn = app.buttons["requests.selectModeButton"]
        XCTAssertTrue(selectBtn.waitForExistence(timeout: 5))
        selectBtn.tap()
        XCTAssertTrue(app.descendants(matching: .any)["requests.bulkToolbar"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["requests.card.42"].isEnabled)
        XCTAssertTrue(app.buttons["requests.card.41"].isEnabled)

        // Select All selects only eligible #41 -> tap Hide (1)
        app.buttons["requests.bulk.selectAllButton"].tap()
        let bulkHideBtn = app.buttons["requests.bulk.hideButton"]
        XCTAssertTrue(bulkHideBtn.waitForExistence(timeout: 5))
        XCTAssertTrue(bulkHideBtn.isEnabled)
        bulkHideBtn.tap()

        XCTAssertFalse(app.buttons["requests.card.41"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.descendants(matching: .any)["requests.feedbackBanner"].waitForExistence(timeout: 5))

        // Switch to Hidden view -> sort controls stay visible -> bulk restore #41 -> auto-returns to Active
        let toggleHidden = app.buttons["requests.toggleHiddenButton"]
        if !toggleHidden.waitForExistence(timeout: 3) || !toggleHidden.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(toggleHidden.waitForExistence(timeout: 5))
        toggleHidden.tap()

        XCTAssertTrue(app.descendants(matching: .any)["requests.hiddenModeBanner"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["requests.sortDirectionButton"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["requests.card.41"].waitForExistence(timeout: 5))

        app.buttons["requests.selectModeButton"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["requests.bulkToolbar"].waitForExistence(timeout: 5))
        app.buttons["requests.bulk.selectAllButton"].tap()
        let bulkRestoreBtn = app.buttons["requests.bulk.restoreButton"]
        XCTAssertTrue(bulkRestoreBtn.waitForExistence(timeout: 5))
        bulkRestoreBtn.tap()

        XCTAssertTrue(app.buttons["requests.filter.all"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["requests.card.41"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testDisabledEmailHidesCreateRequestEmailSectionAndRendersReadOnlyDeleteOnlyAccount() {
        let app = launchApp(appearance: "light", scenario: "user-email-disabled")

        let urlField = app.textFields["connect.urlField"]
        XCTAssertTrue(urlField.waitForExistence(timeout: 5))
        urlField.tap()
        urlField.typeText("https://watch.example.com")
        app.buttons["connect.submitButton"].tap()

        let usernameField = app.textFields["login.usernameField"]
        XCTAssertTrue(usernameField.waitForExistence(timeout: 5))
        usernameField.tap()
        usernameField.typeText("alex")
        let passwordField = app.secureTextFields["login.passwordField"]
        passwordField.tap()
        passwordField.typeText("password123")
        app.buttons["login.submitButton"].tap()

        // 1. CreateRequestSheet hides email section when emailEnabled == false
        let duneCard = app.buttons["discover.card.tt15239678"]
        XCTAssertTrue(duneCard.waitForExistence(timeout: 5))
        duneCard.tap()

        let requestBtn = app.buttons["title.requestButton"]
        XCTAssertTrue(requestBtn.waitForExistence(timeout: 5))
        requestBtn.tap()

        XCTAssertTrue(app.descendants(matching: .any)["requestSheet.root"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["requestSheet.emailSection"].exists)
        let submitBtn = app.buttons["requestSheet.submitButton"]
        XCTAssertTrue(submitBtn.isEnabled)
        submitBtn.tap()
        XCTAssertTrue(app.descendants(matching: .any)["requestSheet.summaryCard"].waitForExistence(timeout: 5))
        app.buttons["requestSheet.doneButton"].tap()

        // 2. AccountView shows disabled banner above saved emails; Add/Edit/Default disabled, Delete enabled
        app.tabBars.buttons["Account"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["account.emailDisabledBanner"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["alex@example.com"].waitForExistence(timeout: 5))

        let addBtn = app.buttons["account.addTargetButton"]
        XCTAssertTrue(addBtn.exists)
        XCTAssertFalse(addBtn.isEnabled)

        let editBtn = app.buttons["account.target.edit.1"]
        XCTAssertTrue(editBtn.exists)
        XCTAssertFalse(editBtn.isEnabled)

        let defaultToggle = app.switches["account.target.default.1"]
        XCTAssertTrue(defaultToggle.exists)
        XCTAssertFalse(defaultToggle.isEnabled)

        let deleteBtn = app.buttons["account.target.delete.1"]
        XCTAssertTrue(deleteBtn.exists)
        XCTAssertTrue(deleteBtn.isEnabled)
        deleteBtn.tap()
        let confirmDelete = app.alerts.buttons["Delete"]
        XCTAssertTrue(confirmDelete.waitForExistence(timeout: 3))
        confirmDelete.tap()
        XCTAssertTrue(app.descendants(matching: .any)["account.targetsEmptyState"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testAdminOpenSubtitlesSettingsAndSubtitlePickerFlows() {
        let app = launchApp(appearance: "dark", scenario: "admin")

        let urlField = app.textFields["connect.urlField"]
        XCTAssertTrue(urlField.waitForExistence(timeout: 5))
        urlField.tap()
        urlField.typeText("https://watch.example.com")
        app.buttons["connect.submitButton"].tap()

        let usernameField = app.textFields["login.usernameField"]
        XCTAssertTrue(usernameField.waitForExistence(timeout: 5))
        usernameField.tap()
        usernameField.typeText("admin")
        let passwordField = app.secureTextFields["login.passwordField"]
        passwordField.tap()
        passwordField.typeText("password123")
        app.buttons["login.submitButton"].tap()

        // 1. Admin -> Server Settings -> Subtitles (OpenSubtitles): Test Connection & Save
        app.tabBars.buttons["Admin"].tap()
        let settingsLink = app.buttons["admin.hub.settingsLink"]
        XCTAssertTrue(settingsLink.waitForExistence(timeout: 5))
        settingsLink.tap()

        let subtitlesLink = app.buttons["admin.settings.subtitlesLink"]
        if !subtitlesLink.isHittable { app.swipeUp() }
        XCTAssertTrue(subtitlesLink.waitForExistence(timeout: 5))
        subtitlesLink.tap()

        XCTAssertTrue(app.descendants(matching: .any)["admin.settings.subtitles.root"].waitForExistence(timeout: 5))
        let testBtn = app.buttons["admin.settings.subtitles.testButton"]
        if !testBtn.isHittable { app.swipeUp() }
        XCTAssertTrue(testBtn.waitForExistence(timeout: 5))
        testBtn.tap()
        let testResult = app.descendants(matching: .any)["admin.settings.subtitles.testResult"]
        if !testResult.waitForExistence(timeout: 3) { app.swipeUp() }
        XCTAssertTrue(testResult.waitForExistence(timeout: 5))

        let saveBtn = app.buttons["admin.settings.subtitles.saveButton"]
        XCTAssertTrue(saveBtn.waitForExistence(timeout: 5))
        saveBtn.tap()
        XCTAssertTrue(app.descendants(matching: .any)["admin.settings.subtitles.successBanner"].waitForExistence(timeout: 5))

        // 2. Discover -> Dune: Part Two -> Find Subtitles starts disabled -> Queue download with optional subtitle -> Find Subtitles enabled!
        app.tabBars.buttons["Discover"].tap()
        let duneCard = app.buttons["discover.card.tt15239678"]
        XCTAssertTrue(duneCard.waitForExistence(timeout: 5))
        duneCard.tap()

        let findSubtitlesBtn = app.buttons["title.findSubtitlesButton"]
        XCTAssertTrue(findSubtitlesBtn.waitForExistence(timeout: 5))
        XCTAssertFalse(findSubtitlesBtn.isEnabled, "Find Subtitles must be disabled before movie is in Jellyfin or downloading")

        app.buttons["title.adminDownloadButton"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["sourcePicker.root"].waitForExistence(timeout: 5))

        // Scroll to optional subtitles section in SourcePickerSheet, search, select candidate, and submit
        func scrollAboveFooter(_ element: XCUIElement, footer: XCUIElement) {
            for _ in 0..<8 {
                if element.exists && element.isHittable && element.frame.maxY < footer.frame.minY - 8 {
                    break
                }
                app.swipeUp()
            }
        }

        let submitBtn = app.buttons["sourcePicker.submitButton"]
        XCTAssertTrue(submitBtn.waitForExistence(timeout: 5))

        let subToggle = app.buttons["sourcePicker.subtitles.toggleButton"]
        scrollAboveFooter(subToggle, footer: submitBtn)
        XCTAssertTrue(subToggle.waitForExistence(timeout: 5))
        subToggle.tap()

        let subSearchBtn = app.buttons["sourcePicker.subtitles.searchButton"]
        scrollAboveFooter(subSearchBtn, footer: submitBtn)
        XCTAssertTrue(subSearchBtn.waitForExistence(timeout: 5))
        subSearchBtn.tap()

        let subCandidate = app.buttons["sourcePicker.subtitles.candidate.55101"]
        XCTAssertTrue(subCandidate.waitForExistence(timeout: 5))
        scrollAboveFooter(subCandidate, footer: submitBtn)
        subCandidate.tap()

        XCTAssertTrue(submitBtn.waitForExistence(timeout: 5))
        submitBtn.tap()
        XCTAssertTrue(app.descendants(matching: .any)["title.downloadFeedbackBanner"].waitForExistence(timeout: 5))

        // Find Subtitles should now be enabled after SourcePickerSheet refreshes targets!
        let enabledPred = NSPredicate(format: "isEnabled == true")
        expectation(for: enabledPred, evaluatedWith: findSubtitlesBtn)
        waitForExpectations(timeout: 5)
        findSubtitlesBtn.tap()

        XCTAssertTrue(app.descendants(matching: .any)["subtitlePicker.root"].waitForExistence(timeout: 5))
        let downloadSubsBtn = app.buttons["subtitlePicker.downloadButton"]
        XCTAssertTrue(downloadSubsBtn.waitForExistence(timeout: 5))
        let pickerCandidate = app.buttons["subtitlePicker.candidate.55101"]
        XCTAssertTrue(pickerCandidate.waitForExistence(timeout: 5))
        scrollAboveFooter(pickerCandidate, footer: downloadSubsBtn)
        pickerCandidate.tap()

        XCTAssertTrue(downloadSubsBtn.isEnabled)
        downloadSubsBtn.tap()
        XCTAssertTrue(app.descendants(matching: .any)["subtitlePicker.feedbackBanner"].waitForExistence(timeout: 5))
        app.buttons["subtitlePicker.closeButton"].tap()
        app.terminate()

        // 3. Non-admin user never sees Find Subtitles button
        let userApp = launchApp(appearance: "light", scenario: "user")
        let uUrl = userApp.textFields["connect.urlField"]
        XCTAssertTrue(uUrl.waitForExistence(timeout: 5))
        uUrl.tap()
        uUrl.typeText("https://watch.example.com")
        userApp.buttons["connect.submitButton"].tap()
        let uName = userApp.textFields["login.usernameField"]
        XCTAssertTrue(uName.waitForExistence(timeout: 5))
        uName.tap()
        uName.typeText("alex")
        let uPass = userApp.secureTextFields["login.passwordField"]
        uPass.tap()
        uPass.typeText("password123")
        userApp.buttons["login.submitButton"].tap()

        let matrixCard = userApp.buttons["discover.card.tt0133093"]
        XCTAssertTrue(matrixCard.waitForExistence(timeout: 5))
        matrixCard.tap()
        XCTAssertTrue(userApp.descendants(matching: .any)["title.heroCard"].waitForExistence(timeout: 5))
        XCTAssertFalse(userApp.buttons["title.findSubtitlesButton"].exists)
        userApp.terminate()
    }

    @MainActor
    func testCaptureT06VisualVerificationScreenshots() throws {
        guard let outputDirPath = ProcessInfo.processInfo.environment["BRO_WATCH_T06_SCREENSHOT_DIR"],
              !outputDirPath.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_BRO_WATCH_T06_SCREENSHOT_DIR to capture T06 screenshots.")
        }

        let outputDir = URL(fileURLWithPath: outputDirPath, isDirectory: true)
        try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

        func saveScreenshot(_ filename: String) throws {
            RunLoop.current.run(until: Date().addingTimeInterval(0.6))
            let data = XCUIScreen.main.screenshot().pngRepresentation
            try data.write(to: outputDir.appendingPathComponent(filename), options: .atomic)
        }

        for mode in ["dark", "light"] {
            let app = launchApp(appearance: mode, scenario: "admin")
            let urlField = app.textFields["connect.urlField"]
            XCTAssertTrue(urlField.waitForExistence(timeout: 5))
            urlField.tap()
            urlField.typeText("https://watch.example.com")
            app.buttons["connect.submitButton"].tap()
            let usernameField = app.textFields["login.usernameField"]
            XCTAssertTrue(usernameField.waitForExistence(timeout: 5))
            usernameField.tap()
            usernameField.typeText("admin")
            let passwordField = app.secureTextFields["login.passwordField"]
            passwordField.tap()
            passwordField.typeText("password123")
            app.buttons["login.submitButton"].tap()

            // 1. Server Settings + Subtitles Settings
            app.tabBars.buttons["Admin"].tap()
            let settingsLink = app.buttons["admin.hub.settingsLink"]
            XCTAssertTrue(settingsLink.waitForExistence(timeout: 5))
            settingsLink.tap()
            let subtitlesLink = app.buttons["admin.settings.subtitlesLink"]
            if !subtitlesLink.isHittable { app.swipeUp() }
            XCTAssertTrue(subtitlesLink.waitForExistence(timeout: 5))
            try saveScreenshot("\(mode)-settings-list.png")
            subtitlesLink.tap()
            XCTAssertTrue(app.descendants(matching: .any)["admin.settings.subtitles.root"].waitForExistence(timeout: 5))
            try saveScreenshot("\(mode)-subtitles-settings.png")

            // 2. Title Detail (The Matrix - in Jellyfin so Find Subtitles enabled) + Standalone SubtitlePickerSheet
            tapTab("Discover", in: app)
            let matrixCard = app.buttons["discover.card.tt0133093"]
            XCTAssertTrue(matrixCard.waitForExistence(timeout: 5))
            matrixCard.tap()
            let findSubBtn = app.buttons["title.findSubtitlesButton"]
            XCTAssertTrue(findSubBtn.waitForExistence(timeout: 5))
            try saveScreenshot("\(mode)-title-detail-subtitles.png")
            findSubBtn.tap()
            XCTAssertTrue(app.descendants(matching: .any)["subtitlePicker.root"].waitForExistence(timeout: 5))
            try saveScreenshot("\(mode)-subtitle-picker-movie.png")
            app.buttons["subtitlePicker.closeButton"].tap()

            // 3. SourcePickerSheet with optional subtitles expanded
            app.buttons["title.adminDownloadButton"].tap()
            XCTAssertTrue(app.descendants(matching: .any)["sourcePicker.root"].waitForExistence(timeout: 5))
            let subToggle = app.buttons["sourcePicker.subtitles.toggleButton"]
            for _ in 0..<5 where !subToggle.isHittable { app.swipeUp() }
            if subToggle.waitForExistence(timeout: 3) {
                subToggle.tap()
            }
            let subSearchBtn = app.buttons["sourcePicker.subtitles.searchButton"]
            for _ in 0..<2 where !subSearchBtn.isHittable { app.swipeUp() }
            if subSearchBtn.waitForExistence(timeout: 3) {
                subSearchBtn.tap()
                RunLoop.current.run(until: Date().addingTimeInterval(0.4))
            }
            try saveScreenshot("\(mode)-source-picker-subtitles.png")
            app.terminate()
        }
    }

    @MainActor
    func testCaptureT05VisualVerificationScreenshots() throws {
        guard let outputDirPath = ProcessInfo.processInfo.environment["BRO_WATCH_T05_SCREENSHOT_DIR"],
              !outputDirPath.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_BRO_WATCH_T05_SCREENSHOT_DIR to capture T05 screenshots.")
        }

        let outputDir = URL(fileURLWithPath: outputDirPath, isDirectory: true)
        try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

        func saveScreenshot(_ filename: String) throws {
            RunLoop.current.run(until: Date().addingTimeInterval(0.6))
            let data = XCUIScreen.main.screenshot().pngRepresentation
            try data.write(to: outputDir.appendingPathComponent(filename), options: .atomic)
        }

        for mode in ["dark", "light"] {
            // Admin flow: hide request -> capture active list with Hidden (1) toggle + hidden list + SourcePickerSheet
            let adminApp = launchApp(appearance: mode, scenario: "admin")
            let urlField = adminApp.textFields["connect.urlField"]
            XCTAssertTrue(urlField.waitForExistence(timeout: 5))
            urlField.tap()
            urlField.typeText("https://watch.example.com")
            adminApp.buttons["connect.submitButton"].tap()
            let usernameField = adminApp.textFields["login.usernameField"]
            XCTAssertTrue(usernameField.waitForExistence(timeout: 5))
            usernameField.tap()
            usernameField.typeText("admin")
            let passwordField = adminApp.secureTextFields["login.passwordField"]
            passwordField.tap()
            passwordField.typeText("password123")
            adminApp.buttons["login.submitButton"].tap()

            adminApp.tabBars.buttons["Requests"].tap()
            let severanceCard = adminApp.buttons["requests.card.41"]
            XCTAssertTrue(severanceCard.waitForExistence(timeout: 5))
            severanceCard.tap()
            let hideBtn = adminApp.buttons["requests.detail.hideButton"]
            if !hideBtn.waitForExistence(timeout: 3) || !hideBtn.isHittable { adminApp.swipeUp() }
            XCTAssertTrue(hideBtn.waitForExistence(timeout: 5))
            try saveScreenshot("\(mode)-request-detail-hide.png")
            hideBtn.tap()
            XCTAssertTrue(adminApp.buttons["requests.detail.restoreButton"].waitForExistence(timeout: 5))
            adminApp.navigationBars.buttons.element(boundBy: 0).tap()
            let toggleHidden = adminApp.buttons["requests.toggleHiddenButton"]
            XCTAssertTrue(toggleHidden.waitForExistence(timeout: 5))
            try saveScreenshot("\(mode)-requests-active-hidden-toggle.png")
            toggleHidden.tap()
            XCTAssertTrue(adminApp.descendants(matching: .any)["requests.hiddenModeBanner"].waitForExistence(timeout: 5))
            try saveScreenshot("\(mode)-requests-hidden-mode.png")
            adminApp.terminate()

            // Disabled-email user flow: Account disabled banner + CreateRequestSheet without email section
            let userApp = launchApp(appearance: mode, scenario: "user-email-disabled")
            let uUrl = userApp.textFields["connect.urlField"]
            XCTAssertTrue(uUrl.waitForExistence(timeout: 5))
            uUrl.tap()
            uUrl.typeText("https://watch.example.com")
            userApp.buttons["connect.submitButton"].tap()
            let uName = userApp.textFields["login.usernameField"]
            XCTAssertTrue(uName.waitForExistence(timeout: 5))
            uName.tap()
            uName.typeText("alex")
            let uPass = userApp.secureTextFields["login.passwordField"]
            uPass.tap()
            uPass.typeText("password123")
            userApp.buttons["login.submitButton"].tap()

            userApp.tabBars.buttons["Account"].tap()
            XCTAssertTrue(userApp.descendants(matching: .any)["account.emailDisabledBanner"].waitForExistence(timeout: 5))
            try saveScreenshot("\(mode)-account-email-disabled.png")

            userApp.tabBars.buttons["Discover"].tap()
            let duneCard = userApp.buttons["discover.card.tt15239678"]
            XCTAssertTrue(duneCard.waitForExistence(timeout: 5))
            duneCard.tap()
            let reqBtn = userApp.buttons["title.requestButton"]
            XCTAssertTrue(reqBtn.waitForExistence(timeout: 5))
            reqBtn.tap()
            XCTAssertTrue(userApp.descendants(matching: .any)["requestSheet.root"].waitForExistence(timeout: 5))
            try saveScreenshot("\(mode)-create-request-email-disabled.png")
            userApp.terminate()
        }
    }

    /// Opt-in documentation screenshot generator.
    /// Run with:
    /// `TEST_RUNNER_BRO_WATCH_SCREENSHOT_DIR="$PWD/docs/screenshots" ./scripts/check.sh -only-testing:BroWatchUITests/BroWatchUITests/testCaptureDocumentationScreenshots`
    @MainActor
    func testCaptureDocumentationScreenshots() throws {
        guard let outputDirPath = ProcessInfo.processInfo.environment["BRO_WATCH_SCREENSHOT_DIR"],
              !outputDirPath.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_BRO_WATCH_SCREENSHOT_DIR to capture documentation screenshots.")
        }

        let outputDir = URL(fileURLWithPath: outputDirPath, isDirectory: true)
        try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

        func saveScreenshot(_ filename: String) throws {
            // Brief settle for artwork/layout transitions
            RunLoop.current.run(until: Date().addingTimeInterval(0.75))
            let data = XCUIScreen.main.screenshot().pngRepresentation
            try data.write(to: outputDir.appendingPathComponent(filename), options: .atomic)
        }

        for mode in ["dark", "light"] {
            let app = launchApp(appearance: mode, scenario: "admin")

            // 1. Server Connect
            XCTAssertTrue(app.descendants(matching: .any)["connect.hero"].waitForExistence(timeout: 5))
            try saveScreenshot("\(mode)-connect.png")

            // Connect & Sign In as Admin
            let urlField = app.textFields["connect.urlField"]
            urlField.tap()
            urlField.typeText("https://watch.example.com")
            app.buttons["connect.submitButton"].tap()

            let usernameField = app.textFields["login.usernameField"]
            XCTAssertTrue(usernameField.waitForExistence(timeout: 5))
            usernameField.tap()
            usernameField.typeText("admin")
            let passwordField = app.secureTextFields["login.passwordField"]
            passwordField.tap()
            passwordField.typeText("password123")
            app.buttons["login.submitButton"].tap()

            // 2. Discover
            XCTAssertTrue(app.descendants(matching: .any)["discover.shelvesList"].waitForExistence(timeout: 5))
            let duneCard = app.buttons["discover.card.tt15239678"]
            XCTAssertTrue(duneCard.waitForExistence(timeout: 5))
            try saveScreenshot("\(mode)-discover.png")

            // 3. Title Detail
            duneCard.tap()
            XCTAssertTrue(app.descendants(matching: .any)["title.heroCard"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.descendants(matching: .any)["title.creditsCard"].waitForExistence(timeout: 5))
            try saveScreenshot("\(mode)-title.png")

            // 4. Requests
            app.tabBars.buttons["Requests"].tap()
            XCTAssertTrue(app.buttons["requests.card.42"].waitForExistence(timeout: 5))
            try saveScreenshot("\(mode)-requests.png")

            // 5. Downloads
            app.tabBars.buttons["Downloads"].tap()
            XCTAssertTrue(app.descendants(matching: .any)["downloads.card.601"].waitForExistence(timeout: 5))
            try saveScreenshot("\(mode)-downloads.png")

            // 6. Server Settings (via Admin Hub)
            app.tabBars.buttons["Admin"].tap()
            let settingsLink = app.buttons["admin.hub.settingsLink"]
            XCTAssertTrue(settingsLink.waitForExistence(timeout: 5))
            settingsLink.tap()
            XCTAssertTrue(app.buttons["admin.settings.providersLink"].waitForExistence(timeout: 5))
            try saveScreenshot("\(mode)-settings.png")
            app.navigationBars.buttons.element(boundBy: 0).tap()

            // 7. Account & Appearance (BroAppearancePicker)
            let accountLink = app.buttons["shell.admin.accountLink"]
            XCTAssertTrue(accountLink.waitForExistence(timeout: 5))
            accountLink.tap()
            let appearanceLink = app.buttons["account.appearanceLink"]
            if !appearanceLink.waitForExistence(timeout: 3) || !appearanceLink.isHittable {
                app.swipeUp()
            }
            XCTAssertTrue(appearanceLink.waitForExistence(timeout: 5))
            appearanceLink.tap()
            XCTAssertTrue(app.descendants(matching: .any)["appearance.preview"].waitForExistence(timeout: 5))
            try saveScreenshot("\(mode)-appearance.png")
            app.navigationBars.buttons.element(boundBy: 0).tap()

            // 8. Credits & Notifications (BroTableSection)
            let creditsButton = app.buttons["toolbar.creditsButton"]
            if creditsButton.waitForExistence(timeout: 3) {
                creditsButton.tap()
                XCTAssertTrue(app.descendants(matching: .any)["credits.summaryCard"].waitForExistence(timeout: 5))
                try saveScreenshot("\(mode)-credits.png")
                app.buttons["credits.doneButton"].tap()
            }
            let bellButton = app.buttons["toolbar.notificationsButton"]
            if bellButton.waitForExistence(timeout: 3) {
                bellButton.tap()
                XCTAssertTrue(app.descendants(matching: .any)["notifications.sheet"].waitForExistence(timeout: 5))
                try saveScreenshot("\(mode)-notifications.png")
                app.buttons["notifications.doneButton"].tap()
            }

            app.terminate()
        }
    }

    @MainActor
    func testAdminOpenListSettingsFlow() {
        let app = launchApp(appearance: "dark", scenario: "admin")

        let urlField = app.textFields["connect.urlField"]
        XCTAssertTrue(urlField.waitForExistence(timeout: 5))
        urlField.tap()
        urlField.typeText("https://watch.example.com")
        app.buttons["connect.submitButton"].tap()

        let usernameField = app.textFields["login.usernameField"]
        XCTAssertTrue(usernameField.waitForExistence(timeout: 5))
        usernameField.tap()
        usernameField.typeText("admin")
        let passwordField = app.secureTextFields["login.passwordField"]
        passwordField.tap()
        passwordField.typeText("password123")
        app.buttons["login.submitButton"].tap()

        app.tabBars.buttons["Admin"].tap()
        let settingsLink = app.buttons["admin.hub.settingsLink"]
        XCTAssertTrue(settingsLink.waitForExistence(timeout: 5))
        settingsLink.tap()

        let providersLink = app.buttons["admin.settings.providersLink"]
        XCTAssertTrue(providersLink.waitForExistence(timeout: 5))
        providersLink.tap()
        XCTAssertTrue(app.descendants(matching: .any)["admin.settings.providers.root"].waitForExistence(timeout: 5))

        // Inline toggle Direct URLs off and back on
        let directToggle = app.switches["admin.settings.providers.toggle.direct_url"]
        XCTAssertTrue(directToggle.waitForExistence(timeout: 5))
        directToggle.tap()
        directToggle.tap()

        // Open dynamic OpenList provider detail view
        let openlistRow = app.buttons["admin.settings.providers.row.openlist"]
        XCTAssertTrue(openlistRow.waitForExistence(timeout: 5))
        openlistRow.tap()

        XCTAssertTrue(app.descendants(matching: .any)["admin.settings.provider.root"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["admin.settings.provider.secretBadge.token"].waitForExistence(timeout: 5))
        let modePicker = app.descendants(matching: .any)["admin.settings.provider.field.downloadMode"]
        for _ in 0..<3 where !modePicker.exists || !modePicker.isHittable { app.swipeUp() }
        XCTAssertTrue(modePicker.waitForExistence(timeout: 5))

        // Test clear secret confirmation alert appears and can be cancelled
        let clearToggle = app.switches["admin.settings.provider.clearToggle.token"]
        for _ in 0..<3 where !clearToggle.exists || !clearToggle.isHittable { app.swipeDown() }
        if !clearToggle.isHittable { app.swipeUp() }
        XCTAssertTrue(clearToggle.waitForExistence(timeout: 5))
        clearToggle.tap()
        let cancelClear = app.alerts["Clear API Token?"].buttons["Cancel"]
        XCTAssertTrue(cancelClear.waitForExistence(timeout: 5))
        cancelClear.tap()

        // Test connection renders discovered drives
        let saveFooterBtn = app.buttons["admin.settings.provider.saveButton"]
        let testBtn = app.buttons["admin.settings.provider.testButton"]
        for _ in 0..<5 {
            if testBtn.exists && testBtn.isHittable && (!saveFooterBtn.exists || testBtn.frame.maxY < saveFooterBtn.frame.minY - 12) {
                break
            }
            app.swipeUp()
        }
        XCTAssertTrue(testBtn.waitForExistence(timeout: 5))
        testBtn.tap()

        let testResult = app.descendants(matching: .any)["admin.settings.provider.testResult"]
        if !testResult.waitForExistence(timeout: 3) { app.swipeUp() }
        XCTAssertTrue(testResult.waitForExistence(timeout: 5))

        // Enable custom per-provider concurrency limit
        let concurrentToggle = app.switches["admin.settings.provider.limits.concurrentToggle"]
        for _ in 0..<5 where !concurrentToggle.exists || !concurrentToggle.isHittable { app.swipeUp() }
        XCTAssertTrue(concurrentToggle.waitForExistence(timeout: 5))
        if concurrentToggle.switches.firstMatch.exists {
            concurrentToggle.switches.firstMatch.tap()
        } else {
            concurrentToggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        }
        if (concurrentToggle.value as? String) != "1" {
            concurrentToggle.tap()
        }
        let concurrentStepper = app.descendants(matching: .any)["admin.settings.provider.limits.concurrentStepper"]
        if !concurrentStepper.exists { app.swipeUp() }
        XCTAssertTrue(concurrentStepper.waitForExistence(timeout: 5))

        // Save provider settings shows success banner
        let saveBtn = app.buttons["admin.settings.provider.saveButton"]
        XCTAssertTrue(saveBtn.waitForExistence(timeout: 5))
        saveBtn.tap()
        XCTAssertTrue(app.descendants(matching: .any)["admin.settings.provider.successBanner"].waitForExistence(timeout: 5))

        // Navigate back to Server Settings -> Downloader and confirm Per-Provider Overrides card lists OpenList
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()

        let downloaderLink = app.buttons["admin.settings.downloaderLink"]
        XCTAssertTrue(downloaderLink.waitForExistence(timeout: 5))
        downloaderLink.tap()

        let openlistOverrideRow = app.buttons["admin.settings.downloader.override.openlist"]
        for _ in 0..<4 where !openlistOverrideRow.exists || !openlistOverrideRow.isHittable { app.swipeUp() }
        XCTAssertTrue(openlistOverrideRow.waitForExistence(timeout: 5))
        openlistOverrideRow.tap()
        XCTAssertTrue(app.descendants(matching: .any)["admin.settings.provider.root"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testAdminMultiSourceOpenListDirectURLsAndDirectURLRetryFlow() {
        let app = launchApp(appearance: "dark", scenario: "admin")

        let urlField = app.textFields["connect.urlField"]
        XCTAssertTrue(urlField.waitForExistence(timeout: 5))
        urlField.tap()
        urlField.typeText("https://watch.example.com")
        app.buttons["connect.submitButton"].tap()

        let usernameField = app.textFields["login.usernameField"]
        XCTAssertTrue(usernameField.waitForExistence(timeout: 5))
        usernameField.tap()
        usernameField.typeText("admin")
        let passwordField = app.secureTextFields["login.passwordField"]
        passwordField.tap()
        passwordField.typeText("password123")
        app.buttons["login.submitButton"].tap()

        // 1. Downloads tab: verify dynamic provider filter chips on Active & History + uniform badges + Direct URL retry sheet
        app.tabBars.buttons["Downloads"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["downloads.providerFilterBar"].waitForExistence(timeout: 5))
        // Uniform provider badge on active AIOStreams card #601 (V16)
        XCTAssertTrue(app.descendants(matching: .any)["downloads.providerBadge.601"].waitForExistence(timeout: 5))

        // Filter Active to OpenList (0 active) -> empty state + Show All Providers button -> restores #601
        let activeOpenListChip = app.buttons["downloads.providerFilter.openlist"]
        XCTAssertTrue(activeOpenListChip.waitForExistence(timeout: 5))
        activeOpenListChip.tap()
        XCTAssertTrue(app.descendants(matching: .any)["downloads.emptyState"].waitForExistence(timeout: 5))
        let clearFilterBtn = app.buttons["downloads.clearProviderFilterButton"]
        XCTAssertTrue(clearFilterBtn.waitForExistence(timeout: 5))
        clearFilterBtn.tap()
        XCTAssertTrue(app.descendants(matching: .any)["downloads.card.601"].waitForExistence(timeout: 5))

        // Switch to History -> filter by Direct URL -> #604 shown, #605 absent; filter by OpenList -> #605 + Extra shown
        let historySegment = app.segmentedControls["downloads.segmentPicker"].buttons.element(boundBy: 1)
        XCTAssertTrue(historySegment.waitForExistence(timeout: 5))
        historySegment.tap()

        let historyDirectChip = app.buttons["downloads.providerFilter.direct_url"]
        XCTAssertTrue(historyDirectChip.waitForExistence(timeout: 5))
        historyDirectChip.tap()
        XCTAssertTrue(app.descendants(matching: .any)["downloads.providerBadge.604"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["downloads.card.605"].exists)

        let historyOpenListChip = app.buttons["downloads.providerFilter.openlist"]
        XCTAssertTrue(historyOpenListChip.waitForExistence(timeout: 5))
        historyOpenListChip.tap()
        XCTAssertTrue(app.descendants(matching: .any)["downloads.providerBadge.605"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["downloads.extraBadge.605"].waitForExistence(timeout: 5))

        let historyAllChip = app.buttons["downloads.providerFilter.all"]
        XCTAssertTrue(historyAllChip.waitForExistence(timeout: 5))
        historyAllChip.tap()

        let directRetryBtn = app.buttons["downloads.retry.604"]
        for _ in 0..<5 where !directRetryBtn.exists || !directRetryBtn.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(directRetryBtn.waitForExistence(timeout: 5))
        directRetryBtn.tap()
        XCTAssertTrue(app.descendants(matching: .any)["downloads.retrySheet.root"].waitForExistence(timeout: 5))

        let freshURLField = app.textFields["downloads.retrySheet.urlField"]
        XCTAssertTrue(freshURLField.waitForExistence(timeout: 5))
        freshURLField.tap()
        freshURLField.typeText("https://fresh.example.com/Dune.Part.Two.2024.mp4")
        app.buttons["downloads.retrySheet.submitButton"].tap()

        // Retry sheet closes and switches to Active where #604 is now queued
        XCTAssertTrue(app.descendants(matching: .any)["downloads.card.604"].waitForExistence(timeout: 5))

        // 2. Discover -> Dune: Part Two -> SourcePickerSheet -> OpenList browse + Episode Mapper submit
        tapTab("Discover", in: app)
        let duneCard = app.buttons["discover.card.tt15239678"]
        XCTAssertTrue(duneCard.waitForExistence(timeout: 5))
        duneCard.tap()

        let adminDownloadBtn = app.buttons["title.adminDownloadButton"]
        XCTAssertTrue(adminDownloadBtn.waitForExistence(timeout: 5))
        adminDownloadBtn.tap()
        XCTAssertTrue(app.descendants(matching: .any)["sourcePicker.root"].waitForExistence(timeout: 5))

        XCTAssertTrue(app.descendants(matching: .any)["sourcePicker.providerBar"].waitForExistence(timeout: 5))
        let openListChip = app.buttons["sourcePicker.providerChip.openlist"]
        XCTAssertTrue(openListChip.waitForExistence(timeout: 5))
        openListChip.tap()

        XCTAssertTrue(app.descendants(matching: .any)["openlistBrowser.root"].waitForExistence(timeout: 5))
        let baiduDir = app.buttons["openlistBrowser.dir.baidu"]
        XCTAssertTrue(baiduDir.waitForExistence(timeout: 5))
        baiduDir.tap()

        let moviesDir = app.buttons["openlistBrowser.dir.Movies"]
        XCTAssertTrue(moviesDir.waitForExistence(timeout: 5))
        moviesDir.tap()

        let selectVideosAndSubs = app.buttons["openlistBrowser.selectVideosAndSubsButton"]
        XCTAssertTrue(selectVideosAndSubs.waitForExistence(timeout: 5))
        selectVideosAndSubs.tap()

        let proceedOpenList = app.buttons["openlistBrowser.proceedButton"]
        for _ in 0..<4 where !proceedOpenList.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(proceedOpenList.waitForExistence(timeout: 5))
        proceedOpenList.tap()

        XCTAssertTrue(app.descendants(matching: .any)["externalMapper.root"].waitForExistence(timeout: 5))
        let mapperSubmitBtn = app.buttons["externalMapper.submitButton"]
        for _ in 0..<5 where !mapperSubmitBtn.exists || !mapperSubmitBtn.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(mapperSubmitBtn.waitForExistence(timeout: 5))
        XCTAssertTrue(mapperSubmitBtn.isEnabled)
        mapperSubmitBtn.tap()

        XCTAssertTrue(app.descendants(matching: .any)["title.downloadFeedbackBanner"].waitForExistence(timeout: 5))

        // 3. Re-open SourcePickerSheet -> Direct URLs provider chip -> extensionless warning -> explicit Probe URLs -> Map -> Submit
        adminDownloadBtn.tap()
        XCTAssertTrue(app.descendants(matching: .any)["sourcePicker.root"].waitForExistence(timeout: 5))
        let directUrlChip = app.buttons["sourcePicker.providerChip.direct_url"]
        XCTAssertTrue(directUrlChip.waitForExistence(timeout: 5))
        directUrlChip.tap()

        XCTAssertTrue(app.descendants(matching: .any)["directUrls.root"].waitForExistence(timeout: 5))
        let urlsEditor = app.textViews["directUrls.textEditor"]
        XCTAssertTrue(urlsEditor.waitForExistence(timeout: 5))
        urlsEditor.tap()
        urlsEditor.typeText("https://cdn.example.com/dl/noext")

        let warning = app.descendants(matching: .any)["directUrls.missingExtensionWarning"]
        for _ in 0..<3 where !warning.exists {
            app.swipeUp()
        }
        XCTAssertTrue(warning.waitForExistence(timeout: 5))

        let probeBtn = app.buttons["directUrls.probeButton"]
        for _ in 0..<3 where !probeBtn.isHittable {
            app.swipeDown()
        }
        XCTAssertTrue(probeBtn.waitForExistence(timeout: 5))
        probeBtn.tap()

        let directProceedBtn = app.buttons["directUrls.proceedButton"]
        for _ in 0..<4 where !directProceedBtn.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(directProceedBtn.waitForExistence(timeout: 5))
        directProceedBtn.tap()

        XCTAssertTrue(app.descendants(matching: .any)["externalMapper.root"].waitForExistence(timeout: 5))
        for _ in 0..<5 where !mapperSubmitBtn.exists || !mapperSubmitBtn.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(mapperSubmitBtn.waitForExistence(timeout: 5))
        XCTAssertTrue(mapperSubmitBtn.isEnabled)
        mapperSubmitBtn.tap()
        XCTAssertTrue(app.descendants(matching: .any)["title.downloadFeedbackBanner"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testTabBarMinimizesOnScrollDownAndExpandsForAdminAndStandardUser() {
        let collapsedPredicate = NSPredicate(format: "value == %@", "Collapsed")

        // 1. Standard user (3 tabs: Discover, Requests, Account) in Light mode
        let userApp = launchApp(appearance: "light", scenario: "user")
        let userUrlField = userApp.textFields["connect.urlField"]
        XCTAssertTrue(userUrlField.waitForExistence(timeout: 5))
        userUrlField.tap()
        userUrlField.typeText("https://watch.example.com")
        userApp.buttons["connect.submitButton"].tap()

        let userUsernameField = userApp.textFields["login.usernameField"]
        XCTAssertTrue(userUsernameField.waitForExistence(timeout: 5))
        userUsernameField.tap()
        userUsernameField.typeText("alex")
        let userPasswordField = userApp.secureTextFields["login.passwordField"]
        userPasswordField.tap()
        userPasswordField.typeText("password123")
        userApp.buttons["login.submitButton"].tap()

        XCTAssertTrue(userApp.tabBars.buttons["Discover"].waitForExistence(timeout: 5))
        XCTAssertTrue(userApp.tabBars.buttons["Requests"].exists)
        XCTAssertTrue(userApp.tabBars.buttons["Account"].exists)
        XCTAssertFalse(userApp.tabBars.buttons["Downloads"].exists)
        XCTAssertFalse(userApp.tabBars.buttons["Admin"].exists)

        // Wait for Requests pending badge to load before collapsing
        let userRequestsTab = userApp.tabBars.buttons["Requests"]
        let userBadgePredicate = NSPredicate(format: "value CONTAINS %@", "item")
        expectation(for: userBadgePredicate, evaluatedWith: userRequestsTab)
        waitForExpectations(timeout: 5)
        let userInitialRequestsBadge = userRequestsTab.value as? String

        // Switch to Account tab (tall scrollable view in standard-user shell) and scroll down to collapse tab bar
        userApp.tabBars.buttons["Account"].tap()
        XCTAssertTrue(userApp.descendants(matching: .any)["account.emailTargetsCard"].waitForExistence(timeout: 5))
        for _ in 0..<4 where !userApp.tabBars.buttons.matching(collapsedPredicate).firstMatch.exists {
            userApp.swipeUp()
        }
        let userCollapsedPill = userApp.tabBars.buttons.matching(collapsedPredicate).firstMatch
        XCTAssertTrue(
            userCollapsedPill.waitForExistence(timeout: 3),
            "Expected standard-user tab bar to minimize on scroll down"
        )
        XCTAssertEqual(userCollapsedPill.label, "Account")

        // Tapping collapsed pill re-expands tab bar with Requests badge intact
        userCollapsedPill.tap()
        XCTAssertTrue(userApp.tabBars.buttons["Discover"].waitForExistence(timeout: 5))
        XCTAssertTrue(userApp.tabBars.buttons["Requests"].exists)
        XCTAssertTrue(userApp.tabBars.buttons["Account"].exists)
        XCTAssertEqual(userApp.tabBars.buttons["Requests"].value as? String, userInitialRequestsBadge)

        // Scrolling down collapses again, and scrolling up re-expands
        for _ in 0..<4 where !userApp.tabBars.buttons.matching(collapsedPredicate).firstMatch.exists {
            userApp.swipeUp()
        }
        XCTAssertTrue(userApp.tabBars.buttons.matching(collapsedPredicate).firstMatch.waitForExistence(timeout: 3))
        for _ in 0..<4 where !userApp.tabBars.buttons["Discover"].exists {
            userApp.swipeDown()
        }
        XCTAssertTrue(userApp.tabBars.buttons["Discover"].waitForExistence(timeout: 5))
        XCTAssertTrue(userApp.tabBars.buttons["Requests"].exists)
        XCTAssertEqual(userApp.tabBars.buttons["Requests"].value as? String, userInitialRequestsBadge)
        userApp.terminate()

        // 2. Admin (4 tabs: Discover, Requests, Downloads, Admin) in Dark mode
        let adminApp = launchApp(appearance: "dark", scenario: "admin")
        let adminUrlField = adminApp.textFields["connect.urlField"]
        XCTAssertTrue(adminUrlField.waitForExistence(timeout: 5))
        adminUrlField.tap()
        adminUrlField.typeText("https://watch.example.com")
        adminApp.buttons["connect.submitButton"].tap()

        let adminUsernameField = adminApp.textFields["login.usernameField"]
        XCTAssertTrue(adminUsernameField.waitForExistence(timeout: 5))
        adminUsernameField.tap()
        adminUsernameField.typeText("admin")
        let adminPasswordField = adminApp.secureTextFields["login.passwordField"]
        adminPasswordField.tap()
        adminPasswordField.typeText("12345")
        adminApp.buttons["login.submitButton"].tap()

        XCTAssertTrue(adminApp.tabBars.buttons["Discover"].waitForExistence(timeout: 5))
        XCTAssertTrue(adminApp.tabBars.buttons["Requests"].exists)
        XCTAssertTrue(adminApp.tabBars.buttons["Downloads"].exists)
        XCTAssertTrue(adminApp.tabBars.buttons["Admin"].exists)
        XCTAssertFalse(adminApp.tabBars.buttons["Account"].exists)

        // Wait for both Requests and Downloads badges to populate
        let adminRequestsTab = adminApp.tabBars.buttons["Requests"]
        let adminDownloadsTab = adminApp.tabBars.buttons["Downloads"]
        expectation(for: userBadgePredicate, evaluatedWith: adminRequestsTab)
        expectation(for: userBadgePredicate, evaluatedWith: adminDownloadsTab)
        waitForExpectations(timeout: 5)
        let adminInitialRequestsBadge = adminRequestsTab.value as? String
        let adminInitialDownloadsBadge = adminDownloadsTab.value as? String

        // Switch to Downloads -> History (tall scrollable list), collapse on scroll down
        adminDownloadsTab.tap()
        let historySegment = adminApp.segmentedControls["downloads.segmentPicker"].buttons.element(boundBy: 1)
        XCTAssertTrue(historySegment.waitForExistence(timeout: 5))
        historySegment.tap()
        XCTAssertTrue(adminApp.descendants(matching: .any)["downloads.card.602"].waitForExistence(timeout: 5))

        for _ in 0..<4 where !adminApp.tabBars.buttons.matching(collapsedPredicate).firstMatch.exists {
            adminApp.swipeUp()
        }
        let adminCollapsedPill = adminApp.tabBars.buttons.matching(collapsedPredicate).firstMatch
        XCTAssertTrue(
            adminCollapsedPill.waitForExistence(timeout: 3),
            "Expected admin Downloads tab bar to minimize on scroll down"
        )
        XCTAssertEqual(adminCollapsedPill.label, "Downloads")

        // Tap collapsed pill -> all 4 admin tabs re-appear with both badges intact
        adminCollapsedPill.tap()
        XCTAssertTrue(adminApp.tabBars.buttons["Discover"].waitForExistence(timeout: 5))
        XCTAssertTrue(adminApp.tabBars.buttons["Requests"].exists)
        XCTAssertTrue(adminApp.tabBars.buttons["Downloads"].exists)
        XCTAssertTrue(adminApp.tabBars.buttons["Admin"].exists)
        XCTAssertEqual(adminApp.tabBars.buttons["Requests"].value as? String, adminInitialRequestsBadge)
        XCTAssertEqual(adminApp.tabBars.buttons["Downloads"].value as? String, adminInitialDownloadsBadge)

        // Scroll down -> scroll up re-expands admin tab bar cleanly
        for _ in 0..<4 where !adminApp.tabBars.buttons.matching(collapsedPredicate).firstMatch.exists {
            adminApp.swipeUp()
        }
        XCTAssertTrue(adminApp.tabBars.buttons.matching(collapsedPredicate).firstMatch.waitForExistence(timeout: 3))
        for _ in 0..<4 where !adminApp.tabBars.buttons["Discover"].exists {
            adminApp.swipeDown()
        }
        XCTAssertTrue(adminApp.tabBars.buttons["Discover"].waitForExistence(timeout: 5))
        XCTAssertEqual(adminApp.tabBars.buttons["Requests"].value as? String, adminInitialRequestsBadge)
        XCTAssertEqual(adminApp.tabBars.buttons["Downloads"].value as? String, adminInitialDownloadsBadge)
    }
}
