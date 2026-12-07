/*
** Copyright (C) 2026 Victron Energy B.V.
** See LICENSE.txt for license information.
*/

import QtQuick
import QtQuick.Layouts
import Victron.VenusOS

// Shows the installer's details, which venus-app-manager publishes from a branding package (.gxb).
ModalDialog {
	id: root

	readonly property InstallerInformation information: Services.installerInformation
	readonly property bool hasWebsite: information.companySite.length > 0
	readonly property bool portrait: Theme.screenSize === Theme.Portrait
	readonly property string websiteQrSource: hasWebsite
			? "image://QZXing/encode/" + information.companySite + "?correctionLevel=M&format=qrcode"
			: ""

	dialogDoneOptions: VenusOS.ModalDialog_DoneOptions_OkOnly
	//% "Close"
	acceptText: qsTrId("installerdialog_close")
	// The company name is shown under the logo, so the dialog has no title, and no header bar.
	header: null
	footer.focus: true
	// Up on Close moves the focus to the details, if there is more of them to show.
	footer.KeyNavigation.up: Global.keyNavigationEnabled && detailsView.scrollable ? detailsView : null

	contentItem: ModalDialog.FocusableContentItem {
		dialog: root

		focus: false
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

			objectName: "detailsView"
			anchors.fill: parent
			contentHeight: content.height
			boundsBehavior: Flickable.StopAtBounds
			maximumFlickVelocity: Theme.geometry_flickable_maximumFlickVelocity
			flickDeceleration: Theme.geometry_flickable_flickDeceleration
			clip: true
			focus: true

			KeyNavigationHighlight.active: activeFocus
			// At the end, Down is not handled here, so it moves the focus to Close.
			Keys.onUpPressed: (event) => event.accepted = scrollBy(-1)
			Keys.onDownPressed: (event) => event.accepted = scrollBy(1)
			Keys.enabled: Global.keyNavigationEnabled

			ScrollBar.vertical: ScrollBar {}

			ColumnLayout {
				id: content

				x: Theme.geometry_modalDialog_content_horizontalMargin
				width: detailsView.width - (2 * Theme.geometry_modalDialog_content_horizontalMargin)
				spacing: Theme.geometry_modalDialog_content_spacing

				RowLayout {
					Layout.fillWidth: true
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

						GridLayout {
							columns: 2
							columnSpacing: Theme.geometry_modalDialog_content_spacing
							rowSpacing: Theme.geometry_modalDialog_content_spacing
							Layout.fillWidth: true

							Label {
								//% "Contact:"
								text: qsTrId("installerdialog_contact")
								color: Theme.color_font_secondary
								font.pixelSize: Theme.font_size_caption
								visible: contactValue.visible
							}
							Label {
								id: contactValue
								objectName: "contactValue"
								text: root.information.contactName
								color: Theme.color_font_primary
								font.pixelSize: Theme.font_size_body2
								wrapMode: Text.Wrap
								visible: text.length > 0
								Layout.fillWidth: true
							}

							Label {
								//% "Telephone:"
								text: qsTrId("installerdialog_telephone")
								color: Theme.color_font_secondary
								font.pixelSize: Theme.font_size_caption
								visible: telephoneValue.visible
							}
							Label {
								id: telephoneValue
								objectName: "telephoneValue"
								text: root.information.telephone
								color: Theme.color_font_primary
								font.pixelSize: Theme.font_size_body2
								wrapMode: Text.Wrap
								visible: text.length > 0
								Layout.fillWidth: true
							}

							Label {
								//% "Email:"
								text: qsTrId("installerdialog_email")
								color: Theme.color_font_secondary
								font.pixelSize: Theme.font_size_caption
								visible: emailValue.visible
							}
							Label {
								id: emailValue
								objectName: "emailValue"
								text: root.information.contactEmail
								color: Theme.color_font_primary
								font.pixelSize: Theme.font_size_body2
								wrapMode: Text.Wrap
								visible: text.length > 0
								Layout.fillWidth: true
							}

							Label {
								//% "Website:"
								text: qsTrId("installerdialog_website")
								color: Theme.color_font_secondary
								font.pixelSize: Theme.font_size_caption
								visible: websiteValue.visible
							}
							Label {
								id: websiteValue
								objectName: "websiteValue"
								text: root.information.companySite
								color: Theme.color_font_primary
								font.pixelSize: Theme.font_size_body2
								wrapMode: Text.Wrap
								visible: text.length > 0
								Layout.fillWidth: true
							}
						}
					}

					Loader {
						Layout.alignment: Qt.AlignVCenter
						active: root.hasWebsite && !root.portrait
						sourceComponent: qrColumn
					}
				}

				Loader {
					Layout.alignment: Qt.AlignHCenter
					active: root.hasWebsite && root.portrait
					sourceComponent: qrColumn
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
				width: Theme.geometry_icon_size_medium * 4 + Theme.geometry_modalDialog_content_spacing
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
