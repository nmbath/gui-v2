/*
** Copyright (C) 2026 Victron Energy B.V.
** See LICENSE.txt for license information.
*/

import QtQuick
import Victron.VenusOS

ModalDialog {
	id: root

	required property string url

	dialogDoneOptions: VenusOS.ModalDialog_DoneOptions_NoOptions
	header: null
	footer: null
	backgroundColor: Theme.color_white // provide start contrast to QR code image
	contentItem: Item {
		id: quietZone

		Image {
			// i.e. if a QR code (including quiet zone) is 100 px wide, the
			// quiet zone will be 30px wide, or 15px on each side.
			readonly property real _quietZoneFractionalSize: 0.3
			readonly property int qrCodeSize: quietZone.height * (1 - _quietZoneFractionalSize)

			anchors.centerIn: parent
			source: `image://QZXing/encode/${root.url}?correctionLevel=M&format=qrcode`
			sourceSize: Qt.size(qrCodeSize, qrCodeSize)
			fillMode: Image.PreserveAspectFit
		}

		CloseButton {
			anchors {
				right: parent.right
				top: parent.top
				rightMargin: Theme.geometry_modalDialog_content_spacing
			}
			onClicked: root.close()
		}
	}
}
