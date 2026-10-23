/*
** Copyright (C) 2024 Victron Energy B.V.
** See LICENSE.txt for license information.
*/

import QtQuick
import Victron.VenusOS

Page {
	id: root

	//% "Inverter/Chargers"
	title: qsTrId("inverter_chargers_title")

	GradientListView {
		// com.victronenergy.charger services are not listed, as they are shown as DC inputs instead.
		model: Services.inverterChargers.model
		delegate: ListNavigation {
			text: model.device.name
			secondaryText: VenusOS.system_stateToText(stateItem.value)

			onClicked: {
				Global.pageManager.pushPage("/pages/invertercharger/OverviewInverterChargerPage.qml",
						{ "serviceUid": model.device.serviceUid })
			}

			VeQuickItem {
				id: stateItem
				uid: model.device.serviceUid + "/State"
			}
		}
	}
}
