/*
** Copyright (C) 2023 Victron Energy B.V.
** See LICENSE.txt for license information.
*/

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.impl as CP
import Victron.VenusOS

OverviewWidget {
	id: root

	readonly property bool _showPhases: Services.solar.pvInverterDevices.count === 1
			&& Services.solar.devices.count === 0
	readonly property bool _canShowGraph: Services.solar.pvInverterDevices.count === 0
	readonly property bool _showGraph: _canShowGraph && root.size >= VenusOS.OverviewWidget_Size_M
	readonly property bool _showTarget: targetPower.valid && root.size >= VenusOS.OverviewWidget_Size_S
	readonly property bool _isNight: targetPower.valid && targetPower.value === 0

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

	// Only valid when at least one solar charger is limiting its power.
	VeQuickItem {
		id: unusedPower
		uid: Services.system.serviceUid + "/Pv/UnusedPower"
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

	// The power that the solar panels could deliver at the measured irradiance. It is filled like the
	// battery widget, from the bottom: first the power that is delivered, then the power that is not
	// used because solar chargers are limiting it. What stays empty is the rest of the shortfall.
	// At night there is no target, so it shows a moon.
	Component {
		id: targetComponent

		Rectangle {
			id: target

			readonly property real deliveredRatio: root._isNight ? 0 : (Services.system.solar.power || 0) / targetPower.value
			readonly property real unusedRatio: root._isNight ? 0 : (unusedPower.value || 0) / targetPower.value

			implicitWidth: Theme.geometry_overviewPage_widget_solar_target_width
			implicitHeight: targetOutline.height + (2 * Theme.geometry_overviewPage_widget_solar_target_margin)
			radius: Theme.geometry_overviewPage_widget_battery_starter_radius
			color: Theme.color_page_background

			BarGauge {
				id: targetOutline

				anchors.centerIn: parent
				width: parent.width - (2 * Theme.geometry_overviewPage_widget_solar_target_margin)
				height: targetLayout.implicitHeight + (2 * Theme.geometry_overviewPage_widget_solar_target_margin)
				radius: Theme.geometry_overviewPage_widget_battery_starter_case_radius
				foregroundColor: Theme.color_darkWarning
				backgroundColor: Theme.color_overviewPage_widget_background
				animationEnabled: root.animationEnabled
				value: target.unusedRatio > 0 ? target.deliveredRatio + target.unusedRatio : 0
			}

			BarGauge {
				anchors.fill: targetOutline
				radius: targetOutline.radius
				foregroundColor: Theme.color_overviewPage_widget_battery_background
				backgroundColor: "transparent"
				borderWidth: Theme.geometry_overviewPage_widget_border_width
				borderColor: Theme.color_overviewPage_widget_border
				animationEnabled: root.animationEnabled
				value: target.deliveredRatio
			}

			ColumnLayout {
				id: targetLayout

				anchors {
					left: targetOutline.left
					leftMargin: Theme.geometry_overviewPage_widget_battery_layout_leftMargin
					right: targetOutline.right
					rightMargin: Theme.geometry_overviewPage_widget_battery_layout_rightMargin
					verticalCenter: targetOutline.verticalCenter
				}
				spacing: 0

				Label {
					//: The power that the solar panels could deliver at the moment
					//% "Target"
					text: root._isNight ? "" : qsTrId("overview_solar_target")
					elide: Text.ElideRight
					font.pixelSize: Theme.font_overviewPage_battery_small
					Layout.fillWidth: true

					CP.ColorImage {
						anchors.verticalCenter: parent.verticalCenter
						height: parent.height
						width: height
						fillMode: Image.PreserveAspectFit
						source: "qrc:/images/icon_weather_clearnight_24.svg"
						color: Theme.color_font_primary
						visible: root._isNight
					}
				}

				QuantityLabel {
					value: targetPower.value ?? NaN
					unit: VenusOS.Units_Watt
					unitColor: Theme.color_overviewPage_widget_battery_font_secondary
					font.pixelSize: Theme.font_overviewPage_battery_large
					alignment: Qt.AlignLeft
					Layout.fillWidth: true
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
