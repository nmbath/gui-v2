/*
** Copyright (C) 2026 Victron Energy B.V.
** See LICENSE.txt for license information.
*/

import QtQuick
import Victron.VenusOS

/*
	Provides a list of settings for a SilentWind wind charger controller, which dbus-silentwind
	publishes as a dcsource service in wind charger mode, with a /ProductName of "Silentwind".
*/
DevicePage {
	id: root

	property string bindPrefix

	serviceUid: root.bindPrefix

	settingsModel: VisibleItemModel {
		ListText {
			//: State of the Bluetooth connection to the wind charger controller
			//% "Connection"
			text: qsTrId("windcharger_connection")
			secondaryText: {
				if (pauseSwitch.checked) {
					//: Status shown while the connection to the wind charger controller is paused
					//% "Paused"
					return qsTrId("windcharger_paused")
				}
				return connected.value === 1 ? CommonWords.connected : CommonWords.disconnected
			}

			VeQuickItem {
				id: connected
				uid: root.bindPrefix + "/Connected"
			}
		}

		ListText {
			text: CommonWords.status
			// From the /Status byte: bit 4 is set while the controller has stopped the turbine itself,
			// e.g. when the battery is full, bit 5 while it brakes for overspeed and bit 6 while the
			// brake is applied, because /Wind/AutoBrakeRequest and/or the /Wind/Brake setting is 1.
			secondaryText: {
				let states = []
				if (status.value & 0x40) {
					if (autoBrake.dataItem.value === 1) {
						//: The wind generator brake is applied automatically, because the battery should not be charged
						//% "Auto brake"
						states.push(qsTrId("windcharger_status_auto_brake"))
					}
					if (brakeSwitch.dataItem.value === 1 || autoBrake.dataItem.value !== 1) {
						//: The wind generator brake is applied manually, from the GUI or the phone app
						//% "Manual brake"
						states.push(qsTrId("windcharger_status_manual_brake"))
					}
				}
				if (status.value & 0x20) {
					//: The wind generator brake is applied because the wind generator was overspeeding
					//% "Overspeed brake"
					states.push(qsTrId("windcharger_status_overspeed_brake"))
				}
				if (status.value & 0x10) {
					//: The wind charger controller has stopped the turbine itself, e.g. because the battery is full
					//% "Controller stop"
					states.push(qsTrId("windcharger_status_controller_stop"))
				}
				if (states.length === 0) {
					//: The wind generator is running normally
					//% "Normal running"
					return qsTrId("windcharger_status_normal")
				}
				return states.join(", ")
			}
			preferredVisible: status.valid
		}

		ListSwitch {
			id: brakeSwitch

			//% "Brake"
			text: qsTrId("windcharger_brake")
			dataItem.uid: root.bindPrefix + "/Wind/Brake"
			// /Wind/Brake is the user's brake setting, which the driver keeps while disconnected.
			// The driver also brakes while /Wind/AutoBrakeRequest is 1, so the switch is then shown
			// on and cannot be changed. The actual brake state is shown in the status.
			checked: dataItem.value === 1 || autoBrake.dataItem.value === 1
			interactive: dataItem.valid && autoBrake.dataItem.value !== 1
			writeAccessLevel: VenusOS.User_AccessType_User
		}

		ListText {
			id: autoBrake

			// 1 while the active BMS's charge current limit is 0, so the driver brakes, and 0 when
			// it is above 0. Invalid when there is no charge current limit, and so no automatic brake.
			//: The wind generator is braked automatically while the BMS does not allow charging
			//% "BMS controlled braking"
			text: qsTrId("windcharger_bms_controlled_braking")
			dataItem.uid: root.bindPrefix + "/Wind/AutoBrakeRequest"
			preferredVisible: dataItem.valid
			secondaryText: dataItem.value === 1 ? CommonWords.active_status : CommonWords.standby
		}

		ListText {
			//: Warnings reported by the wind charger controller, e.g. overvoltage
			//% "Warnings"
			text: qsTrId("windcharger_warnings")
			secondaryText: {
				let warnings = []
				if (status.value & 0x01) {
					//% "Overvoltage"
					warnings.push(qsTrId("windcharger_status_overvoltage"))
				}
				if (status.value & 0x02) {
					//% "Undervoltage"
					warnings.push(qsTrId("windcharger_status_undervoltage"))
				}
				if (status.value & 0x04) {
					warnings.push(CommonWords.alarm_setting_overload)
				}
				if (status.value & 0x08) {
					warnings.push(qsTrId("rs_alarm_short_circuit"))
				}
				return warnings.join(", ")
			}
			preferredVisible: status.valid && (status.value & 0x0F) !== 0

			// The raw status byte from the controller: bit 0 overvoltage, bit 1 undervoltage,
			// bit 2 overload, bit 3 short circuit, bit 4 controller stop, bit 5 overspeed brake,
			// bit 6 manual or driver brake. Invalid while disconnected.
			VeQuickItem {
				id: status
				uid: root.bindPrefix + "/Status"
			}
		}

		ListDcInputQuantityGroup {
			//: Wind generator input measurement values
			//% "Wind generator"
			text: qsTrId("windcharger_wind_generator")
			bindPrefix: root.bindPrefix
		}

		ListDcOutputQuantityGroup {
			text: CommonWords.battery
			bindPrefix: root.bindPrefix
		}

		ListTemperature {
			text: CommonWords.temperature
			dataItem.uid: root.bindPrefix + "/Dc/0/Temperature"
			preferredVisible: dataItem.valid
		}

		ListNavigation {
			text: CommonWords.history
			preferredVisible: energyOut.valid
			onClicked: {
				Global.pageManager.pushPage(historyComponent, { "title": text })
			}

			VeQuickItem {
				id: energyOut
				uid: root.bindPrefix + "/History/EnergyOut"
			}

			Component {
				id: historyComponent

				Page {
					GradientListView {
						model: VisibleItemModel {
							ListQuantity {
								//: Energy produced by the wind generator, before conversion losses in the controller
								//% "Turbine energy"
								text: qsTrId("windcharger_history_turbine_energy")
								dataItem.uid: root.bindPrefix + "/History/TurbineEnergy"
								preferredVisible: dataItem.valid
								unit: VenusOS.Units_Energy_KiloWattHour
							}

							ListQuantity {
								//: Energy delivered to the battery by the wind charger controller
								//% "Energy to battery"
								text: qsTrId("windcharger_history_energy_to_battery")
								dataItem.uid: root.bindPrefix + "/History/EnergyOut"
								unit: VenusOS.Units_Energy_KiloWattHour
							}

							ListInfoLabel {
								text: CommonWords.reset_history_on_the_monitor_itself
								visible: !clearHistory.visible
							}

							ListClearHistoryButton {
								id: clearHistory
								bindPrefix: root.bindPrefix
							}
						}
					}
				}
			}
		}

		ListSwitch {
			id: pauseSwitch

			//: Temporarily disconnect from the wind charger controller
			//% "Pause connection"
			text: qsTrId("windcharger_pause")
			dataItem.uid: root.bindPrefix + "/Pause"
			// /Pause is the number of minutes remaining, and counts down to 0. Pause for the
			// longest time allowed by the driver; it reconnects when that runs out.
			checked: dataItem.value > 0
			valueTrue: 24 * 60
			valueFalse: 0
			//: Time until the wind charger controller is reconnected automatically, e.g. "Reconnects in 23h 59m"
			//% "Reconnects in %1"
			secondaryText: checked ? qsTrId("windcharger_pause_reconnects_in").arg(Utils.secondsToString(dataItem.value * 60, false)) : ""
			preferredVisible: dataItem.valid
			writeAccessLevel: VenusOS.User_AccessType_User
		}
	}
}
