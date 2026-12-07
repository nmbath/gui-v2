/*
** Copyright (C) 2026 Victron Energy B.V.
** See LICENSE.txt for license information.
*/

import QtQuick
import Victron.VenusOS

// A status bar button that shows the installer's logo, or icon, and opens the installer's details.
StatusBarButton {
	id: root

	// True to show the installer's icon, which is a small square, instead of the logo.
	property bool showIcon

	contentItem: Item {
		// The same space each side of the logo as each side of an icon in a button.
		implicitWidth: installerLogo.width + Theme.geometry_statusBar_button_height - Theme.geometry_icon_size_medium
		implicitHeight: installerLogo.height

		InstallerLogo {
			id: installerLogo

			objectName: "installerLogo"
			anchors.centerIn: parent
			source: (root.showIcon ? Services.installerInformation?.icon : Services.installerInformation?.logo) ?? ""
			maximumWidth: root.showIcon ? Theme.geometry_icon_size_medium : Theme.geometry_statusBar_installerLogo_maximumWidth
			maximumHeight: root.showIcon ? Theme.geometry_icon_size_medium : Theme.geometry_statusBar_installerLogo_maximumHeight
		}
	}

	onClicked: Global.dialogLayer?.open(installerDialogComponent)

	Component {
		id: installerDialogComponent

		InstallerDialog {}
	}
}
