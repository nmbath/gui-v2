/*
** Copyright (C) 2023 Victron Energy B.V.
** See LICENSE.txt for license information.
*/

import QtQuick
import QtQuick.Layouts
import Victron.VenusOS

OverviewWidget {
	id: root

	required property string serviceType
	property int inputTypeFilter: -1
	// The devices shown by this widget. By default, these are the devices of the serviceType and
	// inputTypeFilter, but it can be set to a group of inputs, e.g. Services.dcInputs.acChargers.
	property DcMeterDeviceModel deviceModel: defaultDeviceModel
	readonly property real totalPower: root.deviceModel.totalPower

	readonly property int inputType: root.deviceModel.commonMeterType >= 0 ? root.deviceModel.commonMeterType
			: serviceType === "dcsource" ? VenusOS.DcMeter_Type_GenericSource
			: VenusOS.DcMeter_Type_GenericMeter
	readonly property bool _widgetOnlyPresentsDcGensets: root.serviceType === "dcgenset" && root.deviceModel.commonMeterType !== -1

	// SilentWind controllers have their own page; other devices open the page for their service type.
	function _openDevicePage(device) {
		if (device.productName === "Silentwind") {
			Global.pageManager.pushPage("/pages/settings/devicelist/dc-in/PageSilentWind.qml",
					{ "bindPrefix": device.serviceUid })
		} else {
			Global.openDevicePage(device.serviceUid)
		}
	}

	// For AC chargers, show the charge state if all chargers are in the same state.
	readonly property int _commonChargerState: {
		let state = -1
		for (let i = 0; i < chargerStates.count; ++i) {
			const chargerState = chargerStates.objectAt(i)
			if (!chargerState?.valid) {
				continue // e.g. a DC meter measuring an AC charger, which has no charge state
			}
			if (state >= 0 && state !== chargerState.value) {
				return -1
			}
			state = chargerState.value
		}
		return state
	}

	title: VenusOS.dcMeter_typeToText(inputType)
	enabled: true

	Instantiator {
		id: chargerStates
		model: root.inputType === VenusOS.DcMeter_Type_AcCharger ? root.deviceModel : null
		delegate: VeQuickItem {
			required property Device device
			uid: device.serviceType === "charger" ? device.serviceUid + "/State" : ""
		}
	}

	VeQuickItem {
		id: firstAlternatorTemperature
		uid: root.serviceType === "alternator" && root.deviceModel.count === 1
			? root.deviceModel.firstObject.serviceUid + "/Dc/0/Temperature"
			: ""
	}

	contentItem: ColumnLayout {
		spacing: Theme.geometry_overviewPage_widget_content_spacing

		RowLayout {
			spacing: 0

			WidgetHeader {
				text: root.title
				icon.source: VenusOS.dcMeter_iconForType(root.inputType)
				Layout.fillWidth: true
			}

			QuantityLabel {
				value: Units.convert(firstAlternatorTemperature.value, VenusOS.Units_Temperature_Celsius, Services.settings.temperatureUnit)
				unit: Services.settings.temperatureUnit
				unitColor: Theme.color_overviewPage_widget_battery_font_secondary
				font.pixelSize: root.secondaryFontSize
				alignment: Qt.AlignRight
				visible: serviceType === "alternator" && firstAlternatorTemperature.valid
			}
		}

		OverviewElectricalQuantityLabel {
			widgetSize: root.size
			dataObject: QtObject {
				readonly property real power: root.deviceModel.totalPower
				readonly property real current: root.deviceModel.totalCurrent
			}
			sourceType: VenusOS.ElectricalQuantity_Source_Dc
			Layout.fillWidth: true
			Layout.fillHeight: true
		}

		Label {
			text: VenusOS.system_stateToText(root._commonChargerState)
			color: Theme.color_font_secondary
			font.pixelSize: root.secondaryFontSize
			elide: Text.ElideRight
			visible: root._commonChargerState >= 0 && root.size >= VenusOS.OverviewWidget_Size_S
			Layout.fillWidth: true
		}
	}

	onClicked: {
		if (root.deviceModel.count === 1) {
			root._openDevicePage(root.deviceModel.firstObject)
		} else {
			Global.pageManager.pushPage(root._widgetOnlyPresentsDcGensets && Services.generators.multipleDcGensetsSupported
										? "/pages/settings/PageDcGensets.qml" : listPageComponent)
		}
	}

	DcMeterDeviceModel {
		id: defaultDeviceModel
		serviceTypes: [ root.serviceType ]
		meterTypeFilter: root.inputTypeFilter
		// Grouped inputs are shown in their own widgets, e.g. dcsource devices in AC charger mode
		// are shown in the AC charger widget.
		excludedMeterTypes: root.inputTypeFilter < 0 ? Services.dcInputs.groupedMeterTypes : []
	}

	Component {
		id: listPageComponent

		Page {
			title: root.title

			GradientListView {
				header: QuantityGroupListHeader {
					width: parent.width
					metricsFontSize: Theme.font_listItem_secondary_size // align columns with those in the delegate
					rightPadding: Theme.geometry_page_content_horizontalMargin // list item right inset
							+ Theme.geometry_listItem_content_horizontalMargin // list item right padding
							+ Theme.geometry_icon_size_medium // arrow icon width
					textHorizontalAlignment: Text.AlignHCenter
					model: [
						{ text: CommonWords.voltage, unit: VenusOS.Units_Volt_DC },
						{ text: CommonWords.current_amps, unit: VenusOS.Units_Amp },
						{ text: CommonWords.power_watts, unit: VenusOS.Units_Watt },
					]
				}

				model: root.deviceModel
				delegate: ListQuantityGroupNavigation {
					required property BaseDevice device

					text: device.name
					quantityModel: QuantityObjectModel {
						QuantityObject { object: dcInput; key: "voltage"; unit: VenusOS.Units_Volt_DC }
						QuantityObject { object: dcInput; key: "current"; unit: VenusOS.Units_Amp }
						QuantityObject { object: dcInput; key: "power"; unit: VenusOS.Units_Watt }
					}

					onClicked: {
						root._openDevicePage(device)
					}

					DcDevice {
						id: dcInput
						serviceUid: device.serviceUid
					}
				}
			}
		}
	}
}
