/*
** Copyright (C) 2023 Victron Energy B.V.
** See LICENSE.txt for license information.
*/

import QtQuick
import QtQuick.Layouts
import Victron.VenusOS

OverviewWidget {
	id: root

	readonly property bool _showPhases: Services.solar.pvInverterDevices.count === 1
			&& Services.solar.devices.count === 0
	readonly property bool _canShowGraph: Services.solar.pvInverterDevices.count === 0
	readonly property bool _showGraph: _canShowGraph && root.size >= VenusOS.OverviewWidget_Size_M
	readonly property bool _showTarget: targetPower.valid && root.size >= VenusOS.OverviewWidget_Size_S

	onClicked: {
		const singleDeviceOnly = (Services.solar.devices.count + Services.solar.pvInverterDevices.count) === 1
		if (singleDeviceOnly && Services.solar.devices.count === 1) {
			Global.pageManager.pushPage("/pages/solar/SolarDevicePage.qml",
					{ "serviceUid": Services.solar.devices.firstObject.serviceUid })
		} else if (singleDeviceOnly && Services.solar.pvInverterDevices.count === 1) {
			Global.pageManager.pushPage("/pages/solar/PvInverterPage.qml",
					{ "serviceUid": Services.solar.pvInverterDevices.firstObject.serviceUid })
		} else {
			Global.pageManager.pushPage("/pages/solar/SolarInputListPage.qml", { "title": root.title })
		}
	}

	title: CommonWords.solar
	type: VenusOS.OverviewWidget_Type_Solar
	enabled: true
	preferredSize: _showPhases || _canShowGraph
			? VenusOS.OverviewWidget_PreferredSize_PreferLarge
			: VenusOS.OverviewWidget_PreferredSize_Any
	bottomPadding: _showGraph
			? Theme.geometry_overviewPage_widget_content_bottomMargin_large
			: Theme.geometry_overviewPage_widget_content_bottomMargin_small

	// Solar yield history is only available for PV chargers, and phase data is only available for
	// PV inverters. So, if there are only solar chargers, show the solar history; otherwise if
	// there is a single PV inverter, show its phase data.
	contentItem: ColumnLayout {
		spacing: Theme.geometry_overviewPage_widget_content_spacing

		WidgetHeader {
			text: root.title
			icon.source: "qrc:/images/solaryield.svg"
			Layout.fillWidth: true
			Layout.rightMargin: root._showTarget
					? targetLoader.width + Theme.geometry_overviewPage_widget_solar_target_rightMargin - root.rightPadding
					: 0
		}

		OverviewElectricalQuantityLabel {
			// In landscape, use the smaller font to leave enough space for the target.
			widgetSize: root._showTarget && Theme.screenSize !== Theme.Portrait ? VenusOS.OverviewWidget_Size_XS : root.size
			dataObject: Services.system.solar
			Layout.fillWidth: true
			Layout.fillHeight: !root._showGraph // when graph is shown, allow it to expand to full height
		}

		Loader {
			id: contentLoader

			sourceComponent: {
				if (root.size >= VenusOS.OverviewWidget_Size_M) {
					if (root._showPhases) {
						return phaseComponent
						} else if (root._showGraph) {
						// Only show the history graph when the widget is large enough for it.
						return historyComponent
					}
				}
				// If there are both chargers and inverters, do not show the history (as inverters
				// do not have history) and also do not show phase data (as we cannot combine the
				// phase data from inverters and chargers together).
				return null
			}

			Layout.fillWidth: true
			Layout.fillHeight: root._showGraph // do not stretch 3-phase display as it needs to anchor to widget bottom
			Layout.alignment: Qt.AlignBottom
		}
	}

	VeQuickItem {
		id: targetPower
		uid: Services.system.serviceUid + "/Pv/TargetPower"
	}

	Loader {
		id: targetLoader

		anchors {
			top: parent.top
			topMargin: Theme.geometry_overviewPage_widget_solar_target_verticalMargin
			right: parent.right
			rightMargin: Theme.geometry_overviewPage_widget_solar_target_rightMargin
		}
		z: 1
		active: root._showTarget
		sourceComponent: targetComponent
	}

	// The power that the solar array could deliver at the measured irradiance. This has the same
	// style as the starter battery in the battery widget.
	Component {
		id: targetComponent

		Rectangle {
			implicitWidth: Theme.geometry_overviewPage_widget_solar_target_width
			implicitHeight: targetOutline.height + (2 * Theme.geometry_overviewPage_widget_solar_target_margin)
			radius: Theme.geometry_overviewPage_widget_battery_starter_radius
			color: Theme.color_page_background

			Rectangle {
				id: targetOutline

				anchors.centerIn: parent
				width: parent.width - (2 * Theme.geometry_overviewPage_widget_solar_target_margin)
				height: targetLayout.implicitHeight + (2 * Theme.geometry_overviewPage_widget_solar_target_margin)
				radius: Theme.geometry_overviewPage_widget_battery_starter_case_radius
				border.width: Theme.geometry_overviewPage_widget_border_width
				border.color: Theme.color_overviewPage_widget_border
				color: Theme.color_overviewPage_widget_background

				ColumnLayout {
					id: targetLayout

					anchors {
						left: parent.left
						leftMargin: Theme.geometry_overviewPage_widget_battery_layout_leftMargin
						right: parent.right
						rightMargin: Theme.geometry_overviewPage_widget_battery_layout_rightMargin
						verticalCenter: parent.verticalCenter
					}
					spacing: 0

					Label {
						//: The power that the solar panels could deliver at the moment
						//% "Target"
						text: qsTrId("overview_solar_target")
						elide: Text.ElideRight
						font.pixelSize: Theme.font_overviewPage_battery_small
						Layout.fillWidth: true
					}

					QuantityLabel {
						value: targetPower.valid ? targetPower.value : NaN
						unit: VenusOS.Units_Watt
						unitColor: Theme.color_overviewPage_widget_battery_font_secondary
						font.pixelSize: Theme.font_overviewPage_battery_large
						alignment: Qt.AlignLeft
						Layout.fillWidth: true
					}
				}
			}
		}
	}

	Component {
		id: phaseComponent

		ThreePhaseDisplay {
			model: pvInverter.phases
			visible: model.count > 1
			widgetSize: root.size
			fontPixelSize: root.tertiaryFontSize

			PvInverter {
				id: pvInverter
				serviceUid: Services.solar.pvInverterDevices.firstObject?.serviceUid ?? ""
			}
		}
	}

	Component {
		id: historyComponent

		SolarYieldGraph {
		}
	}
}
