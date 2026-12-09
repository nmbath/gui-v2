/*
** Copyright (C) 2026 Victron Energy B.V.
** See LICENSE.txt for license information.
*/

import QtQuick
import QtTest
import Victron.VenusOS

// Tests the installer's details that venus-app-manager publishes: the button in each status bar,
// which shows the installer's logo, and the dialog that the button opens.
//
// The tests set the details on the mock backend, at the paths where venus-app-manager publishes
// them. A stand-in for MainView gives the status bars the page that is shown.
TestCase {
	id: root

	property var initialMain
	property var initialMainView
	property var initialDialogLayer
	property int initialScreenSize
	property int initialColorScheme
	property DialogLayer dialogLayer

	readonly property string installerServiceUid: BackendConnection.serviceUidForType("appmanager")
	// White logos: a 40 x 10 PNG image, a 400 x 100 PNG image, and a 300 x 30 SVG image.
	readonly property string smallPngLogo: "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAACgAAAAKCAYAAADGmhxQAAAAG0lEQVR42mP4P8gBw6gDRx046sBRB446cHADAMS2Ohven/rcAAAAAElFTkSuQmCC"
	readonly property string largePngLogo: "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAZAAAABkCAYAAACoy2Z3AAABNElEQVR42u3VMQ0AAAzDsPIn3XKYtM+GkCcpABxEAgAMBAADAcBAADAQADAQAAwEAAMBwEAAMBAAMBAADAQAAwHAQAAwEAAwEAAMBAADAcBAADAQADAQAAwEAAMBwEAAMBAAMBAADAQAAwHAQAAwEAAwEAAMBAADAcBAADAQADAQAAwEAAMBwEAAwEAAMBAADAQAAwHAQADAQAAwEAAMBAADAcBAAMBAADAQAAwEAAMBwEAAwEAAMBAADAQAAwHAQADAQAAwEAAMBAADAcBAAMBAADAQAAwEAAMBwEAAwEAAMBAADAQAAwHAQADAQAAwEAAMBAADAQADAcBAADAQAAwEAAMBAAMBwEAAMBAADAQAAwEAAwHAQAAwEAAMBAADAQADAcBAADAQAAwEAAMBAAMB4McA/0qzc5t2sBoAAAAASUVORK5CYII="
	readonly property string svgLogo: "data:image/svg+xml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHdpZHRoPSIzMDAiIGhlaWdodD0iMzAiIHZpZXdCb3g9IjAgMCAzMDAgMzAiPjxyZWN0IHdpZHRoPSIzMDAiIGhlaWdodD0iMzAiIGZpbGw9IiNmZmZmZmYiLz48L3N2Zz4="
	// A company name of 30 lines, which is too long to show on any screen.
	readonly property string longCompanyName: Array.from({ length: 30 }, (_, i) => "Line " + (i + 1)).join("\n")
	readonly property string briefPageUrl: "qrc:/qt/qml/Victron/VenusOS/pages/BriefPage.qml"

	name: "InstallerInformationTest"
	when: windowShown
	// TestCase is invisible, so a child cannot take active focus. The key tests need that, and a
	// dialog opens only in a visible window.
	visible: true
	width: 1100
	height: 900

	// Stands in for MainView: the properties that the status bars and pages use. The page that is
	// shown is the main page in the swipe view, and is Brief unless a test sets another URL. It has
	// a title, and the Controls button in the status bar.
	QtObject {
		id: mockMainView

		property bool cardsActive
		property bool notificationButtonsEnabled
		property bool allowPageAnimations
		readonly property QtObject currentPage: mockPage
		readonly property QtObject swipeView: QtObject {
			readonly property QtObject currentItem: mockPage
		}
	}

	QtObject {
		id: mockPage

		property string url: root.briefPageUrl
		readonly property string title: "Page title"
		readonly property int topLeftButton: VenusOS.StatusBar_LeftButton_ControlsInactive
	}

	Component {
		id: dialogLayerComponent

		DialogLayer {}
	}

	Component {
		id: pageComponent

		Page {}
	}

	// Each status bar has its own page stack, which is destroyed with it.
	Component {
		id: landscapeComponent

		Item {
			readonly property alias pageStack: pageStack

			StatusBar_Landscape {
				pageStack: pageStack
			}

			PageStack {
				id: pageStack
			}
		}
	}

	Component {
		id: portraitComponent

		Item {
			readonly property alias pageStack: pageStack

			StatusBar_Portrait {
				pageStack: pageStack
			}

			PageStack {
				id: pageStack
			}
		}
	}

	Component {
		id: installerButtonComponent

		InstallerButton {}
	}

	Component {
		id: installerDialogComponent

		InstallerDialog {}
	}

	Component {
		id: signalSpyComponent

		SignalSpy {}
	}

	// Victron's colors, which Main.qml gives the Theme. Without them, the background colors are all
	// black.
	VictronBranding {
		id: victronBranding
	}

	function initTestCase() {
		Theme.addBranding(victronBranding)
		root.initialMain = Global.main
		root.initialMainView = Global.mainView
		root.initialDialogLayer = Global.dialogLayer
		root.initialScreenSize = Theme.screenSize
		root.initialColorScheme = Theme.colorScheme
		// The test's window stands in for the application window.
		Global.main = root.Window.window
		// DialogLayer watches Global.mainView, so set it before creating the layer.
		Global.mainView = mockMainView
		root.dialogLayer = dialogLayerComponent.createObject(root)
		Global.dialogLayer = root.dialogLayer

		tryVerify(function() { return Services.ready && Services.installerInformation !== null }, 20000)
		// Unit tests do not load a mock configuration, so the access level is unset, and
		// canAccess() is false. The rows of the list of details in portrait need User access to be
		// shown.
		MockManager.setValue("mock/com.victronenergy.settings/Settings/System/AccessLevel",
				VenusOS.User_AccessType_User)
		tryVerify(function() { return Services.settings.canAccess(VenusOS.User_AccessType_User) }, 20000)
	}

	function cleanupTestCase() {
		Global.main = root.initialMain
		Global.mainView = root.initialMainView
		Global.dialogLayer = root.initialDialogLayer
		Theme.screenSize = root.initialScreenSize
		Theme.colorScheme = root.initialColorScheme
	}

	function cleanup() {
		Global.keyNavigationEnabled = false
		// Clear the layer's reference first. Changing the screen size also destroys the open dialog.
		if (dialogLayer.currentDialog) {
			const dialog = dialogLayer.currentDialog
			dialogLayer.currentDialog = null
			dialog.destroy()
		}
		// Clear the values instead of removing the service: removing it destroys the items that
		// Services.installerInformation reads, which then ignores any later values.
		// Clear them before the screen size changes, so that a dialog that is not yet destroyed
		// does not load a QR code for the website when it changes from portrait to landscape.
		setInstallerInformation({ CompanyName: "", ContactName: "", ContactEmail: "", CompanySite: "",
				Telephone: "", Logo: "" })
		tryCompare(Services.installerInformation, "available", false)
		tryCompare(Services.installerInformation, "companySite", "")
		mockPage.url = root.briefPageUrl
		Theme.screenSize = root.initialScreenSize
		Theme.colorScheme = root.initialColorScheme
	}

	// Sets the installer's details on the mock backend. cleanup() clears them.
	function setInstallerInformation(details) {
		for (const name in details) {
			MockManager.setValue(root.installerServiceUid + "/InstallerInformation/" + name, details[name])
		}
	}

	// Sets the company name and the logo, which make the installer's details available, and then
	// the other details.
	function setAvailableInstallerInformation(details) {
		setInstallerInformation(Object.assign({ CompanyName: "Installer Co", Logo: root.smallPngLogo }, details))
		tryCompare(Services.installerInformation, "available", true)
	}

	// Returns the first item for which match() is true: item, or an item inside it.
	function findItem(item, match) {
		if (!item) {
			return null
		}
		if (match(item)) {
			return item
		}
		for (let i = 0; i < item.children.length; ++i) {
			const found = findItem(item.children[i], match)
			if (found) {
				return found
			}
		}
		return null
	}

	function findNamed(item, objectName) {
		return findItem(item, child => child.objectName === objectName)
	}

	// Creates the status bar for the layout, with an empty page stack. Returns the page stack, the
	// installer's button, the Controls button and, in portrait, the page's title.
	function createStatusBar(layout) {
		const holder = createTemporaryObject(layout === "portrait" ? portraitComponent : landscapeComponent, root)
		verify(holder !== null)
		const installer = findItem(holder, child => child instanceof InstallerButton)
		verify(installer !== null, "Cannot find the installer button")
		const controls = findItem(holder, child => child instanceof StatusBarButton
				&& String(child.icon.source).endsWith("/icon_controls_off_32.svg"))
		verify(controls !== null, "Cannot find the Controls button")
		const title = findItem(holder, child => child.text === mockMainView.currentPage.title)
		verify(layout !== "portrait" || title !== null, "Cannot find the page's title")
		return { pageStack: holder.pageStack, installer: installer, controls: controls, title: title }
	}

	function test_available_data() {
		return [
			{ tag: "no company name", missing: "CompanyName" },
			{ tag: "no logo", missing: "Logo" },
		]
	}

	// The installer's details are available only while the company name and the logo are both set.
	function test_available(data) {
		const details = { CompanyName: "Installer Co", Logo: root.smallPngLogo, ContactName: "Jo Example" }
		const missingValue = details[data.missing]
		delete details[data.missing]
		setInstallerInformation(details)
		tryCompare(Services.installerInformation, "contactName", "Jo Example")
		verify(!Services.installerInformation.available)

		setInstallerInformation({ [data.missing]: missingValue })
		tryCompare(Services.installerInformation, "available", true)
	}

	function test_statusBarButton_data() {
		return [
			{ tag: "landscape", layout: "landscape", screen: Theme.FiveInch },
			{ tag: "portrait", layout: "portrait", screen: Theme.Portrait },
		]
	}

	// On the Brief page, the status bar shows the installer's button, with the logo, while the
	// installer's details are available and no page is open. It is the left-most button, and takes
	// the left margin. In landscape, it is just before the Controls button, which then has no left
	// inset. In portrait, it is shown in place of the page's title, and the Controls button stays
	// where it is.
	function test_statusBarButton(data) {
		Theme.screenSize = data.screen
		const bar = createStatusBar(data.layout)
		const installer = bar.installer
		const controls = bar.controls
		const portrait = data.layout === "portrait"
		verify(!installer.visible)
		if (portrait) {
			verify(bar.title.visible)
		} else {
			compare(controls.leftInset, Theme.geometry_statusBar_horizontalMargin)
		}
		// A RowLayout places its items on its next polish.
		verify(waitForPolish(controls.parent))
		const controlsX = controls.x

		setAvailableInstallerInformation({})
		tryVerify(function() { return installer.visible })
		compare(String(findNamed(installer, "installerLogo").source), root.smallPngLogo)
		verify(waitForPolish(controls.parent))
		compare(installer.x, 0)
		compare(installer.leftInset, Theme.geometry_statusBar_horizontalMargin)
		if (portrait) {
			verify(!bar.title.visible)
			compare(controls.x, controlsX)
		} else {
			compare(controls.x, installer.x + installer.width)
			compare(controls.leftInset, 0)
		}

		setInstallerInformation({ CompanyName: "" })
		tryVerify(function() { return !installer.visible })
		if (portrait) {
			verify(bar.title.visible)
		} else {
			compare(controls.leftInset, Theme.geometry_statusBar_horizontalMargin)
		}

		setInstallerInformation({ CompanyName: "Installer Co" })
		tryVerify(function() { return installer.visible })
		bar.pageStack.pushPage(pageComponent, {})
		tryVerify(function() { return !installer.visible }, 5000, "The button is shown while a page is open")
	}

	function test_statusBarButtonPages_data() {
		const pages = [
			{ name: "Boat", url: "qrc:/qt/qml/Victron/Boat/BoatPage.qml", landscape: true, portrait: false },
			{ name: "Brief", url: root.briefPageUrl, landscape: true, portrait: true },
			{ name: "Overview", url: "qrc:/qt/qml/Victron/VenusOS/pages/OverviewPage.qml", landscape: true, portrait: false },
			{ name: "Levels", url: "qrc:/qt/qml/Victron/VenusOS/pages/LevelsPage.qml", landscape: true, portrait: false },
			{ name: "Notifications", url: "qrc:/qt/qml/Victron/VenusOS/pages/NotificationsPage.qml", landscape: true, portrait: false },
			{ name: "Settings", url: "qrc:/qt/qml/Victron/VenusOS/pages/SettingsPage.qml", landscape: true, portrait: false },
			{ name: "a plugin's BriefPage.qml", url: "qrc:/ExampleCo.Pages/BriefPage.qml", landscape: true, portrait: false },
		]
		const rows = []
		for (const layout of [ "landscape", "portrait" ]) {
			for (const page of pages) {
				rows.push({ tag: layout + ", " + page.name, layout: layout,
						screen: layout === "portrait" ? Theme.Portrait : Theme.FiveInch,
						url: page.url, shown: page[layout] })
			}
		}
		return rows
	}

	// In landscape, the status bar shows the installer's button on every main page. In portrait, it
	// shows it only on Brief, and on the other main pages, it shows the page's title instead.
	function test_statusBarButtonPages(data) {
		Theme.screenSize = data.screen
		mockPage.url = data.url
		const bar = createStatusBar(data.layout)
		setAvailableInstallerInformation({})
		compare(bar.installer.visible, data.shown)
		if (data.layout === "portrait") {
			compare(bar.title.visible, !data.shown)
		}

		// The button follows the page that is shown.
		mockPage.url = root.briefPageUrl
		verify(bar.installer.visible)
	}

	// A click on the installer's button opens the installer's details.
	function test_statusBarButtonOpensDialog() {
		setAvailableInstallerInformation({})
		const bar = createStatusBar("landscape")
		tryVerify(function() { return bar.installer.visible })

		mouseClick(bar.installer)
		tryVerify(function() { return dialogLayer.currentDialog !== null }, 5000, "The dialog did not open")
		compare(findNamed(dialogLayer.currentDialog.contentItem, "companyName").text, "Installer Co")
	}

	// In landscape, Right and Left move between the installer's button and the Controls button.
	// Space opens the installer's details, with the focus on Close. The details fit, so Up leaves
	// the focus on Close, and Space closes them.
	function test_statusBarKeyNavigation() {
		Global.keyNavigationEnabled = true
		setAvailableInstallerInformation({})
		const bar = createStatusBar("landscape")
		tryVerify(function() { return bar.installer.visible })

		bar.installer.forceActiveFocus()
		keyClick(Qt.Key_Right)
		tryVerify(function() { return bar.controls.activeFocus }, 5000, "Focus did not move to the Controls button")
		keyClick(Qt.Key_Left)
		tryVerify(function() { return bar.installer.activeFocus }, 5000, "Focus did not move back to the installer button")

		keyClick(Qt.Key_Space)
		tryVerify(function() { return dialogLayer.currentDialog !== null }, 5000, "The dialog did not open")
		const dialog = dialogLayer.currentDialog
		tryVerify(function() { return dialog.acceptButton.activeFocus }, 5000, "Close did not take focus")
		keyClick(Qt.Key_Up)
		verify(dialog.acceptButton.activeFocus, "Up moved the focus from Close")
		keyClick(Qt.Key_Space)
		tryVerify(function() { return !dialog.visible }, 5000, "Close did not close the dialog")
	}

	function test_installerLogoSize_data() {
		return [
			// A PNG image that fits is not scaled up.
			{ tag: "small PNG", screen: Theme.FiveInch, image: root.smallPngLogo,
				imageWidth: 40, imageHeight: 10, scalable: false },
			{ tag: "large PNG", screen: Theme.FiveInch, image: root.largePngLogo,
				imageWidth: 400, imageHeight: 100, scalable: false },
			// An SVG image is drawn as large as fits.
			{ tag: "SVG", screen: Theme.SevenInch, image: root.svgLogo,
				imageWidth: 300, imageHeight: 30, scalable: true },
			{ tag: "large PNG in portrait", screen: Theme.Portrait, image: root.largePngLogo,
				imageWidth: 400, imageHeight: 100, scalable: false },
		]
	}

	// The logo is as large as fits in its maximum size, keeping its shape, but a PNG image is not
	// made larger than it is. It is centered in the button, with the same space each side as an
	// icon has in a status bar button.
	function test_installerLogoSize(data) {
		Theme.screenSize = data.screen
		setInstallerInformation({ Logo: data.image })
		// Different insets on each side, so that the logo is only centered if they are allowed for.
		const installer = createTemporaryObject(installerButtonComponent, root, {
			leftInset: Theme.geometry_statusBar_horizontalMargin,
			bottomInset: Theme.geometry_statusBar_spacing,
		})
		verify(installer !== null)
		const logo = findNamed(installer, "installerLogo")
		tryCompare(logo, "status", Image.Ready)

		const scale = Math.min(Theme.geometry_statusBar_installerLogo_maximumWidth / data.imageWidth,
				Theme.geometry_statusBar_installerLogo_maximumHeight / data.imageHeight,
				data.scalable ? Infinity : 1)
		fuzzyCompare(logo.width, data.imageWidth * scale, 0.01)
		fuzzyCompare(logo.height, data.imageHeight * scale, 0.01)

		const backgroundWidth = installer.width - installer.leftInset - installer.rightInset
		fuzzyCompare(backgroundWidth - logo.width,
				Theme.geometry_statusBar_button_height - Theme.geometry_icon_size_medium, 0.01)
		const logoCenter = logo.mapToItem(installer, logo.width / 2, logo.height / 2)
		fuzzyCompare(logoCenter.x, installer.leftInset + backgroundWidth / 2, 0.5)
		fuzzyCompare(logoCenter.y, installer.topInset
				+ (installer.height - installer.topInset - installer.bottomInset) / 2, 0.5)
	}

	function test_installerLogoColors_data() {
		return [
			{ tag: "dark", colorScheme: Theme.Dark, inverted: false },
			{ tag: "light", colorScheme: Theme.Light, inverted: true },
		]
	}

	// The logo is made for a dark background, so its lightness is inverted only in the light
	// color scheme. The drawn colors are not checked, because the offscreen test renderer
	// does not run shaders.
	function test_installerLogoColors(data) {
		Theme.colorScheme = data.colorScheme
		setInstallerInformation({ CompanyName: "Installer Co", Logo: root.smallPngLogo })
		const installer = createTemporaryObject(installerButtonComponent, root)
		verify(installer !== null)
		const logo = findNamed(installer, "installerLogo")
		tryCompare(logo, "status", Image.Ready)
		compare(logo.layer.enabled, data.inverted)
	}

	function test_installerDialogOmitsEmptyDetails_data() {
		return test_installerDialogDetails_data()
	}

	// The details that are not set are left out, and so is the QR code without a website.
	function test_installerDialogOmitsEmptyDetails(data) {
		Theme.screenSize = data.screen
		setAvailableInstallerInformation({ CompanyName: "Minimal Co" })
		const dialog = dialogLayer.open(installerDialogComponent)
		compare(findNamed(dialog.contentItem, "companyName").text, "Minimal Co")
		for (const name of [ "contactValue", "telephoneValue", "emailValue", "websiteValue", "detailsList" ]) {
			verify(!findNamed(dialog.contentItem, name).visible, name + " is shown")
		}
		verify(findNamed(dialog.contentItem, "websiteQr") === null)
		compare(dialog.websiteQrSource, "")
		tryCompare(findNamed(dialog.contentItem, "installerLogo"), "status", Image.Ready)
	}

	function test_installerDialogDetails_data() {
		return [
			{ tag: "landscape", screen: Theme.FiveInch, portrait: false },
			{ tag: "portrait", screen: Theme.Portrait, portrait: true },
		]
	}

	// The dialog shows each detail. In landscape, the details are beside a QR code for the website.
	// In portrait, they are a list below the company name, with a background for each row, and
	// there is no QR code.
	function test_installerDialogDetails(data) {
		// Unit tests do not register the QZXing image provider. Qt lowercases the provider id in the warning.
		if (!data.portrait) {
			ignoreWarning(/Invalid image provider: image:\/\/qzxing\//)
		}
		Theme.screenSize = data.screen
		const details = {
			CompanyName: "Installer Co",
			ContactName: "Jo Example",
			ContactEmail: "support@example.com",
			CompanySite: "https://example.com/path?q=1",
			Telephone: "+31 36 535 97 00",
			Logo: root.svgLogo,
		}
		setInstallerInformation(details)
		tryCompare(Services.installerInformation, "companySite", details.CompanySite)
		const dialog = dialogLayer.open(installerDialogComponent)

		const companyName = findNamed(dialog.contentItem, "companyName")
		compare(companyName.text, details.CompanyName)
		verify(companyName.visible)
		const logo = findNamed(dialog.contentItem, "installerLogo")
		tryCompare(logo, "status", Image.Ready)
		verify(logo.width <= Theme.geometry_installerDialog_logo_maximumWidth)
		verify(logo.height <= Theme.geometry_installerDialog_logo_maximumHeight)

		const labels = {
			contactValue: details.ContactName,
			telephoneValue: details.Telephone,
			emailValue: details.ContactEmail,
			websiteValue: details.CompanySite,
		}
		const rows = {
			contactItem: details.ContactName,
			telephoneItem: details.Telephone,
			emailItem: details.ContactEmail,
			websiteTextItem: details.CompanySite,
		}
		if (data.portrait) {
			verify(findNamed(dialog.contentItem, "detailsList").visible, "The list of details is not shown")
			const companyNameX = companyName.mapToItem(dialog.contentItem, 0, 0).x
			for (const name in rows) {
				const row = findNamed(dialog.contentItem, name)
				compare(row.secondaryText, rows[name])
				verify(row.visible, name + " is not shown")
				// The row's background lines up with the company name, and stands out from the
				// dialog's background.
				verify(row.background.visible, name + " has no background")
				compare(row.background.mapToItem(dialog.contentItem, 0, 0).x, companyNameX)
				verify(!Qt.colorEqual(row.background.color, dialog.background.color),
						name + " has the dialog's background color")
			}
			verify(!findNamed(dialog.contentItem, "websiteLinkItem").visible, "The website is a link")
			for (const name in labels) {
				verify(!findNamed(dialog.contentItem, name).visible, name + " is shown")
			}
			verify(findNamed(dialog.contentItem, "websiteQr") === null, "The QR code is shown")
			return
		}

		// The space above the logo is half of the space beside it.
		const logoPos = logo.mapToItem(dialog.background, 0, 0)
		compare(logoPos.y, logoPos.x / 2)
		verify(!findNamed(dialog.contentItem, "detailsList").visible, "The list of details is shown")
		for (const name in labels) {
			const label = findNamed(dialog.contentItem, name)
			compare(label.text, labels[name])
			verify(label.visible, name + " is not shown")
		}
		verify(!findNamed(dialog.contentItem, "websiteLink").enabled, "The website is a link")

		let detailsColumn = null
		let qr = null
		tryVerify(function() {
			detailsColumn = findNamed(dialog.contentItem, "details")
			qr = findNamed(dialog.contentItem, "websiteQr")
			return detailsColumn !== null && qr !== null && qr.visible
		}, 5000, "The QR code was not shown")
		compare(dialog.websiteQrSource, "image://QZXing/encode/https://example.com/path?q=1?correctionLevel=M&format=qrcode")
		const detailsPos = detailsColumn.mapToItem(dialog.contentItem, 0, 0)
		const qrPos = qr.mapToItem(dialog.contentItem, 0, 0)
		verify(qrPos.x >= detailsPos.x + detailsColumn.width - 1)
	}

	function test_installerDialogWidth_data() {
		return [
			{ tag: "5-inch, QR code", screen: Theme.FiveInch, site: "https://example.com", websiteIsLink: false,
				width: 624, detailsWidth: 336 },
			{ tag: "5-inch, website link", screen: Theme.FiveInch, site: "https://example.com", websiteIsLink: true,
				width: 464, detailsWidth: 336 },
			{ tag: "5-inch, no website", screen: Theme.FiveInch, site: "", websiteIsLink: false,
				width: 464, detailsWidth: 336 },
			{ tag: "7-inch, QR code", screen: Theme.SevenInch, site: "https://example.com", websiteIsLink: false,
				width: 768, detailsWidth: 480 },
			{ tag: "7-inch, website link", screen: Theme.SevenInch, site: "https://example.com", websiteIsLink: true,
				width: 608, detailsWidth: 480 },
			{ tag: "7-inch, no website", screen: Theme.SevenInch, site: "", websiteIsLink: false,
				width: 608, detailsWidth: 480 },
		]
	}

	// In landscape without a QR code, the dialog is narrower, and the details are as wide as they
	// are beside a QR code.
	function test_installerDialogWidth(data) {
		const showsQrCode = data.site.length > 0 && !data.websiteIsLink
		if (showsQrCode) {
			// Unit tests do not register the QZXing image provider.
			ignoreWarning(/Invalid image provider: image:\/\/qzxing\//)
		}
		Theme.screenSize = data.screen
		setAvailableInstallerInformation({ CompanySite: data.site })
		tryCompare(Services.installerInformation, "companySite", data.site)
		const dialog = dialogLayer.open(installerDialogComponent, { websiteIsLink: data.websiteIsLink })
		if (showsQrCode) {
			tryVerify(function() {
				const qr = findNamed(dialog.contentItem, "websiteQr")
				return qr !== null && qr.visible
			}, 5000, "The QR code was not shown")
		} else {
			verify(findNamed(dialog.contentItem, "websiteQr") === null, "The QR code is shown")
		}
		tryCompare(dialog, "width", data.width)
		tryCompare(findNamed(dialog.contentItem, "details"), "width", data.detailsWidth)
	}

	function test_installerDialogDetailsList_data() {
		return [
			{ tag: "all", websiteIsLink: false,
				details: { ContactName: "Jo", Telephone: "123", ContactEmail: "jo@example.com", CompanySite: "example.com" },
				rows: [ "contactItem", "telephoneItem", "emailItem", "websiteTextItem" ] },
			{ tag: "phone and website", websiteIsLink: false,
				details: { Telephone: "123", CompanySite: "example.com" },
				rows: [ "telephoneItem", "websiteTextItem" ] },
			{ tag: "contact and email", websiteIsLink: false,
				details: { ContactName: "Jo", ContactEmail: "jo@example.com" },
				rows: [ "contactItem", "emailItem" ] },
			{ tag: "website link", websiteIsLink: true,
				details: { ContactName: "Jo", CompanySite: "example.com" },
				rows: [ "contactItem", "websiteLinkItem" ] },
			{ tag: "website link that cannot open", websiteIsLink: true,
				details: { CompanySite: "mailto:info@example.com" },
				rows: [ "websiteTextItem" ] },
		]
	}

	// In portrait, the list shows only the details that are set. The website is a link only if the
	// link can open it, and the link shows the website.
	function test_installerDialogDetailsList(data) {
		Theme.screenSize = Theme.Portrait
		setAvailableInstallerInformation(data.details)
		const site = data.details.CompanySite ?? ""
		tryCompare(Services.installerInformation, "companySite", site)
		const dialog = dialogLayer.open(installerDialogComponent, { websiteIsLink: data.websiteIsLink })
		const column = findNamed(dialog.contentItem, "contactItem").parent
		const rows = []
		for (let i = 0; i < column.children.length; ++i) {
			const child = column.children[i]
			if (child.visible) {
				rows.push(child.objectName)
			}
		}
		compare(rows, data.rows)

		const linkItem = findNamed(dialog.contentItem, "websiteLinkItem")
		if (linkItem.visible) {
			compare(linkItem.url, dialog.websiteUrl)
			compare(linkItem.mode, VenusOS.ListLink_Mode_LinkButton)
			verify(findItem(linkItem.contentItem, child => child.text === site && child.visible) !== null,
					"The link does not show the website")
			compare(linkItem.caption, "")
		} else if (site.length > 0) {
			compare(findNamed(dialog.contentItem, "websiteTextItem").secondaryText, site)
		}
	}

	function test_installerDialogScrolls_data() {
		return test_installerDialogDetails_data()
	}

	// Details that are too long for the screen scroll, and do not cover the title in portrait, or
	// the Close button in landscape.
	function test_installerDialogScrolls(data) {
		Theme.screenSize = data.screen
		setInstallerInformation({ CompanyName: root.longCompanyName })
		tryCompare(Services.installerInformation, "companyName", root.longCompanyName)
		const dialog = dialogLayer.open(installerDialogComponent)
		const view = findNamed(dialog.contentItem, "detailsView")
		tryVerify(function() { return view.scrollable }, 5000, "The details fit on the screen")
		verify(dialog.height <= Theme.geometry_screen_height)
		verify(view.clip)
		if (data.portrait) {
			const viewTop = view.mapToItem(null, 0, 0).y
			verify(viewTop >= dialog.header.mapToItem(null, 0, dialog.header.height).y - 0.5, "The details cover the title")
		} else {
			const viewBottom = view.mapToItem(null, 0, view.height).y
			verify(viewBottom <= dialog.footer.mapToItem(null, 0, 0).y + 0.5, "The details cover the Close button")
		}
	}

	function test_installerDialogClose_data() {
		return test_installerDialogDetails_data()
	}

	// In landscape, the dialog has no title, and Close closes it. In portrait, it has a title and an
	// X that closes it, and no Close button.
	function test_installerDialogClose(data) {
		Theme.screenSize = data.screen
		setAvailableInstallerInformation({})
		const dialog = dialogLayer.open(installerDialogComponent)
		tryCompare(dialog, "opened", true)
		let closeButton = dialog.acceptButton
		if (data.portrait) {
			verify(dialog.header.visible, "The title is not shown")
			verify(dialog.title.length > 0)
			verify(findItem(dialog.header, child => child.text === dialog.title && child.visible) !== null,
					"The title is not shown")
			verify(!dialog.footer.visible, "Close is shown")
			closeButton = findItem(dialog.header, child => child instanceof RoundCloseButton)
			verify(closeButton !== null && closeButton.visible, "The X is not shown")
		} else {
			verify(!dialog.header.visible, "The title is shown")
			verify(dialog.footer.visible && dialog.acceptButton.visible, "Close is not shown")
		}
		mouseClick(closeButton)
		tryVerify(function() { return !dialog.visible }, 5000, "The dialog did not close")
	}

	// With details that are too long for the screen, Up on Close moves the focus to them, and Up
	// and Down scroll them. At the end, Down moves the focus back to Close.
	function test_installerDialogKeyScrolling() {
		Global.keyNavigationEnabled = true
		Theme.screenSize = Theme.FiveInch
		setInstallerInformation({ CompanyName: root.longCompanyName })
		tryCompare(Services.installerInformation, "companyName", root.longCompanyName)
		const dialog = dialogLayer.open(installerDialogComponent)
		const view = findNamed(dialog.contentItem, "detailsView")
		tryVerify(function() { return dialog.acceptButton.activeFocus }, 5000, "Close did not take focus")
		tryVerify(function() { return view.scrollable }, 5000, "The details fit on the screen")

		keyClick(Qt.Key_Up)
		verify(view.activeFocus, "Up did not move the focus to the details")
		keyClick(Qt.Key_Up)
		compare(view.contentY, 0)
		verify(view.activeFocus, "Up at the start moved the focus from the details")

		let previousY = view.contentY
		while (!view.atYEnd) {
			keyClick(Qt.Key_Down)
			verify(view.contentY > previousY, "Down did not scroll")
			previousY = view.contentY
		}
		keyClick(Qt.Key_Up)
		verify(view.contentY < previousY, "Up did not scroll")
		keyClick(Qt.Key_Down)
		verify(view.atYEnd)
		verify(view.activeFocus)

		keyClick(Qt.Key_Down)
		verify(dialog.acceptButton.activeFocus, "Down at the end did not move the focus to Close")
	}

	function test_installerDialogWebsiteLink_data() {
		return test_installerDialogDetails_data()
	}

	// On wasm, the website is a link instead of a QR code. In landscape, Up on Close moves the focus
	// to the link, Space opens it, and Down moves the focus back to Close. In portrait, the link is
	// a row in the list of details, which shows the website. The focus starts on it, and stays on it
	// with Down, because it is the last row.
	function test_installerDialogWebsiteLink(data) {
		Global.keyNavigationEnabled = true
		Theme.screenSize = data.screen
		setAvailableInstallerInformation({ CompanySite: "https://example.com" })
		tryCompare(Services.installerInformation, "companySite", "https://example.com")
		const dialog = dialogLayer.open(installerDialogComponent, { websiteIsLink: true })
		verify(findNamed(dialog.contentItem, "websiteQr") === null, "The QR code is shown")

		if (data.portrait) {
			const linkItem = findNamed(dialog.contentItem, "websiteLinkItem")
			verify(linkItem.visible, "The website is not a link")
			verify(linkItem.clickable, "The link cannot be clicked")
			compare(linkItem.url, "https://example.com")
			compare(linkItem.mode, VenusOS.ListLink_Mode_LinkButton)
			verify(findItem(linkItem.contentItem, child => child.text === "https://example.com" && child.visible) !== null,
					"The link does not show the website")
			verify(!findNamed(dialog.contentItem, "websiteTextItem").visible, "The website is also shown as text")

			tryVerify(function() { return linkItem.activeFocus }, 5000, "The link did not take focus")
			// ListLink has no clicked signal, and outside wasm, opening the link does nothing.
			keyClick(Qt.Key_Space)
			keyClick(Qt.Key_Down)
			verify(linkItem.activeFocus, "Down moved the focus from the last row")
			return
		}

		tryVerify(function() { return dialog.acceptButton.activeFocus }, 5000, "Close did not take focus")
		const link = findNamed(dialog.contentItem, "websiteLink")
		verify(link.enabled, "The website is not a link")
		compare(findNamed(dialog.contentItem, "websiteValue").text, "https://example.com")

		keyClick(Qt.Key_Up)
		verify(link.activeFocus, "Up did not move the focus to the link")
		const clickedSpy = createTemporaryObject(signalSpyComponent, root, { target: link, signalName: "clicked" })
		keyClick(Qt.Key_Space)
		compare(clickedSpy.count, 1)
		keyClick(Qt.Key_Down)
		verify(dialog.acceptButton.activeFocus, "Down did not move the focus to Close")
	}

	function test_installerDialogWebsiteUrl_data() {
		return [
			{ tag: "https", site: "https://example.com/path?q=1", url: "https://example.com/path?q=1" },
			{ tag: "http", site: "HTTP://Example.com", url: "HTTP://Example.com" },
			{ tag: "no scheme", site: "www.example.com", url: "https://www.example.com" },
			{ tag: "port", site: "example.com:8080/contact", url: "https://example.com:8080/contact" },
			{ tag: "javascript", site: "javascript:alert(1)", url: "" },
			{ tag: "mailto", site: "mailto:info@example.com", url: "" },
			{ tag: "quote", site: "https://example.com/\"+alert(1)+\"", url: "" },
			{ tag: "backslash", site: "https://example.com/\\", url: "" },
			{ tag: "space", site: "https://example.com/a b", url: "" },
		]
	}

	// The link opens only an http or https address, which cannot change the script that opens it.
	// The website is shown as text either way.
	function test_installerDialogWebsiteUrl(data) {
		setAvailableInstallerInformation({ CompanySite: data.site })
		tryCompare(Services.installerInformation, "companySite", data.site)
		const dialog = dialogLayer.open(installerDialogComponent, { websiteIsLink: true })
		compare(dialog.websiteUrl, data.url)
		compare(findNamed(dialog.contentItem, "websiteLink").enabled, data.url.length > 0)
		const label = findNamed(dialog.contentItem, "websiteValue")
		compare(label.text, data.site)
		verify(label.visible)
	}

	// With details that are too long for the screen, the link is scrolled into view when it takes
	// the focus. Up on the link moves the focus to the details, and Down at their end moves it back.
	function test_installerDialogWebsiteLinkScrolling() {
		Global.keyNavigationEnabled = true
		Theme.screenSize = Theme.FiveInch
		setAvailableInstallerInformation({ CompanyName: root.longCompanyName, CompanySite: "https://example.com" })
		tryCompare(Services.installerInformation, "companyName", root.longCompanyName)
		const dialog = dialogLayer.open(installerDialogComponent, { websiteIsLink: true })
		const view = findNamed(dialog.contentItem, "detailsView")
		const link = findNamed(dialog.contentItem, "websiteLink")
		tryVerify(function() { return dialog.acceptButton.activeFocus }, 5000, "Close did not take focus")
		tryVerify(function() { return view.scrollable }, 5000, "The details fit on the screen")
		compare(view.contentY, 0)

		keyClick(Qt.Key_Up)
		verify(link.activeFocus, "Up did not move the focus to the link")
		const linkY = link.mapToItem(view, 0, 0).y
		verify(linkY >= 0 && linkY + link.height <= view.height, "The link is not in view")

		keyClick(Qt.Key_Up)
		verify(view.activeFocus, "Up on the link did not move the focus to the details")
		keyClick(Qt.Key_Up)
		verify(!view.atYEnd, "Up did not scroll")
		while (!view.atYEnd) {
			keyClick(Qt.Key_Down)
		}
		keyClick(Qt.Key_Down)
		verify(link.activeFocus, "Down at the end did not move the focus to the link")
	}

	// In portrait, the focus starts on the first row of the list of details, which is scrolled into
	// view. Up on the first row moves the focus to the details, which scroll, and Down at their end
	// moves it back to the list. Down moves to the next row, which is scrolled into view. Down on the
	// last row leaves the focus there, and Escape closes the dialog.
	function test_installerDialogDetailsListKeyNavigation() {
		Global.keyNavigationEnabled = true
		Theme.screenSize = Theme.Portrait
		setAvailableInstallerInformation({ CompanyName: root.longCompanyName, ContactName: "Jo",
				CompanySite: "https://example.com" })
		tryCompare(Services.installerInformation, "companyName", root.longCompanyName)
		const dialog = dialogLayer.open(installerDialogComponent, { websiteIsLink: true })
		const view = findNamed(dialog.contentItem, "detailsView")
		const contactItem = findNamed(dialog.contentItem, "contactItem")
		const linkItem = findNamed(dialog.contentItem, "websiteLinkItem")
		const isInView = (item) => {
			const y = item.mapToItem(view, 0, 0).y
			return y >= 0 && y + item.height <= view.height
		}
		tryVerify(function() { return contactItem.activeFocus }, 5000, "The first row did not take focus")
		tryVerify(function() { return view.scrollable }, 5000, "The details fit on the screen")
		// The details are laid out again on their next polish once the logo has loaded, and a row
		// lays out its text on its next polish.
		tryCompare(findNamed(dialog.contentItem, "installerLogo"), "status", Image.Ready)
		verify(waitForPolish(findNamed(dialog.contentItem, "detailsList").parent))
		verify(waitForPolish(contactItem.contentItem))
		verify(isInView(contactItem), "The first row is not in view")

		keyClick(Qt.Key_Up)
		verify(view.activeFocus, "Up on the first row did not move the focus to the details")
		const previousY = view.contentY
		keyClick(Qt.Key_Up)
		verify(view.contentY < previousY, "Up did not scroll")
		while (!view.atYEnd) {
			keyClick(Qt.Key_Down)
		}
		keyClick(Qt.Key_Down)
		verify(contactItem.activeFocus, "Down at the end did not move the focus to the list")

		// Scroll the details back to the start, as a swipe can.
		view.contentY = 0
		verify(!isInView(linkItem))
		keyClick(Qt.Key_Down)
		verify(linkItem.activeFocus, "Down did not move the focus to the next row")
		verify(isInView(linkItem), "The row that took the focus is not in view")
		keyClick(Qt.Key_Down)
		verify(linkItem.activeFocus, "Down moved the focus from the last row")
		keyClick(Qt.Key_Escape)
		tryVerify(function() { return !dialog.visible }, 5000, "Escape did not close the dialog")
	}
}
