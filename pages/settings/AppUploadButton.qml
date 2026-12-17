/*
** Copyright (C) 2026 Victron Energy B.V.
** See LICENSE.txt for license information.
*/

import QtQuick
import Victron.VenusOS

/*
	The button that adds or updates an app, with a caption under it.

	Via VRM, the file is sent through VRM's relay. If VRM does not provide the relay's address, the
	button is turned off, its caption says so, and pressing it shows a toast that says so.
*/
ListButton {
	id: root

	// True if the button can be pressed, unless it is turned off via VRM.
	property bool available
	// The caption, unless the button is turned off via VRM.
	property string caption

	//% "Not available via VRM currently."
	readonly property string _notViaVrmText: qsTrId("appuploadbutton_not_via_vrm")

	readonly property bool _offViaVrm: BackendConnection.vrm && BackendConnection.gxRelayUrl.length === 0

	interactive: available && !_offViaVrm

	contentItem: ListButtonCaptionContent {
		listItem: root
		caption: root._offViaVrm ? root._notViaVrmText : root.caption
	}

	background: ListSettingBackground {
		color: root.flat ? "transparent" : Theme.color_listItem_background
		indicatorColor: root.backgroundIndicatorColor

		MouseArea {
			anchors.fill: parent
			enabled: !root.clickable && (root._offViaVrm || !root.userHasWriteAccess)
			onClicked: {
				// A user without write access is told that first, as by any other ListButton.
				if (root.checkWriteAccessLevel() && root._offViaVrm) {
					Global.showToastNotification(VenusOS.Notification_Info, root._notViaVrmText)
				}
			}
		}
	}

	// ListButton's own handler tells a user without write access, and otherwise does nothing while
	// the button is turned off.
	Keys.onSpacePressed: {
		if (root._offViaVrm && root.userHasWriteAccess) {
			Global.showToastNotification(VenusOS.Notification_Info, root._notViaVrmText)
		}
	}
}
