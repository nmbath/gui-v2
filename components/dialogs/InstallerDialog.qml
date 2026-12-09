/*
** Copyright (C) 2026 Victron Energy B.V.
** See LICENSE.txt for license information.
*/

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.impl as CP
import Victron.VenusOS

// Shows the installer's details, which venus-app-manager publishes from a branding package (.gxb).
// In landscape, the details are in two columns, and Close closes the dialog. Except on wasm, a QR
// code for the website is beside the details. In portrait, the dialog has a title and an X that
// closes it, the details are a list of rows, and there is no QR code.
ModalDialog {
	id: root

	readonly property InstallerInformation information: Services.installerInformation
	readonly property bool hasContact: information.contactName.length > 0
	readonly property bool hasTelephone: information.telephone.length > 0
	readonly property bool hasEmail: information.contactEmail.length > 0
	readonly property bool hasWebsite: information.companySite.length > 0
	readonly property bool portrait: Theme.screenSize === Theme.Portrait
	readonly property string websiteQrSource: hasWebsite
			? "image://QZXing/encode/" + information.companySite + "?correctionLevel=M&format=qrcode"
			: ""
	// On wasm, the website is a link that opens it in a new browser tab, and there is no QR code.
	property bool websiteIsLink: Qt.platform.os === "wasm"
	readonly property bool showsQrCode: hasWebsite && !websiteIsLink && !portrait
	// The width of the QR code, with the white border around it.
	readonly property real qrCodeWidth: Theme.geometry_icon_size_medium * 4 + Theme.geometry_modalDialog_content_spacing
	// The address that the website link opens, or "" if the link must not open the website. The
	// installer can set any text as the website, so the link opens only an http or https address,
	// and a website with no scheme, such as www.example.com, is opened with https://.
	// BackendConnection.openUrl() puts the address in a script that the browser runs, so an
	// address with a quote, a backslash or a space is not opened.
	readonly property string websiteUrl: {
		const site = information.companySite
		// A colon followed by a digit starts a port number, not a scheme.
		const url = /^https?:\/\//i.test(site) ? site
				: /^[a-z][a-z0-9+.-]*:(?!\d)/i.test(site) ? ""
				: "https://" + site
		return site.length > 0 && /^[^\s"'\\]+$/.test(url) ? url : ""
	}

	// The titles of the details, in both layouts.
	//% "Contact"
	readonly property string contactTitle: qsTrId("installerdialog_contact")
	//% "Phone"
	readonly property string telephoneTitle: qsTrId("installerdialog_phone")
	//% "Email"
	readonly property string emailTitle: qsTrId("installerdialog_email")
	//% "Website"
	readonly property string websiteTitle: qsTrId("installerdialog_website")

	// In portrait, the contact, phone, email and website are a list below the company name, if the
	// installer has set any of them.
	readonly property bool showsDetailsList: portrait && (hasContact || hasTelephone || hasEmail || hasWebsite)
	// With key navigation, the item that Down moves the focus to at the end of the details: the
	// website link in landscape, or the list of details in portrait. It is null if there is none.
	readonly property Item itemAfterDetails: portrait ? (showsDetailsList ? detailsList : null)
			: websiteLink.enabled ? websiteLink
			: null

	//% "Installer info"
	title: qsTrId("installerdialog_title")
	dialogDoneOptions: portrait ? VenusOS.ModalDialog_DoneOptions_CancelOnly : VenusOS.ModalDialog_DoneOptions_OkOnly
	//% "Close"
	acceptText: qsTrId("installerdialog_close")
	// In landscape, the company name under the logo stands in for a title, so the dialog has no
	// header bar. The space above the logo is half of the space beside the details. In portrait,
	// the header shows the title and the X, and the dialog has the page's background color, so
	// that the rows of the list of details stand out from it.
	header.visible: portrait
	// Other dialogs are at least as wide as ModalDialog's background. This one is as wide as its
	// content, so that it can be narrower without a QR code.
	background.implicitWidth: implicitContentWidth
	topPadding: topInset + (portrait ? Theme.geometry_modalDialog_topPadding
			: Theme.geometry_modalDialog_content_horizontalMargin / 2)
	backgroundColor: portrait ? Theme.color_page_background : Theme.color_background_secondary
	footer.visible: !portrait
	footer.focus: !portrait
	// Up on Close moves the focus to the website link, if there is one, or else to the details, if
	// there is more of them to show.
	footer.KeyNavigation.up: !Global.keyNavigationEnabled ? null
			: itemAfterDetails ?? (detailsView.scrollable ? detailsView : null)

	contentItem: ModalDialog.FocusableContentItem {
		dialog: root

		// In landscape, the focus starts on Close. In portrait, it starts in the details.
		focus: root.portrait
		// In landscape without a QR code, the dialog leaves out the space for it, so that the
		// details are as wide as they are beside a QR code.
		implicitWidth: Theme.geometry_installerDialog_width
				- (root.portrait || root.showsQrCode ? 0 : root.qrCodeWidth + Theme.geometry_modalDialog_content_spacing)
		implicitHeight: content.implicitHeight

		// The details can be too long for the screen, so they scroll.
		Flickable {
			id: detailsView

			readonly property bool scrollable: contentHeight > height

			// Scrolls by half of the view, so that some of the details that were shown stay in
			// view. Returns false if the view is already at that end. direction is -1 for up, and 1
			// for down.
			function scrollBy(direction) {
				const y = Math.max(0, Math.min(contentHeight - height, contentY + direction * height / 2))
				if (y === contentY) {
					return false
				}
				contentY = y
				return true
			}

			// Scrolls as little as possible to show all of item, which is in the details.
			function scrollToShow(item) {
				const top = item.mapToItem(contentItem, 0, 0).y
				const y = Math.max(Math.min(contentY, top), top + item.height - height)
				contentY = Math.max(0, Math.min(contentHeight - height, y))
			}

			objectName: "detailsView"
			anchors.fill: parent
			contentHeight: content.height
			boundsBehavior: Flickable.StopAtBounds
			maximumFlickVelocity: Theme.geometry_flickable_maximumFlickVelocity
			flickDeceleration: Theme.geometry_flickable_flickDeceleration
			clip: true
			focus: !root.showsDetailsList

			KeyNavigationHighlight.active: activeFocus
			// Up and Down scroll the details. At the end, Down moves the focus to the website link
			// or the list of details, if there is one. Otherwise, it is not handled here, so in
			// landscape it moves the focus to Close.
			// Up and Down that the item after the details does not handle also come here. Up moves
			// the focus to the details, if they can scroll. Down is not handled, so in landscape it
			// moves the focus to Close, and in portrait the focus stays where it is.
			Keys.onUpPressed: (event) => {
				if (activeFocus) {
					event.accepted = scrollBy(-1)
				} else if (scrollable) {
					forceActiveFocus()
					event.accepted = true
				} else {
					event.accepted = false
				}
			}
			Keys.onDownPressed: (event) => {
				if (!activeFocus) {
					event.accepted = false
				} else if (scrollBy(1)) {
					event.accepted = true
				} else if (root.itemAfterDetails) {
					root.itemAfterDetails.forceActiveFocus()
					event.accepted = true
				} else {
					event.accepted = false
				}
			}
			Keys.enabled: Global.keyNavigationEnabled

			ScrollBar.vertical: ScrollBar {}

			ColumnLayout {
				id: content

				width: detailsView.width
				spacing: Theme.geometry_modalDialog_content_spacing

				RowLayout {
					Layout.fillWidth: true
					Layout.leftMargin: Theme.geometry_modalDialog_content_horizontalMargin
					Layout.rightMargin: Theme.geometry_modalDialog_content_horizontalMargin
					spacing: Theme.geometry_modalDialog_content_spacing

					ColumnLayout {
						objectName: "details"
						Layout.fillWidth: true
						Layout.alignment: Qt.AlignTop
						spacing: Theme.geometry_modalDialog_content_spacing

						InstallerLogo {
							objectName: "installerLogo"
							source: root.information.logo
							maximumWidth: Theme.geometry_installerDialog_logo_maximumWidth
							maximumHeight: Theme.geometry_installerDialog_logo_maximumHeight
							Layout.alignment: Qt.AlignLeft
						}

						Label {
							objectName: "companyName"
							text: root.information.companyName
							color: Theme.color_font_primary
							font.pixelSize: Theme.font_size_body3
							wrapMode: Text.Wrap
							Layout.fillWidth: true
						}

						// In portrait, the list of details below shows them instead.
						GridLayout {
							visible: !root.portrait
							columns: 2
							columnSpacing: Theme.geometry_modalDialog_content_spacing
							rowSpacing: Theme.geometry_modalDialog_content_spacing
							Layout.fillWidth: true

							Label {
								text: root.contactTitle
								color: Theme.color_font_primary
								font.pixelSize: Theme.font_dialog_body_size
								visible: contactValue.visible
							}
							Label {
								id: contactValue
								objectName: "contactValue"
								text: root.information.contactName
								color: Theme.color_font_secondary
								font.pixelSize: Theme.font_dialog_body_size
								wrapMode: Text.Wrap
								visible: text.length > 0
								Layout.fillWidth: true
							}

							Label {
								text: root.telephoneTitle
								color: Theme.color_font_primary
								font.pixelSize: Theme.font_dialog_body_size
								visible: telephoneValue.visible
							}
							Label {
								id: telephoneValue
								objectName: "telephoneValue"
								text: root.information.telephone
								color: Theme.color_font_secondary
								font.pixelSize: Theme.font_dialog_body_size
								wrapMode: Text.Wrap
								visible: text.length > 0
								Layout.fillWidth: true
							}

							Label {
								text: root.emailTitle
								color: Theme.color_font_primary
								font.pixelSize: Theme.font_dialog_body_size
								visible: emailValue.visible
							}
							Label {
								id: emailValue
								objectName: "emailValue"
								text: root.information.contactEmail
								color: Theme.color_font_secondary
								font.pixelSize: Theme.font_dialog_body_size
								wrapMode: Text.Wrap
								visible: text.length > 0
								Layout.fillWidth: true
							}

							Label {
								text: root.websiteTitle
								color: Theme.color_font_primary
								font.pixelSize: Theme.font_dialog_body_size
								visible: websiteLink.visible
							}
							// On wasm, the website is a link. Elsewhere, the button is disabled, so the
							// website is only text.
							Button {
								id: websiteLink

								objectName: "websiteLink"
								visible: websiteValue.text.length > 0
								enabled: root.websiteIsLink && root.websiteUrl.length > 0
								focusPolicy: enabled ? Qt.TabFocus : Qt.NoFocus
								topPadding: 0
								bottomPadding: 0
								leftPadding: 0
								rightPadding: 0
								defaultBackgroundHeight: 0
								Layout.fillWidth: true
								// Only as wide as the website, so that the link's icon is beside it.
								Layout.maximumWidth: implicitWidth

								KeyNavigation.up: Global.keyNavigationEnabled && detailsView.scrollable ? detailsView : null
								KeyNavigation.down: Global.keyNavigationEnabled ? root.footer : null

								onActiveFocusChanged: {
									if (activeFocus) {
										detailsView.scrollToShow(websiteLink)
									}
								}
								onClicked: BackendConnection.openUrl(root.websiteUrl)

								contentItem: Label {
									id: websiteValue
									objectName: "websiteValue"
									text: root.information.companySite
									color: Theme.color_font_secondary
									font.pixelSize: Theme.font_dialog_body_size
									wrapMode: Text.Wrap
									rightPadding: linkIcon.visible
											? linkIcon.width + Theme.geometry_modalDialog_content_spacing / 2
											: 0

									CP.ColorImage {
										id: linkIcon
										anchors {
											right: parent.right
											verticalCenter: parent.verticalCenter
										}
										source: "qrc:/images/icon_open_link_32.svg"
										color: Theme.color_button_icon
										visible: websiteLink.enabled
									}
								}
							}
						}
					}

					Loader {
						Layout.alignment: Qt.AlignVCenter
						active: root.showsQrCode
						// Hidden without a QR code, so that the layout leaves no space for it.
						visible: active
						sourceComponent: qrColumn
					}
				}

				// In portrait, the details are a list below the company name, and there is no QR code.
				SettingsColumn {
					id: detailsList

					objectName: "detailsList"
					visible: root.showsDetailsList
					// The space beside the list lines up the background of each row with the company
					// name.
					Layout.leftMargin: Math.max(0, Theme.geometry_modalDialog_content_horizontalMargin
							- Theme.geometry_page_content_horizontalMargin)
					Layout.rightMargin: Math.max(0, Theme.geometry_modalDialog_content_horizontalMargin
							- Theme.geometry_page_content_horizontalMargin)
					Layout.fillWidth: true
					focus: root.showsDetailsList

					ListText {
						id: contactItem

						objectName: "contactItem"
						text: root.contactTitle
						secondaryText: root.information.contactName
						preferredVisible: root.hasContact

						onActiveFocusChanged: {
							if (activeFocus) {
								detailsView.scrollToShow(contactItem)
							}
						}
					}

					ListText {
						id: telephoneItem

						objectName: "telephoneItem"
						text: root.telephoneTitle
						secondaryText: root.information.telephone
						preferredVisible: root.hasTelephone

						onActiveFocusChanged: {
							if (activeFocus) {
								detailsView.scrollToShow(telephoneItem)
							}
						}
					}

					ListText {
						id: emailItem

						objectName: "emailItem"
						text: root.emailTitle
						secondaryText: root.information.contactEmail
						preferredVisible: root.hasEmail

						onActiveFocusChanged: {
							if (activeFocus) {
								detailsView.scrollToShow(emailItem)
							}
						}
					}

					// On wasm, the website is a link, which shows the website.
					ListLink {
						id: websiteLinkItem

						objectName: "websiteLinkItem"
						text: root.websiteTitle
						url: root.websiteUrl
						linkText: root.information.companySite
						mode: VenusOS.ListLink_Mode_LinkButton
						preferredVisible: root.websiteIsLink && root.websiteUrl.length > 0

						onActiveFocusChanged: {
							if (activeFocus) {
								detailsView.scrollToShow(websiteLinkItem)
							}
						}
					}

					// Elsewhere, or if the link cannot open the website, the website is only text.
					ListText {
						id: websiteTextItem

						objectName: "websiteTextItem"
						text: root.websiteTitle
						secondaryText: root.information.companySite
						preferredVisible: root.hasWebsite && !websiteLinkItem.preferredVisible

						onActiveFocusChanged: {
							if (activeFocus) {
								detailsView.scrollToShow(websiteTextItem)
							}
						}
					}
				}
			}
		}
	}

	Component {
		id: qrColumn

		Column {
			objectName: "websiteQr"
			spacing: Theme.geometry_modalDialog_content_spacing

			// A QR code must be dark on light to be scanned reliably, so it has a white background.
			Rectangle {
				color: Theme.color_white
				width: root.qrCodeWidth
				height: width

				Image {
					objectName: "websiteQrImage"
					readonly property int qrCodeSize: Theme.geometry_icon_size_medium * 4
					anchors.fill: parent
					anchors.margins: Theme.geometry_modalDialog_content_spacing / 2
					source: root.websiteQrSource
					sourceSize: Qt.size(qrCodeSize, qrCodeSize)
					fillMode: Image.PreserveAspectFit
				}
			}

			Label {
				width: parent.width
				horizontalAlignment: Text.AlignHCenter
				color: Theme.color_font_secondary
				font.pixelSize: Theme.font_size_caption
				wrapMode: Text.Wrap
				//% "Scan for website"
				text: qsTrId("installerdialog_scan_for_website")
			}
		}
	}
}
