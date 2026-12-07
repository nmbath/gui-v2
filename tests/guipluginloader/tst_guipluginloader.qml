/*
** Copyright (C) 2026 Victron Energy B.V.
** See LICENSE.txt for license information.
*/

import QtQuick
import QtTest

TestCase {
	id: root

	name: "GuiPluginLoaderTest"

	// GuiPluginLoader.PluginSettingsPage and GuiPluginLoader.DeviceListSettingsPage. The enum
	// values are not used directly, as that would create the GuiPluginLoader singleton.
	readonly property int settingsPageType: 1
	readonly property int deviceListSettingsPageType: 2

	function pluginWithEachIntegrationType() {
		return {
			integrations: [
				{ type: root.settingsPageType, url: "qrc:/TestPlugin/SettingsPage.qml" },
				{ type: root.deviceListSettingsPageType, productId: "0xA389", title: "Test",
					url: "qrc:/TestPlugin/DevicePage.qml" },
			]
		}
	}

	function test_pluginName_data() {
		const problem = "plugin name must be <AppId>.<Name>: an AppId of a letter then letters and digits, at most 32 characters, a dot, then a letter then letters, digits and underscores, at most 64 characters in all"
		return [
			{ tag: "app and name", name: "App.PluginName2", problem: "" },
			{ tag: "underscore in the name", name: "App1.Plugin_Name", problem: "" },
			{ tag: "one letter each", name: "A.B", problem: "" },
			{ tag: "64 characters", name: "A".repeat(32) + "." + "b".repeat(31), problem: "" },
			{ tag: "empty", name: "", problem: problem },
			{ tag: "no app", name: "PluginName", problem: problem },
			{ tag: "empty name", name: "App.", problem: problem },
			{ tag: "empty app", name: ".Plugin", problem: problem },
			{ tag: "two dots", name: "App.Plugin.Name", problem: problem },
			{ tag: "underscore in the app", name: "App_1.Plugin", problem: problem },
			{ tag: "app with a leading digit", name: "1App.Plugin", problem: problem },
			{ tag: "name with a leading digit", name: "App.1Plugin", problem: problem },
			{ tag: "hyphen", name: "App.Plugin-Name", problem: problem },
			{ tag: "space", name: "App.Plugin Name", problem: problem },
			{ tag: "leading underscore", name: "App._Plugin", problem: problem },
			{ tag: "33-character app", name: "A".repeat(33) + ".B", problem: problem },
			{ tag: "65 characters", name: "A".repeat(32) + "." + "b".repeat(32), problem: problem },
		]
	}

	function test_pluginName(data) {
		compare(GuiPluginLoaderTestHelper.checkPluginName(data.name), data.problem)
	}

	function test_invalidPluginNameIsSkipped() {
		const json = JSON.stringify([
			{
				name: "Test.Plugin-Name",
				version: "1.0.0",
				resource: "YQ==",
				integrations: [{ type: root.settingsPageType, url: "qrc:/Test.PluginName/Settings.qml" }]
			},
			{
				name: "Test.GoodName",
				version: "1.0.0",
				resource: "YQ==",
				integrations: [{ type: root.settingsPageType, url: "qrc:/Test.GoodName/Settings.qml" }]
			}
		])
		ignoreWarning(/^Ignoring plugin with invalid name at index 0 : Test.Plugin-Name -/)
		compare(GuiPluginLoaderTestHelper.pluginNamesFromJson(json), ["Test.GoodName"])
	}

	function test_requiredGuiPluginsVersion_data() {
		const parts = GuiPluginLoaderTestHelper.guiPluginsModuleVersion().split(".").map(Number)
		const major = parts[0]
		const minor = parts[1]
		const notAVersion = "requiredGuiPluginsVersion is not a \"major.minor\" string"
		return [
			{ tag: "missing", plugin: {}, problem: "" },
			{ tag: "this version", plugin: { requiredGuiPluginsVersion: major + "." + minor }, problem: "" },
			{ tag: "first minor", plugin: { requiredGuiPluginsVersion: major + ".0" }, problem: "" },
			{ tag: "newer minor", plugin: { requiredGuiPluginsVersion: major + "." + (minor + 1) },
				problem: "it needs Victron.GuiPlugins " + major + "." + (minor + 1) + ", but this GUI only has " + major + "." + minor },
			{ tag: "newer major", plugin: { requiredGuiPluginsVersion: (major + 1) + ".0" },
				problem: "it needs Victron.GuiPlugins " + (major + 1) + ".0, but this GUI has " + major + "." + minor },
			{ tag: "older major", plugin: { requiredGuiPluginsVersion: (major - 1) + ".0" },
				problem: "it needs Victron.GuiPlugins " + (major - 1) + ".0, but this GUI has " + major + "." + minor },
			{ tag: "patch number", plugin: { requiredGuiPluginsVersion: major + ".0.0" }, problem: notAVersion },
			{ tag: "number", plugin: { requiredGuiPluginsVersion: major }, problem: notAVersion },
		]
	}

	function test_requiredGuiPluginsVersion(data) {
		compare(GuiPluginLoaderTestHelper.checkRequiredGuiPluginsVersion(JSON.stringify(data.plugin)), data.problem)
	}

	function test_supportedVersionKeepsEveryIntegration() {
		const plugin = pluginWithEachIntegrationType()
		const allTypes = [root.settingsPageType, root.deviceListSettingsPageType]
		compare(GuiPluginLoaderTestHelper.integrationTypes(JSON.stringify(plugin)), allTypes)

		plugin.requiredGuiPluginsVersion = GuiPluginLoaderTestHelper.guiPluginsModuleVersion()
		compare(GuiPluginLoaderTestHelper.integrationTypes(JSON.stringify(plugin)), allTypes)
	}

	// GuiPluginLoader.NavigationPage, and NavigationPageLocation_BeforeNotifications
	// and BeforeLevels. The enum values are not used directly, as that would create
	// the GuiPluginLoader singleton.
	readonly property int navigationPageType: 3
	readonly property int beforeNotifications: 5
	readonly property int beforeLevels: 4

	function navigationPlugin(url, location) {
		const integration = {
			type: root.navigationPageType,
			url: url,
			icon: "qrc:/TestPlugin/icon.svg"
		}
		if (location !== undefined) {
			integration.location = location
		}
		return { integrations: [ integration ] }
	}

	function test_omittedNavigationLocationIsBeforeNotifications() {
		const plugin = navigationPlugin("qrc:/TestPlugin/CustomPage.qml")
		compare(GuiPluginLoaderTestHelper.navigationLocations(JSON.stringify(plugin)), [root.beforeNotifications])
	}

	function test_explicitNavigationLocationIsKept() {
		const plugin = navigationPlugin("qrc:/TestPlugin/CustomPage.qml", root.beforeLevels)
		compare(GuiPluginLoaderTestHelper.navigationLocations(JSON.stringify(plugin)), [root.beforeLevels])
	}

	function test_reservedNavigationPageNameIsIgnored() {
		const plugin = navigationPlugin("qrc:/TestPlugin/NotificationsPage.qml", root.beforeNotifications)
		ignoreWarning(/^Ignoring invalid integration at index 0 in plugin TestPlugin - type: 3 url: qrc:\/TestPlugin\/NotificationsPage.qml - navigation page file name matches a built-in page/)
		compare(GuiPluginLoaderTestHelper.integrationTypes(JSON.stringify(plugin)), [])
	}

	function test_reservedNameDoesNotDropASettingsPage() {
		const plugin = {
			integrations: [{
				type: root.settingsPageType,
				url: "qrc:/TestPlugin/NotificationsPage.qml"
			}]
		}
		compare(GuiPluginLoaderTestHelper.integrationTypes(JSON.stringify(plugin)), [root.settingsPageType])
	}

	function test_unsupportedVersionDropsEveryIntegration() {
		const plugin = pluginWithEachIntegrationType()
		const major = Number(GuiPluginLoaderTestHelper.guiPluginsModuleVersion().split(".")[0])
		plugin.requiredGuiPluginsVersion = (major + 1) + ".0"
		ignoreWarning(new RegExp("^Ignoring integration at index 0 in plugin TestPlugin - type: "
				+ root.settingsPageType + " - it needs Victron\\.GuiPlugins "))
		ignoreWarning(new RegExp("^Ignoring integration at index 1 in plugin TestPlugin - type: "
				+ root.deviceListSettingsPageType + " - it needs Victron\\.GuiPlugins "))
		compare(GuiPluginLoaderTestHelper.integrationTypes(JSON.stringify(plugin)), [])
	}
}
