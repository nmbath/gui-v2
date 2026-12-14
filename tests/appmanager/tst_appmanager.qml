/*
** Copyright (C) 2026 Victron Energy B.V.
** See LICENSE.txt for license information.
*/

import QtQuick
import QtTest
import Victron.VenusOS

// Tests AppManager: the values that it reads from venus-extension-manager, and the requests that it
// writes. Also tests when the review page lets the user confirm. The tests set the values on the
// mock backend, at the paths that venus-extension-manager publishes. AppManagerImpl, the mock
// venus-extension-manager, replies to the requests.
TestCase {
	id: root

	readonly property string serviceUid: BackendConnection.serviceUidForType("extensionmanager")
	property AppManager appManager
	property var addedApps: []
	property var addedPartnerPacks: []

	name: "AppManagerTest"
	when: windowShown
	// TestCase is invisible, so a child cannot take active focus. The key navigation test needs that.
	visible: true

	function setAppManagerValue(path, value) {
		MockManager.setValue(serviceUid + path, value)
	}

	function appManagerValue(path) {
		return MockManager.value(serviceUid + path)
	}

	function toastTexts() {
		const texts = []
		for (let i = 0; i < ToastModel.rowCount(); ++i) {
			texts.push(ToastModel.data(ToastModel.index(i, 0), ToastModel.ToastRoles.Description))
		}
		return texts
	}

	// Publishes a session, as this GUI's own.
	function setOwnSession(sessionId, action, state) {
		appManager.ownSessionId = sessionId
		setAppManagerValue("/FileExchange/Session/Id", sessionId)
		setAppManagerValue("/FileExchange/Session/Action", action)
		setAppManagerValue("/FileExchange/Session/State", state)
	}

	// cleanup() removes the apps that this adds. A corrupt app has an empty AppName.
	function addApp(appId, appName) {
		setAppManagerValue("/GxApps/" + appId + "/AppName", appName ?? "")
		addedApps.push(appId)
	}

	// cleanup() removes the partner packs that this adds.
	function addPartnerPack(appId, appName) {
		setAppManagerValue("/GxPartnerPack/" + appId + "/AppName", appName)
		addedPartnerPacks.push(appId)
	}

	function appNames() {
		const names = []
		for (let i = 0; i < appsInstantiator.count; ++i) {
			names.push(appsInstantiator.objectAt(i)?.name)
		}
		return names
	}

	Component {
		id: appManagerComponent

		AppManager {}
	}

	Component {
		id: pageComponent

		Item {}
	}

	Component {
		id: appsPageComponent

		PageSettingsApps {}
	}

	Component {
		id: reviewPageComponent

		PageSettingsAppReview {
			width: Theme.geometry_screen_width
			height: Theme.geometry_screen_height
		}
	}

	Component {
		id: appPageComponent

		PageSettingsApp {
			width: Theme.geometry_screen_width
			height: Theme.geometry_screen_height
		}
	}

	Component {
		id: uploadButtonComponent

		AppUploadButton {
			width: Theme.geometry_screen_width
			text: "Add app"
			secondaryText: "Add"
			available: true
		}
	}

	Component {
		id: removeDialogComponent

		// The test sets appManager when it creates the dialog, instead of binding it, so that the
		// dialog does not get null when cleanup() clears root.appManager before the dialog is
		// destroyed.
		AppRemoveDialog {
			appId: "RemoveApp"
			appTitle: "Remove App"
		}
	}

	// Stands in for MainView, with the properties that the pages use.
	Item {
		id: mockMainView

		property Item currentPage
		property bool animating
		property bool allowPageAnimations
	}

	// Stands in for PageManager. The pages that the Apps page pushes are kept above it, as on the
	// page stack.
	QtObject {
		id: mockPageManager

		property var pages: []

		function pushPage(url, properties) {
			const component = url === "/pages/settings/PageSettingsAppReview.qml" ? reviewPageComponent
					: url === "/pages/settings/PageSettingsApp.qml" ? appPageComponent
					: null
			const page = component.createObject(root, properties)
			pages = pages.concat([page])
			mockMainView.currentPage = page
			return page
		}

		// Pops the page, and the pages above it.
		function popToAbovePage(page) {
			const index = pages.indexOf(page)
			const popped = pages.slice(index).reverse()
			pages = pages.slice(0, index)
			mockMainView.currentPage = pages[pages.length - 1] ?? null
			for (const poppedPage of popped) {
				poppedPage.destroy()
			}
		}
	}

	Component {
		id: dialogLayerComponent

		DialogLayer {}
	}

	Instantiator {
		id: appsInstantiator

		model: root.appManager ? root.appManager.appsModel : null
		delegate: QtObject {
			required property VeQItem item
			readonly property string uid: item.itemParent().uid
			readonly property string name: uid.substring(uid.lastIndexOf("/") + 1)
		}
	}

	SignalSpy {
		id: refusedSpy

		target: root.appManager
		signalName: "requestRefused"
	}

	SignalSpy {
		id: appAddedSpy

		target: root.appManager
		signalName: "appAdded"
	}

	function initTestCase() {
		// Services.ready waits for the mock setup, which creates AppManagerImpl.
		tryVerify(function() { return Services.ready && !!Services.platform && !!Services.settings }, 20000)
	}

	function init() {
		setAppManagerValue("/Mode", VenusOS.AppManager_Mode_Normal)
		setAppManagerValue("/FileExchange/Session/Id", "")
		setAppManagerValue("/FileExchange/Session/Action", "")
		setAppManagerValue("/FileExchange/Session/State", VenusOS.FileExchange_State_Idle)
		setAppManagerValue("/FileExchange/Session/Review", "")
		setAppManagerValue("/FileExchange/Session/ErrorCode", 0)
		setAppManagerValue("/FileExchange/Session/CanConfirm", 0)
		setAppManagerValue("/FileExchange/Session/CanCancel", 0)
		setAppManagerValue("/FileExchange/Session/Transfer/CapabilityRef", "")
		setAppManagerValue("/FileExchange/Session/Transfer/Filename", "")
		setAppManagerValue("/FileExchange/ControlRequest", "")
		setAppManagerValue("/FileExchange/KeepAlive", "")
		setAppManagerValue("/FileExchange/Actions/app_install/Available", 1)
		setAppManagerValue("/FileExchange/Actions/app_update/Available", 1)
		appManager = appManagerComponent.createObject(root)
		refusedSpy.clear()
		appAddedSpy.clear()
	}

	function cleanup() {
		for (const appId of addedApps) {
			MockManager.removeValue(serviceUid + "/GxApps/" + appId)
		}
		addedApps = []
		for (const appId of addedPartnerPacks) {
			MockManager.removeValue(serviceUid + "/GxPartnerPack/" + appId)
		}
		addedPartnerPacks = []
		appManager.destroy()
		appManager = null
		Global.allPagesLoaded = false
		while (ToastModel.count > 0) {
			ToastModel.removeFirst()
		}
	}

	function test_versionAtLeast_data() {
		return [
			{ tag: "same", version: "3.90", minimum: "3.90", expected: true },
			{ tag: "newer", version: "v3.90", minimum: "3.70", expected: true },
			{ tag: "older", version: "3.60", minimum: "v3.70", expected: false },
			{ tag: "numbers, not text", version: "3.100", minimum: "3.90", expected: true },
			{ tag: "beta counts as release", version: "v3.70~20", minimum: "3.70", expected: true },
			{ tag: "fewer numbers", version: "4", minimum: "3.90", expected: true },
			{ tag: "unreadable", version: "unknown", minimum: "3.90", expected: true },
		]
	}

	function test_versionAtLeast(data) {
		compare(appManager.versionAtLeast(data.version, data.minimum), data.expected)
	}

	function test_isCompatible() {
		MockManager.setValue(Services.platform.serviceUid + "/Firmware/Installed/Version", "v3.70~20")
		compare(appManager.firmwareVersion, "v3.70~20")
		compare(appManager.isCompatible("v3.60"), true)
		compare(appManager.isCompatible("v3.70"), true)
		compare(appManager.isCompatible("v3.80"), false)
		compare(appManager.isCompatible(""), true)
	}

	function test_formatSize_data() {
		return [
			{ tag: "bytes", bytes: 999, expected: "999 B" },
			{ tag: "one kilobyte", bytes: 1000, expected: "1.0 kB" },
			{ tag: "kilobytes", bytes: 1536, expected: "1.5 kB" },
			{ tag: "megabytes", bytes: 1258291, expected: "1.3 MB" },
			{ tag: "gigabytes", bytes: 2147483648, expected: "2.1 GB" },
			{ tag: "below 1000 kB when rounded", bytes: 999949, expected: "999.9 kB" },
			{ tag: "1000 kB when rounded", bytes: 999950, expected: "1.0 MB" },
			{ tag: "1000 MB when rounded", bytes: 999999950, expected: "1.0 GB" },
		]
	}

	function test_formatSize(data) {
		compare(appManager.formatSize(data.bytes), data.expected)
	}

	function test_isVictronCompany_data() {
		return [
			{ tag: "Victron Energy", company: "Victron Energy", expected: true },
			{ tag: "case and spaces", company: " victron ENERGY ", expected: true },
			{ tag: "other company", company: "Acme Marine Electronics", expected: false },
			{ tag: "no company", company: undefined, expected: false },
		]
	}

	function test_isVictronCompany(data) {
		compare(appManager.isVictronCompany(data.company), data.expected)
	}

	function test_parseReview() {
		compare(appManager.parseReview(""), null)
		compare(appManager.parseReview("null"), null)

		const review = appManager.parseReview(JSON.stringify({
			"AppName": "Acme Boats",
			"Version": "2.1.0",
			"appSize": "1258291",
			"Components": "3",
			"Company": 42
		}))
		compare(review.AppName, "Acme Boats")
		compare(review.Version, "2.1.0")
		compare(review.appSize, 1258291)
		compare(review.Components, 3)
		// A value of the wrong type, or a missing value, is empty.
		compare(review.Company, "")
		compare(review.installedVersion, "")
	}

	function test_websiteUrl_data() {
		return [
			{ tag: "empty", website: "", expected: "" },
			{ tag: "host", website: "acme-marine.example", expected: "https://acme-marine.example" },
			{ tag: "http", website: "http://acme.example/help", expected: "http://acme.example/help" },
			{ tag: "host and port", website: "acme.example:8080/help", expected: "https://acme.example:8080/help" },
			{ tag: "email", website: "help@acme.example", expected: "" },
			{ tag: "other scheme", website: "javascript:alert(1)", expected: "" },
			{ tag: "quote", website: "https://acme.example/\"x", expected: "" },
			{ tag: "space", website: "https://acme.example/a b", expected: "" },
		]
	}

	function test_websiteUrl(data) {
		compare(appManager.websiteUrl(data.website), data.expected)
	}

	function test_appsSortedByTitle() {
		addApp("zulu", "Alpha app")
		addApp("alpha", "Zulu app")
		// A corrupt app has an empty AppName, so it is sorted by its AppId.
		addApp("middle")
		tryCompare(appsInstantiator, "count", 3)
		tryVerify(function() { return JSON.stringify(appNames()) === JSON.stringify(["zulu", "middle", "alpha"]) },
				1000, "apps: " + JSON.stringify(appNames()))
	}

	function test_startInstall() {
		verify(appManager.canStartInstall)
		appManager.startInstall()
		const request = JSON.parse(appManagerValue("/FileExchange/Request"))
		compare(request.action, "app-install")
		compare(JSON.stringify(request.parameters), "{}")
		verify(request.requestId.length > 0)

		tryCompare(appManager, "requestPending", false)
		compare(refusedSpy.count, 0)
		verify(appManager.sessionId.length > 0)
		compare(appManager.ownSessionId, appManager.sessionId)
		compare(appManager.isOwnSession, true)
		compare(appManager.ownSessionStarting, false)
		compare(appManager.isAppSession, true)
		compare(appManager.isUpdate, false)
		compare(appManager.sessionActive, true)
		compare(appManager.canStartInstall, false)

		const sessionId = appManager.sessionId
		appManager.cancel()
		const control = JSON.parse(appManagerValue("/FileExchange/ControlRequest"))
		compare(control.sessionId, sessionId)
		compare(control.command, "cancel")
		compare(appManager.sessionState, VenusOS.FileExchange_State_Cancelled)
		compare(appManager.sessionEnded, true)

		// This GUI's own session is dismissed when it has ended.
		tryCompare(appManager, "sessionState", VenusOS.FileExchange_State_Idle)
		const dismiss = JSON.parse(appManagerValue("/FileExchange/ControlRequest"))
		compare(dismiss.sessionId, sessionId)
		compare(dismiss.command, "dismiss")
		compare(appManager.sessionId, "")
		compare(refusedSpy.count, 0)
	}

	function test_startRefused() {
		setAppManagerValue("/Mode", VenusOS.AppManager_Mode_SafeMode)
		compare(appManager.canStartUpdate, false)
		appManager.startUpdate("AcmeBoats")
		const request = JSON.parse(appManagerValue("/FileExchange/Request"))
		compare(request.action, "app-update")
		compare(request.parameters.name, "AcmeBoats")

		tryCompare(refusedSpy, "count", 1)
		compare(refusedSpy.signalArguments[0][0], VenusOS.AppManager_Error_SafeMode)
		compare(appManager.requestPending, false)
		compare(appManager.ownSessionId, "")
		// The toast does not need the Apps page, as the reply may come after the page has closed.
		compare(toastTexts(), [appManager.errorText(VenusOS.AppManager_Error_SafeMode)])
	}

	function test_otherSession() {
		const appsPage = appsPageComponent.createObject(root)
		try {
			// A session that another GUI started.
			setAppManagerValue("/FileExchange/Session/Id", "other-session")
			setAppManagerValue("/FileExchange/Session/Action", "app-update")
			setAppManagerValue("/FileExchange/Session/CanConfirm", 1)
			setAppManagerValue("/FileExchange/Session/CanCancel", 1)
			setAppManagerValue("/FileExchange/Session/State", VenusOS.FileExchange_State_Review)
			compare(appManager.isOwnSession, false)
			compare(appManager.isUpdate, true)
			compare(appManager.canStartInstall, false)
			compare(appsPage.sessionShown, false)
			compare(appsPage.unavailableText(false), qsTrId("pagesettingsapps_other_session"))

			// Only the GUI that started the session acts on it.
			appManager.confirm()
			appManager.cancel()
			compare(appManagerValue("/FileExchange/ControlRequest"), "")
			compare(appManager.isOwnSession, false)

			// Until the other GUI dismisses its ended session, a new one cannot be started.
			setAppManagerValue("/FileExchange/Session/State", VenusOS.FileExchange_State_Cancelled)
			wait(50)
			compare(appManager.sessionState, VenusOS.FileExchange_State_Cancelled)
			compare(appManagerValue("/FileExchange/ControlRequest"), "")
			compare(appsPage.unavailableText(false), qsTrId("pagesettingsapps_busy"))
			compare(refusedSpy.count, 0)
		} finally {
			appsPage.destroy()
		}
	}

	function test_keepAlive() {
		// Another GUI's session is not kept alive by this GUI.
		setAppManagerValue("/FileExchange/Session/Id", "other-session")
		setAppManagerValue("/FileExchange/Session/Action", "app-install")
		setAppManagerValue("/FileExchange/Session/State", VenusOS.FileExchange_State_Waiting)
		compare(appManagerValue("/FileExchange/KeepAlive"), "")
		compare(appManager._keepAliveTimer.running, false)

		// This GUI's own session is kept alive at once, and then every second, while it waits for
		// the file.
		setOwnSession("own-session", "app-install", VenusOS.FileExchange_State_Waiting)
		const first = appManagerValue("/FileExchange/KeepAlive")
		compare(JSON.parse(first).sessionId, "own-session")
		tryVerify(function() { return root.appManagerValue("/FileExchange/KeepAlive") !== first }, 2000)
		compare(JSON.parse(appManagerValue("/FileExchange/KeepAlive")).sessionId, "own-session")

		// While the file is received, the file keeps the session alive.
		setAppManagerValue("/FileExchange/Session/State", VenusOS.FileExchange_State_Receiving)
		compare(appManager._keepAliveTimer.running, false)
		setAppManagerValue("/FileExchange/Session/State", VenusOS.FileExchange_State_Review)
		compare(appManager._keepAliveTimer.running, true)
		setAppManagerValue("/FileExchange/Session/State", VenusOS.FileExchange_State_Processing)
		compare(appManager._keepAliveTimer.running, false)
	}

	function test_replyTakenWhenSequenceChanges() {
		// The reply is published before the request is known, such as when the reply comes
		// before its sequence. It is taken when the sequence changes.
		setAppManagerValue("/FileExchange/RequestReply",
				JSON.stringify({ "requestId": "sequence-request", "result": 1, "sessionId": "sequence-session" }))
		compare(appManager.ownSessionId, "")
		appManager._requestIds = ["sequence-request"]
		appManager._requestPending = true
		setAppManagerValue("/FileExchange/RequestSequence", (appManagerValue("/FileExchange/RequestSequence") ?? 0) + 1)
		compare(appManager.ownSessionId, "sequence-session")
		compare(appManager.requestPending, false)
	}

	function test_sessionReview() {
		setAppManagerValue("/FileExchange/Session/Id", "other-session")
		setAppManagerValue("/FileExchange/Session/Action", "app-install")
		setAppManagerValue("/FileExchange/Session/Review", JSON.stringify({ "AppName": "Acme Boats" }))
		setAppManagerValue("/FileExchange/Session/State", VenusOS.FileExchange_State_Review)
		compare(appManager.sessionReview.AppName, "Acme Boats")

		// The review is kept while the session lasts, after venus-extension-manager clears it.
		setAppManagerValue("/FileExchange/Session/State", VenusOS.FileExchange_State_Processing)
		setAppManagerValue("/FileExchange/Session/Review", "")
		compare(appManager.review, null)
		compare(appManager.sessionReview.AppName, "Acme Boats")

		setAppManagerValue("/FileExchange/Session/Id", "next-session")
		compare(appManager.sessionReview, null)
	}

	function test_lateReply() {
		// The mock replies to a start request at once, so a request that it has not seen is made
		// to wait for its reply, and to time out.
		appManager._requestIds = ["late-request"]
		appManager._requestPending = true
		appManager._requestTimeout.interval = 10
		appManager._requestTimeout.restart()
		compare(appManager.requestPending, true)
		compare(appManager.canStartInstall, false)
		tryCompare(appManager, "requestPending", false)
		compare(appManager.canStartInstall, true)

		// The user tries again, and venus-extension-manager refuses the new request.
		setAppManagerValue("/Mode", VenusOS.AppManager_Mode_SafeMode)
		appManager.startInstall()
		tryCompare(refusedSpy, "count", 1)
		compare(appManager.requestPending, false)

		// A reply to the first request that comes after the time-out, and after the new request,
		// is still handled.
		setAppManagerValue("/FileExchange/Session/Id", "late-session")
		setAppManagerValue("/FileExchange/Session/Action", "app-install")
		setAppManagerValue("/FileExchange/Session/State", VenusOS.FileExchange_State_Preparing)
		compare(appManager.isOwnSession, false)
		setAppManagerValue("/FileExchange/RequestReply",
				JSON.stringify({ "requestId": "late-request", "result": 1, "sessionId": "late-session" }))
		compare(appManager.ownSessionId, "late-session")
		compare(appManager.isOwnSession, true)
		compare(refusedSpy.count, 1)
	}

	function test_lateReplyWhileNewRequestPending() {
		appManager._requestIds = ["older-request", "newer-request"]
		appManager._requestPending = true
		setAppManagerValue("/FileExchange/RequestReply",
				JSON.stringify({ "requestId": "older-request", "result": 1, "sessionId": "older-session" }))
		compare(appManager.ownSessionId, "older-session")
		compare(appManager.requestPending, true)
		compare(appManager._requestIds, ["newer-request"])
	}

	function test_lateReplyAfterNewerRequestSucceeded() {
		appManager._requestIds = ["first-request", "second-request"]
		appManager._requestPending = true
		setAppManagerValue("/FileExchange/RequestReply",
				JSON.stringify({ "requestId": "second-request", "result": 1, "sessionId": "second-session" }))
		compare(appManager.ownSessionId, "second-session")
		compare(appManager.requestPending, false)
		compare(appManager._requestIds, [])

		// A reply to the older request that comes later does not replace the newer session.
		setAppManagerValue("/FileExchange/RequestReply",
				JSON.stringify({ "requestId": "first-request", "result": 1, "sessionId": "first-session" }))
		compare(appManager.ownSessionId, "second-session")
	}

	function test_lateRefusal() {
		function refuse(requestId) {
			root.setAppManagerValue("/FileExchange/RequestReply",
					JSON.stringify({ "requestId": requestId, "result": 0, "errorCode": VenusOS.AppManager_Error_Busy }))
		}
		appManager._requestIds = ["first-request", "second-request", "third-request"]
		appManager._lastRequestId = "third-request"
		appManager._requestPending = true

		// The refusal of an older request, while the newest request waits for its reply, is only
		// logged.
		refuse("first-request")
		compare(refusedSpy.count, 0)
		compare(appManager.requestPending, true)
		compare(appManager._requestIds, ["second-request", "third-request"])

		// The refusal of the newest request is handled. The refusal of an older request that
		// comes after it is only logged.
		refuse("third-request")
		compare(refusedSpy.count, 1)
		compare(appManager.requestPending, false)
		refuse("second-request")
		compare(refusedSpy.count, 1)
		compare(appManager._requestIds, [])
	}

	function test_unusedSessionDismissed_data() {
		return [
			{ tag: "active", state: VenusOS.FileExchange_State_Waiting, canCancel: 1 },
			{ tag: "ended", state: VenusOS.FileExchange_State_Cancelled, canCancel: 0 },
		]
	}

	// In a browser, a session whose file is no longer chosen is not this GUI's own, but this GUI
	// still dismisses it, so that another session can be started.
	function test_unusedSessionDismissed(data) {
		setAppManagerValue("/FileExchange/Session/Id", "unused-session")
		setAppManagerValue("/FileExchange/Session/Action", "app-install")
		setAppManagerValue("/FileExchange/Session/CanCancel", data.canCancel)
		setAppManagerValue("/FileExchange/Session/State", data.state)
		appManager._cancelUnusedSession("unused-session")
		tryCompare(appManager, "sessionState", VenusOS.FileExchange_State_Idle)
		const dismiss = JSON.parse(appManagerValue("/FileExchange/ControlRequest"))
		compare(dismiss.sessionId, "unused-session")
		compare(dismiss.command, "dismiss")
		compare(appManager.isOwnSession, false)
		compare(refusedSpy.count, 0)
	}

	// The unused session is still there after the dismiss, as if venus-extension-manager had refused it, or
	// the request had been lost.
	function test_unusedSessionDismissRetried() {
		function publishEndedSession(sessionId) {
			root.setAppManagerValue("/FileExchange/Session/Id", sessionId)
			root.setAppManagerValue("/FileExchange/Session/Action", "app-install")
			root.setAppManagerValue("/FileExchange/Session/State", VenusOS.FileExchange_State_Cancelled)
		}

		appManager._dismissRetryTimer.interval = 10
		publishEndedSession("unused-session")
		appManager._cancelUnusedSession("unused-session")
		tryCompare(appManager, "sessionState", VenusOS.FileExchange_State_Idle)
		const dismiss = JSON.parse(appManagerValue("/FileExchange/ControlRequest"))
		compare(dismiss.command, "dismiss")

		publishEndedSession("unused-session")
		tryCompare(appManager, "sessionState", VenusOS.FileExchange_State_Idle)
		const retry = JSON.parse(appManagerValue("/FileExchange/ControlRequest"))
		compare(retry.sessionId, "unused-session")
		compare(retry.command, "dismiss")
		verify(retry.requestId !== dismiss.requestId)
		compare(refusedSpy.count, 0)

		// Another GUI's session is not dismissed, now or later.
		publishEndedSession("other-session")
		appManager.dismiss()
		compare(appManager._dismissRetryTimer.running, false)
		wait(50)
		compare(appManager.sessionId, "other-session")
		compare(JSON.parse(appManagerValue("/FileExchange/ControlRequest")).requestId, retry.requestId)
	}

	function test_startWaitsForOwnSession() {
		function succeed(requestId, sessionId) {
			appManager._requestIds = [requestId]
			appManager._lastRequestId = requestId
			appManager._requestPending = true
			root.setAppManagerValue("/FileExchange/RequestReply",
					JSON.stringify({ "requestId": requestId, "result": 1, "sessionId": sessionId }))
			compare(appManager.requestPending, false)
		}

		// After a successful reply, another session cannot be started until the reply's session has
		// been published.
		succeed("own-request", "own-session")
		compare(appManager.ownSessionStarting, true)
		compare(appManager.canStartInstall, false)
		compare(appManager.canStartUpdate, false)
		setOwnSession("own-session", "app-install", VenusOS.FileExchange_State_Waiting)
		compare(appManager.ownSessionStarting, false)

		// Another GUI's session does not count as this GUI's session starting, so a session can be
		// started once it has ended.
		setAppManagerValue("/FileExchange/Session/Id", "other-session")
		setAppManagerValue("/FileExchange/Session/State", VenusOS.FileExchange_State_Waiting)
		compare(appManager.ownSessionStarting, false)
		setAppManagerValue("/FileExchange/Session/State", VenusOS.FileExchange_State_Idle)
		compare(appManager.canStartInstall, true)

		// A session that is not published is no longer waited for after the time-out.
		appManager._ownSessionTimeout.interval = 10
		succeed("lost-request", "lost-session")
		compare(appManager.canStartInstall, false)
		tryCompare(appManager, "ownSessionStarting", false)
		compare(appManager.canStartInstall, true)
	}

	function test_confirmWaitsForReview() {
		setAppManagerValue("/FileExchange/Session/CanConfirm", 1)
		setAppManagerValue("/FileExchange/Session/Id", "confirm-session")
		setAppManagerValue("/FileExchange/Session/Action", "app-install")
		setAppManagerValue("/FileExchange/Session/State", VenusOS.FileExchange_State_Review)
		const appsPage = appsPageComponent.createObject(root)
		const reviewPage = reviewPageComponent.createObject(root, { "appsPage": appsPage })
		try {
			const confirmButton = findChild(reviewPage, "confirmButton")
			verify(confirmButton)
			compare(confirmButton.interactive, false)

			setAppManagerValue("/FileExchange/Session/Review", JSON.stringify({ "AppName": "Confirm App" }))
			compare(confirmButton.interactive, true)
		} finally {
			// The review page goes first, as it uses the Apps page.
			reviewPage.destroy()
			appsPage.destroy()
		}
	}

	function test_incompatibleAppCanBeUpdated() {
		const firmwareVersionUid = Services.platform.serviceUid + "/Firmware/Installed/Version"
		const firmwareVersion = MockManager.value(firmwareVersionUid)
		MockManager.setValue(firmwareVersionUid, "v3.70")
		addApp("NewerApp", "Newer App")
		setAppManagerValue("/GxApps/NewerApp/MinVenusOs", "v9.00")
		const appsPage = appsPageComponent.createObject(root)
		const appPage = appPageComponent.createObject(root, { "appsPage": appsPage, "appId": "NewerApp" })
		try {
			compare(appPage.compatible, false)
			tryVerify(function() { return !!findChild(appPage, "updateButton") })
		} finally {
			// The app page goes first, as it uses the Apps page. Both are destroyed before
			// cleanup() removes the app, as the app page uses the app's values.
			appPage.destroy()
			appsPage.destroy()
			wait(0)
			MockManager.setValue(firmwareVersionUid, firmwareVersion)
		}
	}

	function test_removeNeedsInstallerAccess() {
		addApp("RemoveApp", "Remove App")
		setAppManagerValue("/GxApps/RemoveApp/Remove", 0)
		const accessLevelUid = Services.settings.accessLevel.uid
		const accessLevel = MockManager.value(accessLevelUid)
		const dialog = removeDialogComponent.createObject(root, { "appManager": appManager })
		try {
			MockManager.setValue(accessLevelUid, VenusOS.User_AccessType_Installer)
			tryCompare(dialog, "canAccept", true)

			// The access level is lowered, such as on another display, while the dialog is open.
			MockManager.setValue(accessLevelUid, VenusOS.User_AccessType_User)
			tryCompare(dialog, "canAccept", false)
			dialog.handleAccept()
			compare(appManagerValue("/GxApps/RemoveApp/Remove"), 0)
		} finally {
			dialog.destroy()
			MockManager.setValue(accessLevelUid, accessLevel)
		}
	}

	// venus-extension-manager refuses to remove an app while a session is active.
	function test_removeDuringSession() {
		addApp("RemoveApp", "Remove App")
		setAppManagerValue("/GxApps/RemoveApp/Remove", 0)
		const accessLevelUid = Services.settings.accessLevel.uid
		const accessLevel = MockManager.value(accessLevelUid)
		MockManager.setValue(accessLevelUid, VenusOS.User_AccessType_Installer)
		const appsPage = appsPageComponent.createObject(root)
		const appPage = appPageComponent.createObject(root, { "appsPage": appsPage, "appId": "RemoveApp" })
		const dialog = removeDialogComponent.createObject(root, { "appManager": appManager })
		try {
			tryVerify(function() { return !!findChild(appPage, "removeButton") })
			const removeButton = findChild(appPage, "removeButton")
			compare(removeButton.interactive, true)
			tryCompare(dialog, "canAccept", true)

			// A session that another GUI started.
			setAppManagerValue("/FileExchange/Session/Id", "other-session")
			setAppManagerValue("/FileExchange/Session/Action", "app-install")
			setAppManagerValue("/FileExchange/Session/State", VenusOS.FileExchange_State_Review)
			compare(removeButton.interactive, false)
			compare(removeButton.contentItem.caption, qsTrId("pagesettingsapps_other_session"))
			compare(dialog.canAccept, false)
			dialog.handleAccept()
			compare(appManagerValue("/GxApps/RemoveApp/Remove"), 0)

			setAppManagerValue("/FileExchange/Session/State", VenusOS.FileExchange_State_Cancelled)
			compare(removeButton.contentItem.caption, qsTrId("pagesettingsapps_busy"))

			// This GUI's own session. The pages use Services.appManager.
			Services.appManager.ownSessionId = "own-session"
			setAppManagerValue("/FileExchange/Session/State", VenusOS.FileExchange_State_Processing)
			setAppManagerValue("/FileExchange/Session/Id", "own-session")
			compare(removeButton.interactive, false)
			compare(removeButton.contentItem.caption, qsTrId("pagesettingsapp_session_active"))

			setAppManagerValue("/FileExchange/Session/State", VenusOS.FileExchange_State_Idle)
			compare(removeButton.interactive, true)
			compare(removeButton.contentItem.caption, "")
			compare(dialog.canAccept, true)
		} finally {
			dialog.destroy()
			// The app page goes first, as it uses the Apps page.
			appPage.destroy()
			appsPage.destroy()
			wait(0)
			Services.appManager.ownSessionId = ""
			MockManager.setValue(accessLevelUid, accessLevel)
		}
	}

	// Apps can be removed in safe mode, but not while venus-extension-manager is locked or not running.
	function test_removeNeedsAppManager() {
		addApp("RemoveApp", "Remove App")
		setAppManagerValue("/GxApps/RemoveApp/Remove", 0)
		const accessLevelUid = Services.settings.accessLevel.uid
		const accessLevel = MockManager.value(accessLevelUid)
		MockManager.setValue(accessLevelUid, VenusOS.User_AccessType_Installer)
		const appsPage = appsPageComponent.createObject(root)
		const appPage = appPageComponent.createObject(root, { "appsPage": appsPage, "appId": "RemoveApp" })
		const dialog = removeDialogComponent.createObject(root, { "appManager": appManager })
		try {
			tryVerify(function() { return !!findChild(appPage, "removeButton") })
			const removeButton = findChild(appPage, "removeButton")
			tryCompare(dialog, "canAccept", true)

			setAppManagerValue("/Mode", VenusOS.AppManager_Mode_SafeMode)
			compare(removeButton.interactive, true)
			compare(dialog.canAccept, true)

			// venus-extension-manager is locked, or stops, while the dialog is open.
			const modes = [
				{ "mode": VenusOS.AppManager_Mode_Locked, "caption": qsTrId("pagesettingsapps_locked") },
				{ "mode": undefined, "caption": qsTrId("pagesettingsapps_not_running") }
			]
			for (const mode of modes) {
				setAppManagerValue("/Mode", mode.mode)
				compare(removeButton.interactive, false)
				compare(removeButton.contentItem.caption, mode.caption)
				compare(dialog.canAccept, false)
				dialog.handleAccept()
				compare(appManagerValue("/GxApps/RemoveApp/Remove"), 0)
			}

			setAppManagerValue("/Mode", VenusOS.AppManager_Mode_Normal)
			compare(removeButton.interactive, true)
			compare(dialog.canAccept, true)
		} finally {
			dialog.destroy()
			// The app page goes first, as it uses the Apps page.
			appPage.destroy()
			appsPage.destroy()
			wait(0)
			MockManager.setValue(accessLevelUid, accessLevel)
		}
	}

	function test_resultShownWhenUiShown() {
		const text = qsTrId("appmanager_added").arg("Acme Boats")
		compare(Global.allPagesLoaded, false)
		verify(Global.startupPhase !== VenusOS.Startup_Phase_Running)

		setAppManagerValue("/FileExchange/Session/Review", JSON.stringify({ "AppName": "Acme Boats" }))
		setOwnSession("added-session", "app-install", VenusOS.FileExchange_State_Review)
		setAppManagerValue("/FileExchange/Session/Review", "")
		setAppManagerValue("/FileExchange/Session/State", VenusOS.FileExchange_State_Complete)
		tryCompare(appManager, "sessionState", VenusOS.FileExchange_State_Idle)
		compare(JSON.parse(appManagerValue("/FileExchange/ControlRequest")).command, "dismiss")

		// The app is found by its AppName once it is listed.
		compare(appAddedSpy.count, 0)
		addApp("AcmeBoats", "Acme Boats")
		tryCompare(appAddedSpy, "count", 1)
		compare(appAddedSpy.signalArguments[0][0], "AcmeBoats")

		// The toast waits until the UI is shown, such as after the UI was reloaded.
		verify(toastTexts().indexOf(text) < 0)
		Global.allPagesLoaded = true
		compare(Global.startupPhase, VenusOS.Startup_Phase_Running)
		verify(toastTexts().indexOf(text) >= 0, "toasts: " + JSON.stringify(toastTexts()))
	}

	function test_partnerPackAdded() {
		Global.allPagesLoaded = true
		const text = qsTrId("appmanager_partner_pack_added").arg("Acme Look")
		setAppManagerValue("/FileExchange/Session/Review", JSON.stringify({ "AppName": "Acme Look" }))
		setAppManagerValue("/FileExchange/Session/Transfer/Filename", "acme-look-1.0.0.gx-partner-pack")
		setOwnSession("partner-pack-session", "app-install", VenusOS.FileExchange_State_Review)
		setAppManagerValue("/FileExchange/Session/State", VenusOS.FileExchange_State_Complete)
		tryCompare(appManager, "sessionState", VenusOS.FileExchange_State_Idle)
		verify(toastTexts().indexOf(text) >= 0, "toasts: " + JSON.stringify(toastTexts()))
		compare(appAddedSpy.count, 0)
	}

	function test_partnerPack() {
		compare(appManager.partnerPackInstalled, false)
		compare(appManager.fileTypes(false), ".gx-app,.gx-partner-pack")
		compare(appManager.fileTypes(true), ".gx-app")

		// Only one partner pack can be installed, and it is not listed with the apps.
		addPartnerPack("AcmeLook", "Acme Look")
		tryCompare(appManager, "partnerPackInstalled", true)
		compare(appManager.fileTypes(false), ".gx-app")
		compare(appsInstantiator.count, 0)
	}

	function test_failureText() {
		const code = VenusOS.AppManager_Error_AlreadyInstalled
		compare(appManager.failureText(code, "acme-look-1.0.0.gx-partner-pack"),
				qsTrId("appmanager_error_partner_pack_installed"))
		compare(appManager.failureText(code, "acme-boats-1.0.0.gx-app"), appManager.errorText(code))
		compare(appManager.failureText(VenusOS.AppManager_Error_ChecksumMismatch, "acme-look-1.0.0.gx-partner-pack"),
				appManager.errorText(VenusOS.AppManager_Error_ChecksumMismatch))
	}

	function test_enabledAppCount() {
		addApp("first", "First")
		addApp("second", "Second")
		setAppManagerValue("/GxApps/first/Enable", 1)
		setAppManagerValue("/GxApps/second/Enable", 0)
		tryCompare(appManager, "enabledAppCount", 1)
		setAppManagerValue("/GxApps/second/Enable", 1)
		tryCompare(appManager, "enabledAppCount", 2)

		// A partner pack is not counted.
		addPartnerPack("AcmeLook", "Acme Look")
		setAppManagerValue("/GxPartnerPack/AcmeLook/Enable", 1)
		wait(50)
		compare(appManager.enabledAppCount, 2)

		MockManager.removeValue(serviceUid + "/GxApps/first")
		addedApps = addedApps.filter(appId => appId !== "first")
		tryCompare(appManager, "enabledAppCount", 1)
	}

	function test_failedSession() {
		Global.allPagesLoaded = true
		const page = pageComponent.createObject(root)
		appManager.sessionPage = page
		setAppManagerValue("/FileExchange/Session/ErrorCode", VenusOS.AppManager_Error_AlreadyInstalled)
		setOwnSession("failed-session", "app-install", VenusOS.FileExchange_State_Failed)
		const text = qsTrId("appmanager_add_failed").arg(appManager.errorText(VenusOS.AppManager_Error_AlreadyInstalled))

		// While the Apps page exists, the page shows why the session failed.
		wait(50)
		compare(appManager.sessionState, VenusOS.FileExchange_State_Failed)
		verify(toastTexts().indexOf(text) < 0)

		// When the page has gone, the session is dismissed, and a toast says why it failed.
		page.destroy()
		tryCompare(appManager, "sessionPage", null)
		tryCompare(appManager, "sessionState", VenusOS.FileExchange_State_Idle)
		compare(JSON.parse(appManagerValue("/FileExchange/ControlRequest")).command, "dismiss")
		verify(toastTexts().indexOf(text) >= 0, "toasts: " + JSON.stringify(toastTexts()))
	}

	// The session is still there after the dismiss, as if venus-extension-manager had refused it, or the
	// request had been lost.
	function test_dismissRetried() {
		Global.allPagesLoaded = true
		appManager._dismissRetryTimer.interval = 10
		const text = qsTrId("appmanager_updated").arg("Acme Boats")
		setAppManagerValue("/FileExchange/Session/Review", JSON.stringify({ "AppName": "Acme Boats" }))
		setOwnSession("stuck-session", "app-update", VenusOS.FileExchange_State_Review)
		setAppManagerValue("/FileExchange/Session/State", VenusOS.FileExchange_State_Complete)
		tryCompare(appManager, "sessionState", VenusOS.FileExchange_State_Idle)
		const dismiss = JSON.parse(appManagerValue("/FileExchange/ControlRequest"))
		compare(dismiss.command, "dismiss")

		setOwnSession("stuck-session", "app-update", VenusOS.FileExchange_State_Complete)
		tryCompare(appManager, "sessionState", VenusOS.FileExchange_State_Idle)
		const retry = JSON.parse(appManagerValue("/FileExchange/ControlRequest"))
		compare(retry.sessionId, "stuck-session")
		compare(retry.command, "dismiss")
		verify(retry.requestId !== dismiss.requestId)
		// The result is shown only once.
		compare(toastTexts().filter(toast => toast === text).length, 1)
		compare(refusedSpy.count, 0)
	}

	function test_uploadUrl() {
		const networkUid = Services.platform.serviceUid + "/Network/Services"
		const securityUid = Services.settings.serviceUid + "/Settings/System/SecurityProfile"
		MockManager.setValue(networkUid, JSON.stringify({
			"ethernet": { "eth0": { "Address": "192.168.1.5", "State": "ready" } },
			"wifi": {}
		}))
		MockManager.setValue(securityUid, VenusOS.Security_Profile_Weak)
		compare(appManager.uploadUrl, "")
		setAppManagerValue("/FileExchange/Session/Transfer/CapabilityRef", "abc/def")
		compare(appManager.gxAddress, "192.168.1.5")
		compare(appManager.uploadUrl, "http://192.168.1.5/exchange/abc%2Fdef")

		MockManager.setValue(securityUid, VenusOS.Security_Profile_Secured)
		compare(appManager.uploadUrl, "https://192.168.1.5/exchange/abc%2Fdef")

		// There is no address when the GX device is not connected to a network.
		MockManager.setValue(networkUid, JSON.stringify({
			"ethernet": { "eth0": { "Address": "192.168.1.5", "State": "idle" } }
		}))
		compare(appManager.gxAddress, "")
		compare(appManager.uploadUrl, "")
	}

	function test_addedAppIsNewlyListed() {
		// An app with the same name as the app that is added is listed already.
		addApp("OldBoats", "Acme Boats")
		tryCompare(appsInstantiator, "count", 1)
		setAppManagerValue("/FileExchange/Session/Review", JSON.stringify({ "AppName": "Acme Boats" }))
		setOwnSession("added-session", "app-install", VenusOS.FileExchange_State_Review)
		// CanConfirm is 0, so AppManagerImpl refuses the confirm, and the test publishes the
		// result itself.
		appManager.confirm()
		setAppManagerValue("/FileExchange/Session/State", VenusOS.FileExchange_State_Complete)
		tryCompare(appManager, "sessionState", VenusOS.FileExchange_State_Idle)
		wait(50)
		compare(appAddedSpy.count, 0)

		addApp("NewBoats", "Acme Boats")
		tryCompare(appAddedSpy, "count", 1)
		compare(appAddedSpy.signalArguments[0][0], "NewBoats")
	}

	function test_notEnoughStorage() {
		setAppManagerValue("/FileExchange/Session/Review", JSON.stringify({ "AppName": "Large App" }))
		setOwnSession("storage-session", "app-install", VenusOS.FileExchange_State_Review)
		const appsPage = appsPageComponent.createObject(root)
		const reviewPage = reviewPageComponent.createObject(root, { "appsPage": appsPage })
		try {
			const confirmButton = findChild(reviewPage, "confirmButton")
			verify(confirmButton)
			compare(confirmButton.interactive, false)
			compare(confirmButton.contentItem.caption, appManager.errorText(VenusOS.AppManager_Error_NoSpace))

			setAppManagerValue("/FileExchange/Session/CanConfirm", 1)
			compare(confirmButton.interactive, true)
			compare(confirmButton.contentItem.caption, "")
		} finally {
			// The review page goes first, as it uses the Apps page.
			reviewPage.destroy()
			appsPage.destroy()
		}
	}

	function test_notEnoughStorageAfterConfirm() {
		setAppManagerValue("/FileExchange/Session/Review", JSON.stringify({ "AppName": "Large App" }))
		setOwnSession("storage-session", "app-install", VenusOS.FileExchange_State_Review)
		compare(appManager.notEnoughStorage, true)

		// Once the session is confirmed, a CanConfirm of 0 does not mean that there is not enough
		// storage.
		appManager.confirm()
		compare(appManager.notEnoughStorage, false)
	}

	function test_removedToast() {
		const text = qsTrId("appmanager_removed").arg("Acme Boats")
		addApp("AcmeBoats", "Acme Boats")
		tryCompare(appsInstantiator, "count", 1)
		appManager.watchRemoval("AcmeBoats", "Acme Boats")
		wait(50)
		verify(toastTexts().indexOf(text) < 0)

		// The toast waits until the app is no longer listed, and the UI is shown.
		setAppManagerValue("/GxApps/AcmeBoats/Remove", 1)
		tryCompare(appsInstantiator, "count", 0)
		addedApps = addedApps.filter(appId => appId !== "AcmeBoats")
		wait(50)
		verify(toastTexts().indexOf(text) < 0)
		Global.allPagesLoaded = true
		compare(Global.startupPhase, VenusOS.Startup_Phase_Running)
		verify(toastTexts().indexOf(text) >= 0, "toasts: " + JSON.stringify(toastTexts()))
	}

	function test_uploadRefused_data() {
		return [
			{ tag: "too large", status: 413 },
			{ tag: "not enough storage", status: 507 },
			{ tag: "other", status: 500 },
		]
	}

	function test_uploadRefused(data) {
		const maxSizePath = "/FileExchange/Actions/app_install/MaxTransferSize"
		const maxSize = appManagerValue(maxSizePath)
		setAppManagerValue(maxSizePath, 8000000)
		try {
			const text = data.status === 413 ? qsTrId("appmanager_file_too_large").arg("8.0 MB")
					: data.status === 507 ? appManager.errorText(VenusOS.AppManager_Error_NoSpace)
					: qsTrId("appmanager_upload_failed")
			setOwnSession("upload-session", "app-install", VenusOS.FileExchange_State_Waiting)
			appManager.uploader.uploadFailed(data.status, "")
			verify(toastTexts().indexOf(text) >= 0, "toasts: " + JSON.stringify(toastTexts()))
			compare(JSON.parse(appManagerValue("/FileExchange/ControlRequest")).command, "cancel")
		} finally {
			setAppManagerValue(maxSizePath, maxSize)
		}
	}

	function findItem(item, predicate) {
		if (!item) {
			return null
		}
		if (predicate(item)) {
			return item
		}
		for (let i = 0; i < item.children.length; ++i) {
			const found = findItem(item.children[i], predicate)
			if (found) {
				return found
			}
		}
		return null
	}

	// The apps are in one row of the Apps page's list, which can be taller than the list.
	function test_appsPageShowsFocusedApp() {
		const accessLevelUid = Services.settings.accessLevel.uid
		const accessLevel = MockManager.value(accessLevelUid)
		MockManager.setValue(accessLevelUid, VenusOS.User_AccessType_User)
		for (let i = 10; i < 30; ++i) {
			addApp("app" + i, "App " + i)
		}
		tryCompare(appsInstantiator, "count", 20)
		Global.keyNavigationEnabled = true
		const page = appsPageComponent.createObject(root, {
			"width": Theme.geometry_screen_width,
			"height": Theme.geometry_screen_height
		})
		try {
			const view = findItem(page, item => item.scrollToFocusedItem !== undefined)
			view.forceActiveFocus()
			for (let i = 0; i < 30 && page.Window.activeFocusItem?.text !== "App 29"; ++i) {
				keyClick(Qt.Key_Down)
			}
			const app = page.Window.activeFocusItem
			compare(app.text, "App 29")
			tryVerify(function() {
				const y = app.mapToItem(view, 0, 0).y
				return y >= 0 && y + app.height <= view.height
			}, 3000, "app at " + app.mapToItem(view, 0, 0).y + ", list height " + view.height)
		} finally {
			page.destroy()
			Global.keyNavigationEnabled = false
			MockManager.setValue(accessLevelUid, accessLevel)
		}
	}

	// Via VRM, the button is turned off, but key navigation still highlights it, and Space says why
	// it is off, as a press does.
	function test_uploadButtonViaVrm() {
		const accessLevelUid = Services.settings.accessLevel.uid
		const accessLevel = MockManager.value(accessLevelUid)
		MockManager.setValue(accessLevelUid, VenusOS.User_AccessType_Installer)
		BackendConnection.vrm = true
		Global.keyNavigationEnabled = true
		const button = uploadButtonComponent.createObject(root)
		try {
			tryCompare(button, "userHasWriteAccess", true)
			button.forceActiveFocus()
			compare(button.Window.activeFocusItem, button)
			compare(button.KeyNavigationHighlight.active, true)
			keyClick(Qt.Key_Space)
			compare(toastTexts(), [qsTrId("appuploadbutton_not_via_vrm")])

			// A user without write access is told only that, as by any other button.
			ToastModel.removeFirst()
			MockManager.setValue(accessLevelUid, VenusOS.User_AccessType_User)
			tryCompare(button, "userHasWriteAccess", false)
			keyClick(Qt.Key_Space)
			compare(toastTexts(), [qsTrId("listItem_no_access")])
		} finally {
			button.destroy()
			BackendConnection.vrm = false
			Global.keyNavigationEnabled = false
			MockManager.setValue(accessLevelUid, accessLevel)
		}
	}

	// While the Apps page or one of its pages is the current page, it shows this GUI's own session:
	// the review on its own page, and the other steps in a dialog.
	function test_appsPageFollowsSession() {
		const mainView = Global.mainView
		const pageManager = Global.pageManager
		const dialogLayer = Global.dialogLayer
		Global.allPagesLoaded = true
		Global.mainView = mockMainView
		Global.pageManager = mockPageManager
		Global.dialogLayer = dialogLayerComponent.createObject(root)
		const appsPage = appsPageComponent.createObject(root)
		// Such as the settings page of an app's plugin.
		const otherPage = pageComponent.createObject(root)
		mockPageManager.pages = [appsPage]
		mockMainView.currentPage = appsPage

		// The dialog that the Apps page opened, if it is open.
		function sessionDialog() {
			const dialog = Global.dialogLayer.currentDialog
			return !!dialog && dialog === appsPage._sessionDialog ? dialog : null
		}

		try {
			Services.appManager.ownSessionId = "follow-session"
			setAppManagerValue("/FileExchange/Session/Action", "app-install")
			setAppManagerValue("/FileExchange/Session/State", VenusOS.FileExchange_State_Waiting)
			setAppManagerValue("/FileExchange/Session/Id", "follow-session")
			tryVerify(function() { return !!sessionDialog() })

			// A dialog that the user closed stays closed until the state changes, even after the
			// user leaves the page and comes back.
			setAppManagerValue("/FileExchange/Session/State", VenusOS.FileExchange_State_Receiving)
			sessionDialog().handleAccept()
			tryCompare(Global.dialogLayer, "currentDialog", null)
			mockMainView.currentPage = otherPage
			wait(50)
			mockMainView.currentPage = appsPage
			wait(50)
			compare(Global.dialogLayer.currentDialog, null)
			setAppManagerValue("/FileExchange/Session/State", VenusOS.FileExchange_State_Validating)
			tryVerify(function() { return !!sessionDialog() })

			// The review page replaces the dialog.
			setAppManagerValue("/FileExchange/Session/Review", JSON.stringify({ "AppName": "Acme Boats" }))
			setAppManagerValue("/FileExchange/Session/State", VenusOS.FileExchange_State_Review)
			tryVerify(function() { return !!mockMainView.currentPage?.isAppReviewPage })
			const reviewPage = mockMainView.currentPage
			tryCompare(Global.dialogLayer, "currentDialog", null)

			// The dialog covers the review page while the app is added.
			setAppManagerValue("/FileExchange/Session/State", VenusOS.FileExchange_State_Processing)
			tryVerify(function() { return !!sessionDialog() })
			compare(mockMainView.currentPage, reviewPage)

			// The dialog is closed while another page is shown, and opened again once the review
			// page has moved back in.
			mockMainView.currentPage = otherPage
			tryCompare(Global.dialogLayer, "currentDialog", null)
			mockMainView.animating = true
			mockMainView.currentPage = reviewPage
			wait(50)
			compare(Global.dialogLayer.currentDialog, null)
			mockMainView.animating = false
			tryVerify(function() { return !!sessionDialog() })

			// When the session is complete, the dialog is closed and the review page is popped.
			// Once the added app is listed, its page is opened.
			setAppManagerValue("/FileExchange/Session/State", VenusOS.FileExchange_State_Complete)
			tryCompare(mockMainView, "currentPage", appsPage)
			tryCompare(Global.dialogLayer, "currentDialog", null)
			tryCompare(Services.appManager, "sessionState", VenusOS.FileExchange_State_Idle)
			addApp("AcmeBoats", "Acme Boats")
			tryVerify(function() { return mockMainView.currentPage?.appId === "AcmeBoats" })
			compare(mockPageManager.pages.length, 2)
		} finally {
			// The pages above the Apps page go first, as they use it.
			for (const page of mockPageManager.pages.slice().reverse()) {
				page.destroy()
			}
			mockPageManager.pages = []
			mockMainView.currentPage = null
			mockMainView.animating = false
			otherPage.destroy()
			Global.dialogLayer.destroy()
			wait(0)
			Global.mainView = mainView
			Global.pageManager = pageManager
			Global.dialogLayer = dialogLayer
			Services.appManager.ownSessionId = ""
		}
	}
}
