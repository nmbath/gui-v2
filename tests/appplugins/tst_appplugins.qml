/*
** Copyright (C) 2026 Victron Energy B.V.
** See LICENSE.txt for license information.
*/

import QtQuick
import QtTest
import Victron.VenusOS

// Tests which plugins the UI plugins section of Settings -> Integrations lists, depending on the
// apps that venus-extension-manager lists, and that the plugins of an app share a color. The test adds
// two plugins of the acmeapp app to the plugins that tests/plugins compiles, and sets the app
// values on the mock backend, at the paths that venus-extension-manager publishes.
TestCase {
	id: root

	readonly property string serviceUid: BackendConnection.serviceUidForType("extensionmanager")
	readonly property string acmeAppUid: serviceUid + "/GxApps/acmeapp"
	readonly property string testsAppUid: serviceUid + "/GxApps/guiv2tests"
	readonly property string acmePluginName: "acmeapp.Settings"
	readonly property string acmePagesPluginName: "acmeapp.Pages"
	readonly property string testPluginName: "guiv2tests.TestCards"
	// A plugin is not loaded without a resource. This is the dummy rcc of
	// tests/ui/plugins/tst_plugins.qml.
	readonly property string dummyResource: "cXJlcwAAAAMAAABfAAAAGAAAAC8AAAAAAAAAE3N0YXJ0LXBhZ2UgVUkgdGVzdAoADA0ot6YAUwB0AGEAcgB0AFAAYQBnAGUATgBhAHYABgVpWRUAUgBFAEEARABNAEUAAAAAAAIAAAABAAAAAQAAAAAAAAAAAAAAAAACAAAAAQAAAAIAAAAAAAAAAAAAAB4AAAAAAAEAAAAAAAABoRUTDYM="
	property string initialJson

	name: "AppPluginsTest"

	function plugin(pluginName) {
		const plugins = GuiPluginLoader.plugins
		for (let i = 0; i < plugins.length; ++i) {
			if (plugins[i].name === pluginName) {
				return plugins[i]
			}
		}
		return null
	}

	function loaded(pluginName) {
		return plugin(pluginName) !== null
	}

	function initTestCase() {
		// Services.ready waits for the mock setup, which creates ExtensionManagerImpl.
		tryVerify(function() { return Services.ready && !!Services.platform && !!Services.settings }, 20000)
		tryVerify(function() { return root.loaded(root.testPluginName) })
		initialJson = GuiPluginLoader.pluginsJson
		const plugins = JSON.parse(initialJson)
		for (const pluginName of [acmePluginName, acmePagesPluginName]) {
			plugins.push({
				name: pluginName,
				plugintitle: pluginName,
				version: "1.0",
				resource: dummyResource,
				integrations: [ {
					type: GuiPluginLoader.PluginSettingsPage,
					url: "qrc:/" + pluginName + "/SettingsPage.qml"
				} ]
			})
		}
		GuiPluginLoader.pluginsJson = JSON.stringify(plugins)
		MockManager.setValue(acmeAppUid + "/AppName", "acmeapp")
		tryVerify(function() { return root.loaded(root.acmePluginName) && root.loaded(root.acmePagesPluginName) })
	}

	function cleanupTestCase() {
		GuiPluginLoader.pluginsJson = initialJson
		MockManager.removeValue(acmeAppUid)
		MockManager.removeValue(testsAppUid)
	}

	// The plugins of one app share a color, which differs from the color of another app's plugins.
	function test_appColor() {
		const acmeColor = plugin(acmePluginName).color
		verify(Qt.colorEqual(plugin(acmePagesPluginName).color, acmeColor))
		verify(!Qt.colorEqual(plugin(testPluginName).color, acmeColor))
	}

	Component {
		id: integrationsPageComponent

		PageSettingsIntegrations {
			width: Theme.geometry_screen_width
			// Tall enough for the list to create the rows of the UI plugins section.
			height: 10000
		}
	}

	function pluginRows(item, rows) {
		for (const child of item.children) {
			if (child.pluginTitle !== undefined && child.name !== undefined) {
				rows.push(child)
			}
			pluginRows(child, rows)
		}
		return rows
	}

	function listedPlugins(page) {
		return pluginRows(page, []).filter(row => row.preferredVisible).map(row => row.name)
	}

	function test_integrationsPage_data() {
		return [
			{ tag: "apps section", mode: VenusOS.ExtensionManager_Mode_Normal, acmeAppListed: true,
				testsAppListed: false, listsAcmePlugin: false, listsTestPlugin: true },
			{ tag: "apps section, tests app listed", mode: VenusOS.ExtensionManager_Mode_Normal, acmeAppListed: true,
				testsAppListed: true, listsAcmePlugin: false, listsTestPlugin: false },
			{ tag: "apps section, acme app not listed", mode: VenusOS.ExtensionManager_Mode_Normal, acmeAppListed: false,
				testsAppListed: true, listsAcmePlugin: true, listsTestPlugin: false },
			{ tag: "no apps section", mode: undefined, acmeAppListed: true,
				testsAppListed: true, listsAcmePlugin: true, listsTestPlugin: true },
		]
	}

	// While the Apps section is shown, the UI plugins section lists only the plugins whose app is
	// not listed, as an app's plugins are reached from the app's page.
	function test_integrationsPage(data) {
		const modeUid = serviceUid + "/Mode"
		const mode = MockManager.value(modeUid)
		MockManager.setValue(modeUid, data.mode)
		MockManager.setValue(testsAppUid + "/AppName", undefined)
		MockManager.setValue(acmeAppUid + "/AppName", data.acmeAppListed ? "acmeapp" : undefined)
		const page = integrationsPageComponent.createObject(root)
		try {
			// The test plugin is listed in every case until its app is listed, which shows that
			// the rows have been created.
			tryVerify(function() { return root.listedPlugins(page).indexOf(root.testPluginName) >= 0 })
			if (data.testsAppListed) {
				MockManager.setValue(testsAppUid + "/AppName", "guiv2tests")
			}
			tryVerify(function() {
				const appIds = Services.extensionManager.appIds
				return (appIds.indexOf("guiv2tests") >= 0) === data.testsAppListed
						&& (appIds.indexOf("acmeapp") >= 0) === data.acmeAppListed
			})
			tryVerify(function() {
				const names = root.listedPlugins(page)
				return (names.indexOf(root.acmePluginName) >= 0) === data.listsAcmePlugin
						&& (names.indexOf(root.testPluginName) >= 0) === data.listsTestPlugin
			})
		} finally {
			page.destroy()
			MockManager.setValue(modeUid, mode)
			MockManager.setValue(acmeAppUid + "/AppName", "acmeapp")
		}
	}
}