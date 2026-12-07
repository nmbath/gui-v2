/*
** Copyright (C) 2026 Victron Energy B.V.
** See LICENSE.txt for license information.
*/

import QtQuick
import Victron.VenusOS

// The installer's details, which venus-app-manager publishes from a branding package (.gxb).
QtObject {
	id: root

	readonly property string serviceUid: BackendConnection.serviceUidForType("appmanager")

	// The details are shown only when the company name, the logo and the icon are all set, as a
	// branding package has its installer's details only when it has all three.
	readonly property bool available: companyName.length > 0 && logo.length > 0 && icon.length > 0

	readonly property string companyName: _companyName.value ?? ""
	readonly property string contactName: _contactName.value ?? ""
	readonly property string contactEmail: _contactEmail.value ?? ""
	readonly property string companySite: _companySite.value ?? ""
	readonly property string telephone: _telephone.value ?? ""
	// Data: URLs, such as "data:image/png;base64,..." followed by the image in base64. The icon is
	// a square image, for where there is no room for the logo.
	readonly property string logo: _logo.value ?? ""
	readonly property string icon: _icon.value ?? ""

	readonly property VeQuickItem _companyName: VeQuickItem {
		uid: root.serviceUid + "/InstallerInformation/CompanyName"
	}
	readonly property VeQuickItem _contactName: VeQuickItem {
		uid: root.serviceUid + "/InstallerInformation/ContactName"
	}
	readonly property VeQuickItem _contactEmail: VeQuickItem {
		uid: root.serviceUid + "/InstallerInformation/ContactEmail"
	}
	readonly property VeQuickItem _companySite: VeQuickItem {
		uid: root.serviceUid + "/InstallerInformation/CompanySite"
	}
	readonly property VeQuickItem _telephone: VeQuickItem {
		uid: root.serviceUid + "/InstallerInformation/Telephone"
	}
	readonly property VeQuickItem _logo: VeQuickItem {
		uid: root.serviceUid + "/InstallerInformation/Logo"
	}
	readonly property VeQuickItem _icon: VeQuickItem {
		uid: root.serviceUid + "/InstallerInformation/Icon"
	}
}