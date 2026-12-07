/*
** Copyright (C) 2026 Victron Energy B.V.
** See LICENSE.txt for license information.
*/

import QtQuick
import QtTest
import Victron.VenusOS

// Tests the installer's details that venus-app-manager publishes: the button in each status bar,
// which shows the installer's logo in landscape and the installer's icon in portrait, and the
// dialog that the button opens.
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
	// A white icon: a 32 x 32 PNG image.
	readonly property string pngIcon: "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAACAAAAAgCAYAAABzenr0AAAAKUlEQVR42u3OIQEAAAACIP+f1hkWWEB6FgEBAQEBAQEBAQEBAQEBgXdgl/rw4tnPBf0AAAAASUVORK5CYII="
	// A company name of 30 lines, which is too long to show on any screen.
	readonly property string longCompanyName: Array.from({ length: 30 }, (_, i) => "Line " + (i + 1)).join("\n")

	name: "InstallerInformationTest"
	when: windowShown
	// TestCase is invisible, so a child cannot take active focus. The key tests need that, and a
	// dialog opens only in a visible window.
	visible: true
	width: 1100
	height: 900

	// Stands in for MainView: the properties that the status bars and pages use. The page that is
	// shown has the Controls button in the status bar.
	QtObject {
		id: mockMainView

		property bool cardsActive
		property bool notificationButtonsEnabled
		property bool allowPageAnimations
		readonly property QtObject currentPage: QtObject {
			readonly property int topLeftButton: VenusOS.StatusBar_LeftButton_ControlsInactive
		}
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

	function initTestCase() {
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
		Theme.screenSize = root.initialScreenSize
		Theme.colorScheme = root.initialColorScheme
		// Clear the values instead of removing the service: removing it destroys the items that
		// Services.installerInformation reads, which then ignores any later values.
		setInstallerInformation({ CompanyName: "", ContactName: "", ContactEmail: "", CompanySite: "",
				Telephone: "", Logo: "", Icon: "" })
		tryCompare(Services.installerInformation, "available", false)
	}

	// Sets the installer's details on the mock backend. cleanup() clears them.
	function setInstallerInformation(details) {
		for (const name in details) {
			MockManager.setValue(root.installerServiceUid + "/InstallerInformation/" + name, details[name])
		}
	}

	// Sets the company name, the logo and the icon, which make the installer's details available,
	// and then the other details.
	function setAvailableInstallerInformation(details) {
		setInstallerInformation(Object.assign({ CompanyName: "Installer Co", Logo: root.smallPngLogo,
				Icon: root.pngIcon }, details))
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
	// installer's button and the Controls button.
	function createStatusBar(layout) {
		const holder = createTemporaryObject(layout === "portrait" ? portraitComponent : landscapeComponent, root)
		verify(holder !== null)
		const installer = findItem(holder, child => child instanceof InstallerButton)
		verify(installer !== null, "Cannot find the installer button")
		const controls = findItem(holder, child => child instanceof StatusBarButton
				&& String(child.icon.source).endsWith("/icon_controls_off_32.svg"))
		verify(controls !== null, "Cannot find the Controls button")
		return { pageStack: holder.pageStack, installer: installer, controls: controls }
	}

	function test_available_data() {
		return [
			{ tag: "no company name", missing: "CompanyName" },
			{ tag: "no logo", missing: "Logo" },
			{ tag: "no icon", missing: "Icon" },
		]
	}

	// The installer's details are available only while the company name, the logo and the icon
	// are all set.
	function test_available(data) {
		const details = { CompanyName: "Installer Co", Logo: root.smallPngLogo, Icon: root.pngIcon,
				ContactName: "Jo Example" }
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
			{ tag: "landscape", layout: "landscape", screen: Theme.FiveInch, image: root.smallPngLogo },
			{ tag: "portrait", layout: "portrait", screen: Theme.Portrait, image: root.pngIcon },
		]
	}

	// The status bar shows the installer's button only while the installer's details are available
	// and no page is open. The button shows the logo in landscape, and the icon in portrait. It is
	// just before the Controls button. In landscape, it is the left-most button, and takes the
	// Controls button's left inset.
	function test_statusBarButton(data) {
		Theme.screenSize = data.screen
		const bar = createStatusBar(data.layout)
		const installer = bar.installer
		const controls = bar.controls
		verify(!installer.visible)
		if (data.layout === "landscape") {
			compare(controls.leftInset, Theme.geometry_statusBar_horizontalMargin)
		}

		setAvailableInstallerInformation({})
		tryVerify(function() { return installer.visible })
		compare(String(findNamed(installer, "installerLogo").source), data.image)
		// A RowLayout places its items on its next polish.
		tryVerify(function() { return controls.x === installer.x + installer.width }, 5000,
				"The Controls button is not just after the installer button")
		if (data.layout === "landscape") {
			compare(installer.x, 0)
			compare(installer.leftInset, Theme.geometry_statusBar_horizontalMargin)
			compare(controls.leftInset, 0)
		}

		setInstallerInformation({ CompanyName: "" })
		tryVerify(function() { return !installer.visible })
		if (data.layout === "landscape") {
			compare(controls.leftInset, Theme.geometry_statusBar_horizontalMargin)
		}

		setInstallerInformation({ CompanyName: "Installer Co" })
		tryVerify(function() { return installer.visible })
		bar.pageStack.pushPage(pageComponent, {})
		tryVerify(function() { return !installer.visible }, 5000, "The button is shown while a page is open")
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
			{ tag: "small PNG", screen: Theme.FiveInch, showIcon: false, image: root.smallPngLogo,
				imageWidth: 40, imageHeight: 10, scalable: false },
			{ tag: "large PNG", screen: Theme.FiveInch, showIcon: false, image: root.largePngLogo,
				imageWidth: 400, imageHeight: 100, scalable: false },
			// An SVG image is drawn as large as fits.
			{ tag: "SVG", screen: Theme.SevenInch, showIcon: false, image: root.svgLogo,
				imageWidth: 300, imageHeight: 30, scalable: true },
			// The icon is drawn in the space of an icon in a status bar button.
			{ tag: "icon", screen: Theme.Portrait, showIcon: true, image: root.pngIcon,
				imageWidth: 32, imageHeight: 32, scalable: false },
			{ tag: "icon too large", screen: Theme.Portrait, showIcon: true, image: root.largePngLogo,
				imageWidth: 400, imageHeight: 100, scalable: false },
		]
	}

	// The logo, or the icon, is as large as fits in its maximum size, keeping its shape, but a PNG
	// image is not made larger than it is. It is centered in the button, with the same space each
	// side as an icon has in a status bar button.
	function test_installerLogoSize(data) {
		Theme.screenSize = data.screen
		setInstallerInformation(data.showIcon ? { Icon: data.image } : { Logo: data.image })
		// Different insets on each side, so that the logo is only centered if they are allowed for.
		const installer = createTemporaryObject(installerButtonComponent, root, {
			showIcon: data.showIcon,
			leftInset: Theme.geometry_statusBar_horizontalMargin,
			bottomInset: Theme.geometry_statusBar_spacing,
		})
		verify(installer !== null)
		const logo = findNamed(installer, "installerLogo")
		tryCompare(logo, "status", Image.Ready)

		const maximumWidth = data.showIcon ? Theme.geometry_icon_size_medium
				: Theme.geometry_statusBar_installerLogo_maximumWidth
		const maximumHeight = data.showIcon ? Theme.geometry_icon_size_medium
				: Theme.geometry_statusBar_installerLogo_maximumHeight
		const scale = Math.min(maximumWidth / data.imageWidth, maximumHeight / data.imageHeight,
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

	// The details that are not set are left out, and so is the QR code without a website.
	function test_installerDialogOmitsEmptyDetails() {
		setAvailableInstallerInformation({ CompanyName: "Minimal Co" })
		const dialog = dialogLayer.open(installerDialogComponent)
		compare(findNamed(dialog.contentItem, "companyName").text, "Minimal Co")
		for (const name of [ "contactValue", "telephoneValue", "emailValue", "websiteValue" ]) {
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

	// The dialog shows each detail, and a QR code for the website: beside the details in
	// landscape, and under them in portrait.
	function test_installerDialogDetails(data) {
		// Unit tests do not register the QZXing image provider. Qt lowercases the provider id in the warning.
		ignoreWarning(/Invalid image provider: image:\/\/qzxing\//)
		Theme.screenSize = data.screen
		const details = {
			CompanyName: "Installer Co",
			ContactName: "Jo Example",
			ContactEmail: "support@example.com",
			CompanySite: "https://example.com/path?q=1",
			Telephone: "+31 36 535 97 00",
			Logo: root.svgLogo,
			Icon: root.pngIcon,
		}
		setInstallerInformation(details)
		tryCompare(Services.installerInformation, "companySite", details.CompanySite)
		const dialog = dialogLayer.open(installerDialogComponent)

		const names = {
			companyName: details.CompanyName,
			contactValue: details.ContactName,
			telephoneValue: details.Telephone,
			emailValue: details.ContactEmail,
			websiteValue: details.CompanySite,
		}
		for (const name in names) {
			const label = findNamed(dialog.contentItem, name)
			compare(label.text, names[name])
			verify(label.visible, name + " is not shown")
		}
		const logo = findNamed(dialog.contentItem, "installerLogo")
		tryCompare(logo, "status", Image.Ready)
		verify(logo.width <= Theme.geometry_installerDialog_logo_maximumWidth)
		verify(logo.height <= Theme.geometry_installerDialog_logo_maximumHeight)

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
		if (data.portrait) {
			verify(qrPos.y >= detailsPos.y + detailsColumn.height - 1)
		} else {
			verify(qrPos.x >= detailsPos.x + detailsColumn.width - 1)
		}
	}

	function test_installerDialogScrolls_data() {
		return test_installerDialogDetails_data()
	}

	// Details that are too long for the screen scroll, and do not cover the Close button.
	function test_installerDialogScrolls(data) {
		Theme.screenSize = data.screen
		setInstallerInformation({ CompanyName: root.longCompanyName })
		tryCompare(Services.installerInformation, "companyName", root.longCompanyName)
		const dialog = dialogLayer.open(installerDialogComponent)
		const view = findNamed(dialog.contentItem, "detailsView")
		tryVerify(function() { return view.scrollable }, 5000, "The details fit on the screen")
		verify(dialog.height <= Theme.geometry_screen_height)
		verify(view.clip)
		const viewBottom = view.mapToItem(null, 0, view.height).y
		verify(viewBottom <= dialog.footer.mapToItem(null, 0, 0).y + 0.5, "The details cover the Close button")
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
}
