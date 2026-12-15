/*
** Copyright (C) 2026 Victron Energy B.V.
** See LICENSE.txt for license information.
*/

import QtQuick
import Victron.VenusOS

/*
	The apps and the partner pack that venus-extension-manager has installed, and its file exchange
	session, which adds an app or a partner pack, or updates an app.

	There is at most one session, and every GUI (the GX display, and each remote console) sees it,
	but only the GUI that started it follows it. The pages use Services.extensionManager, which lasts
	while gui-v2 runs, so that this GUI still follows its own session after the UI is reloaded,
	such as when an app that has plugins is updated. In a browser, the file is sent from here, so
	that it is still sent after the user leaves the Apps page.
*/
QtObject {
	id: root

	readonly property string serviceUid: BackendConnection.serviceUidForType("extensionmanager")

	// One of VenusOS.ExtensionManager_Mode_*, or 0 when venus-extension-manager is not running.
	readonly property int mode: _mode.valid ? _mode.value : 0
	readonly property bool running: mode !== 0

	// The installed apps. Each row's item is an app's /AppName. item.itemParent().uid is the app's
	// uid, which ends with /GxApps/<AppId>.
	readonly property VeQItemSortTableModel appsModel: VeQItemSortTableModel {
		sortColumn: _appsChildModel.sortValueColumn
		dynamicSortFilter: true
		filterFlags: VeQItemSortTableModel.FilterInvalid
		model: VeQItemChildModel {
			id: _appsChildModel

			model: VeQItemTableModel {
				uids: [ root.serviceUid + "/GxApps" ]
				flags: VeQItemTableModel.AddChildren | VeQItemTableModel.AddNonLeaves | VeQItemTableModel.DontAddItem
			}
			childId: "AppName"
			sortDelegate: VeQItemSortDelegate {
				VeQuickItem {
					id: _sortName
					uid: buddy.uid + "/AppName"
				}
				// A corrupt app has an empty AppName, so it is sorted by its AppId.
				sortValue: String(_sortName.value || buddy.uid.substring(buddy.uid.lastIndexOf("/") + 1)).toLowerCase()
			}
		}
	}

	// A partner pack is not listed in appsModel, and at most one can be installed.
	readonly property bool partnerPackInstalled: _partnerPackModel.rowCount > 0

	// The number of installed apps that are in use.
	readonly property int enabledAppCount: _enabledAppCount

	// The AppIds of the apps in appsModel.
	readonly property var appIds: _appIds

	// The installed Venus OS version, such as "v3.70~20", or "" if it is not known.
	readonly property string firmwareVersion: _firmwareVersion.value ?? ""

	// The file exchange session.
	readonly property string sessionId: _sessionId.value ?? ""
	// "app-install", "app-update" or "component-install", or "" when there is no session.
	readonly property string action: _action.value ?? ""
	readonly property bool isAppSession: action === "app-install" || action === "app-update"
	readonly property bool isUpdate: action === "app-update"
	// One of VenusOS.FileExchange_State_*.
	readonly property int sessionState: _state.value ?? VenusOS.FileExchange_State_Idle
	readonly property bool sessionActive: sessionState !== VenusOS.FileExchange_State_Idle
	readonly property bool sessionEnded: sessionState === VenusOS.FileExchange_State_Complete
			|| sessionState === VenusOS.FileExchange_State_Failed
			|| sessionState === VenusOS.FileExchange_State_Cancelled
	// The details of the file, from /FileExchange/Session/Review. See parseReview().
	readonly property var review: parseReview(_review.value ?? "")
	readonly property int errorCode: _errorCode.value ?? 0
	readonly property string error: _error.value ?? ""
	readonly property bool canConfirm: _canConfirm.value === 1
	// In review, CanConfirm is 0 when there is not enough storage for the file, and also once the
	// session has been confirmed.
	readonly property bool notEnoughStorage: sessionState === VenusOS.FileExchange_State_Review
			&& _canConfirm.value === 0 && _confirmedSessionId !== sessionId
	readonly property bool canCancel: _canCancel.value === 1
	readonly property bool transferReady: _transferReady.value === 1
	readonly property string capabilityRef: _capabilityRef.value ?? ""
	readonly property string filename: _filename.value ?? ""
	// The file's size in bytes, or -1 if it is not known.
	readonly property real fileSize: _fileSize.valid ? _fileSize.value : -1
	readonly property real bytesTransferred: _bytesTransferred.value ?? 0

	readonly property bool installAvailable: _installAvailable.value === 1
	readonly property int installUnavailableReason: _installUnavailableReason.value ?? 0
	// The size in bytes of the largest file that can be added, or 0 if venus-extension-manager has not
	// published it.
	readonly property real installMaxTransferSize: _installMaxTransferSize.value ?? 0
	readonly property bool updateAvailable: _updateAvailable.value === 1
	readonly property int updateUnavailableReason: _updateUnavailableReason.value ?? 0
	// The size in bytes of the largest file that can update an app, or 0 if venus-extension-manager has
	// not published it.
	readonly property real updateMaxTransferSize: _updateMaxTransferSize.value ?? 0

	// True while waiting for the reply to a start request that this GUI wrote, for up to 10
	// seconds.
	readonly property bool requestPending: _requestPending

	// The id of the last session that this GUI started.
	property string ownSessionId
	readonly property bool isOwnSession: sessionId.length > 0 && sessionId === ownSessionId
	// True while this GUI's own session is starting: until venus-extension-manager has replied, and has
	// published the session as an active app session. If the session has not been published 10
	// seconds after the reply, it is no longer waited for.
	readonly property bool ownSessionStarting: requestPending || _awaitingOwnSession

	// The review of the current session, or null. It is kept after the review step, while the
	// session lasts.
	readonly property var sessionReview: review
			?? (_savedReviewId.length > 0 && _savedReviewId === sessionId ? _savedReview : null)

	// The Apps page, while it exists.
	property Item sessionPage

	// Sends the file from the browser, when gui-v2 runs in a browser.
	readonly property AppFileUploader uploader: AppFileUploader {}

	readonly property bool canStartInstall: mode === VenusOS.ExtensionManager_Mode_Normal
			&& installAvailable && !sessionActive && !ownSessionStarting
	readonly property bool canStartUpdate: mode === VenusOS.ExtensionManager_Mode_Normal
			&& updateAvailable && !sessionActive && !ownSessionStarting
	// Apps can also be removed in safe mode, but not during a session, as venus-extension-manager refuses
	// to remove an app then. This GUI's own session counts from when it is requested.
	readonly property bool canRemoveApp: running && mode !== VenusOS.ExtensionManager_Mode_Locked
			&& !sessionActive && !ownSessionStarting

	// The address of the upload page, which a phone opens from the QR code, or "" when there is
	// no address.
	readonly property string uploadUrl: gxAddress.length > 0 && capabilityRef.length > 0
			? "%1://%2/exchange/%3".arg(_secured ? "https" : "http").arg(gxAddress).arg(encodeURIComponent(capabilityRef))
			: ""

	// The GX device's IP address on the local network, or "" if it has none.
	readonly property string gxAddress: {
		let services
		try {
			services = JSON.parse(_networkServices.value ?? "{}")
		} catch (e) {
			return ""
		}
		for (const tech of ["ethernet", "wifi"]) {
			const networks = services?.[tech] ?? {}
			for (const network of Object.values(networks)) {
				if (network?.Address && (network.State === "ready" || network.State === "online")) {
					return network.Address
				}
			}
		}
		return ""
	}

	// Emitted when venus-extension-manager refuses a request that this GUI wrote.
	signal requestRefused(int errorCode, string error)
	// Emitted when this GUI's own session has added the app whose AppId is appId, once the app is
	// listed. A partner pack is not listed, so this is not emitted for one.
	signal appAdded(string appId)

	// Starts adding an app or a partner pack, or updating the app whose AppId is updateAppId. In a
	// browser, the file is chosen first, and the session starts when it has been chosen. Call this
	// from a click handler, as the browser opens its file picker only for a user action.
	function startSession(updateAppId) {
		_sessionAppId = updateAppId
		if (uploader.supported) {
			// The file of an earlier session may still be being sent. It is dropped, so that it
			// does not affect the new session.
			uploader.clear()
			uploader.chooseFile(fileTypes(updateAppId.length > 0))
		} else {
			_startRequest()
		}
	}

	function startInstall() {
		_writeRequest({ "requestId": _newRequestId(), "action": "app-install", "parameters": {} })
	}

	function startUpdate(appId) {
		_writeRequest({ "requestId": _newRequestId(), "action": "app-update", "parameters": { "name": appId } })
	}

	function confirm() {
		if (!isOwnSession) {
			return
		}
		// Another app may have the same name as the app that is added, so the apps that are
		// listed now are not taken to be the added app.
		_appIdsBeforeConfirm = _listedAppIds()
		_confirmedSessionId = sessionId
		_writeControl("confirm")
	}

	function cancel() {
		_writeControl("cancel")
	}

	function dismiss() {
		// Otherwise the retry timer would dismiss another GUI's session.
		if (!isOwnSession) {
			return
		}
		_handledSessionId = sessionId
		_dismissedSessionId = sessionId
		_writeControl("dismiss")
	}

	// A failure without an error code has ExtensionManager_Error_None, which has no text of its own.
	function errorText(code) {
		const text = VenusOS.extensionManager_errorToText(code)
		if (text.length > 0) {
			return text
		} else if (code === VenusOS.ExtensionManager_Error_None) {
			return CommonWords.error
		}
		//: %1 = an error code number
		//% "Error %1"
		return qsTrId("extensionmanager_error_code").arg(code)
	}

	function failureText(code, filename) {
		if (code === VenusOS.ExtensionManager_Error_AlreadyInstalled && isPartnerPackFile(filename)) {
			//% "This GX already has a partner pack, and only one can be installed."
			return qsTrId("extensionmanager_error_partner_pack_installed")
		}
		return errorText(code)
	}

	function isPartnerPackFile(filename) {
		return String(filename ?? "").toLowerCase().endsWith(".gx-partner-pack")
	}

	// Only an app can be updated, and at most one partner pack can be installed.
	function fileTypes(forUpdate) {
		return forUpdate || partnerPackInstalled ? ".gx-app" : ".gx-app,.gx-partner-pack"
	}

	// An app gives its own company, so this does not prove that Victron Energy made the app.
	function isVictronCompany(company) {
		return String(company ?? "").trim().toLowerCase() === "victron energy"
	}

	// Shows a toast that says that the app whose AppId is appId was removed, once the app is no
	// longer listed and the UI is shown.
	function watchRemoval(appId, appTitle) {
		const apps = Object.assign({}, _removingApps)
		apps[appId] = appTitle
		_removingApps = apps
	}

	// Anything after the numbers, such as "~20" in "v3.70~20", is ignored, so a beta of a version
	// counts as that version.
	function versionAtLeast(version, minimum) {
		const versionNumbers = _versionNumbers(version)
		const minimumNumbers = _versionNumbers(minimum)
		if (!versionNumbers || !minimumNumbers) {
			return true
		}
		for (let i = 0; i < Math.max(versionNumbers.length, minimumNumbers.length); ++i) {
			const a = versionNumbers[i] ?? 0
			const b = minimumNumbers[i] ?? 0
			if (a !== b) {
				return a > b
			}
		}
		return true
	}

	function isCompatible(minVenusOs) {
		return !minVenusOs || !firmwareVersion || versionAtLeast(firmwareVersion, minVenusOs)
	}

	function displayVersion(version) {
		return String(version ?? "").replace(/^v/i, "")
	}

	function formatSize(bytes) {
		if (bytes < 1000) {
			return bytes + " B"
		}
		const units = ["kB", "MB", "GB"]
		let value = bytes / 1000
		let unit = 0
		// A value that rounds to 1000 is shown in the next unit, as "1.0 MB" rather than "1000.0 kB".
		while (unit < units.length - 1 && Number(value.toFixed(1)) >= 1000) {
			value /= 1000
			++unit
		}
		return value.toFixed(1) + " " + units[unit]
	}

	function parseReview(json) {
		if (!json) {
			return null
		}
		let review
		try {
			review = JSON.parse(json)
		} catch (e) {
			console.warn("ExtensionManager: the review is not valid JSON:", e)
			return null
		}
		if (review === null || typeof review !== "object") {
			return null
		}
		const text = (value) => typeof value === "string" ? value : ""
		const number = (value) => {
			const n = parseInt(value)
			return isNaN(n) ? 0 : n
		}
		return {
			"AppName": text(review.AppName),
			"Version": text(review.Version),
			"MinVenusOs": text(review.MinVenusOs),
			"Description": text(review.Description),
			"Company": text(review.Company),
			"Website": text(review.Website),
			"license": text(review.license),
			"installedVersion": text(review.installedVersion),
			"appSize": number(review.appSize),
			"Components": number(review.Components)
		}
	}

	// Returns "" for text that is not a website, such as an email address.
	function websiteUrl(website) {
		const site = String(website ?? "").trim()
		if (site.length === 0 || (site.indexOf("@") >= 0 && !/^https?:\/\//i.test(site))) {
			return ""
		}
		// A colon followed by a digit is a port, not a scheme.
		const url = /^https?:\/\//i.test(site) ? site
				: /^[a-z][a-z0-9+.-]*:(?!\d)/i.test(site) ? ""
				: "https://" + site
		// BackendConnection.openUrl() puts the address in a script, so quotes, backslashes, angle
		// brackets and white space are not allowed.
		return /^[^\s"'\\<>]+$/.test(url) ? url : ""
	}

	function _versionNumbers(version) {
		const match = /^v?(\d+(?:\.\d+)*)/i.exec(String(version ?? "").trim())
		return match ? match[1].split(".").map(Number) : null
	}

	function _startRequest() {
		if (_sessionAppId.length > 0) {
			startUpdate(_sessionAppId)
		} else {
			startInstall()
		}
	}

	function _listedAppIds() {
		const appIds = []
		for (let i = 0; i < _appsInstantiator.count; ++i) {
			const app = _appsInstantiator.objectAt(i)
			if (app) {
				appIds.push(app.appId)
			}
		}
		return appIds
	}

	function _addedAppId(appName) {
		for (let i = 0; i < _appsInstantiator.count; ++i) {
			const app = _appsInstantiator.objectAt(i)
			if (app && app.appName === appName && _appIdsBeforeConfirm.indexOf(app.appId) < 0) {
				return app.appId
			}
		}
		return ""
	}

	function _showToast(text) {
		Global.showToastNotification(VenusOS.Notification_Info, text, 5000, Qt.PlainText)
	}

	function _fileTooLargeText(forUpdate) {
		const maxSize = forUpdate ? updateMaxTransferSize : installMaxTransferSize
		if (maxSize <= 0) {
			//% "This file is too large."
			return qsTrId("extensionmanager_file_too_large_no_size")
		}
		return forUpdate
				//: %1 = a size, such as "8.0 MB"
				//% "This file is too large. The largest file that can update an app is %1."
				? qsTrId("extensionmanager_update_file_too_large").arg(formatSize(maxSize))
				//: %1 = a size, such as "8.0 MB"
				//% "This file is too large. The largest file that can be added is %1."
				: qsTrId("extensionmanager_file_too_large").arg(formatSize(maxSize))
	}

	// Sends the chosen file once this GUI's own session waits for it.
	function _followUpload() {
		if (!uploader.supported) {
			return
		}
		if (isOwnSession && isAppSession && sessionActive) {
			// The mock backend has no file exchange to send the file to, and simulates the transfer.
			if (BackendConnection.type !== BackendConnection.MockSource
					&& uploader.fileName.length > 0 && !uploader.uploading && transferReady
					&& sessionState === VenusOS.FileExchange_State_Waiting && capabilityRef.length > 0) {
				uploader.upload(capabilityRef, BackendConnection.vrm ? BackendConnection.gxRelayUrl : "")
			}
		} else if (!uploader.uploading && !ownSessionStarting && _requestIds.length === 0) {
			// The file is kept while this GUI's own session starts, as the session may look idle
			// until its id, action and state have all been published. It is also kept while a start
			// request has no reply, as venus-extension-manager may still have started a session for it.
			uploader.clear()
		}
	}

	function _newRequestId() {
		return "gui-v2-" + Date.now().toString(36) + "-" + Math.floor(Math.random() * 0x7fffffff).toString(36)
	}

	function _writeRequest(request) {
		_requestIds = _requestIds.concat([request.requestId])
		_lastRequestId = request.requestId
		_requestPending = true
		_requestTimeout.restart()
		_request.setValue(JSON.stringify(request))
	}

	function _writeControl(command) {
		if (!isOwnSession) {
			return
		}
		const request = { "requestId": _newRequestId(), "sessionId": sessionId, "command": command }
		_pendingControlId = request.requestId
		_controlRequest.setValue(JSON.stringify(request))
	}

	// The user did not ask to cancel, so a refusal is not shown.
	function _cancelUnusedSession(id) {
		if (id.length === 0) {
			return
		}
		_unusedSessionId = id
		// venus-extension-manager may have ended the session already, such as when it was not kept alive.
		if (sessionId === id && sessionEnded) {
			_dismissUnusedSession()
			return
		}
		console.warn("ExtensionManager: cancelling session", id, "as its file is no longer chosen")
		const request = { "requestId": _newRequestId(), "sessionId": id, "command": "cancel" }
		_controlRequest.setValue(JSON.stringify(request))
	}

	// The session is not this GUI's own, so _handleOwnSessionEnd() does not dismiss it. The user did
	// not ask to dismiss it, so a refusal is not shown.
	function _dismissUnusedSession() {
		if (_unusedSessionId.length === 0 || sessionId !== _unusedSessionId || !sessionEnded) {
			return
		}
		const request = { "requestId": _newRequestId(), "sessionId": _unusedSessionId, "command": "dismiss" }
		_dismissedSessionId = _unusedSessionId
		_unusedSessionId = ""
		_controlRequest.setValue(JSON.stringify(request))
	}

	function _replyTo(requestIds, json) {
		if (!json) {
			return null
		}
		try {
			const reply = JSON.parse(json)
			return reply?.requestId && requestIds.indexOf(reply.requestId) >= 0 ? reply : null
		} catch (e) {
			return null
		}
	}

	function _handleReply(reply) {
		if (reply.result !== 1) {
			const code = reply.errorCode ?? 0
			console.warn("ExtensionManager: request refused:", code, reply.error ?? "")
			// Shown here, as the reply may come after the Apps page has closed.
			_showToast(errorText(code))
			root.requestRefused(code, reply.error ?? "")
		}
	}

	function _sessionChanged() {
		if (sessionActive && isAppSession && sessionId.length > 0) {
			_activeSessionId = sessionId
			if (sessionId === ownSessionId) {
				_awaitingOwnSession = false
			}
		}
		_saveReview()
		// Called later, so that the session's other values that changed at the same time have
		// been updated first.
		Qt.callLater(root._handleOwnSessionEnd)
		Qt.callLater(root._followUpload)
		Qt.callLater(root._dismissUnusedSession)
	}

	// Keeps the review, as venus-extension-manager may clear it after the review step.
	function _saveReview() {
		if (sessionState === VenusOS.FileExchange_State_Review && review && sessionId.length > 0) {
			_savedReview = review
			_savedReviewId = sessionId
		}
	}

	// Dismisses this GUI's own session when it has ended, and shows the result.
	function _handleOwnSessionEnd() {
		if (!isOwnSession || !sessionEnded || _handledSessionId === sessionId) {
			return
		}
		const state = sessionState
		// The Apps page shows why the session failed, in a dialog that dismisses the session when
		// the user closes it.
		if (state === VenusOS.FileExchange_State_Failed && sessionPage) {
			return
		}
		_handledSessionId = sessionId
		const review = sessionReview
		if (state !== VenusOS.FileExchange_State_Cancelled) {
			_result = {
				"failed": state === VenusOS.FileExchange_State_Failed,
				"isUpdate": isUpdate,
				"title": review ? review.AppName : "",
				"errorCode": errorCode,
				"filename": filename
			}
			_showResult()
		}
		if (state === VenusOS.FileExchange_State_Complete && !isUpdate && !isPartnerPackFile(filename)
				&& review && review.AppName.length > 0) {
			_addedAppName = review.AppName
			_addedAppTimeout.restart()
			_emitAppAdded()
		}
		_dismissedSessionId = sessionId
		_writeControl("dismiss")
	}

	// The user did not ask to dismiss the session again, so a refusal is not shown.
	function _retryDismiss() {
		console.warn("ExtensionManager: dismissing session", sessionId, "again")
		const request = { "requestId": _newRequestId(), "sessionId": sessionId, "command": "dismiss" }
		_controlRequest.setValue(JSON.stringify(request))
	}

	function _emitAppAdded() {
		if (_addedAppName.length === 0) {
			return
		}
		const appId = _addedAppId(_addedAppName)
		if (appId.length > 0) {
			_addedAppName = ""
			_addedAppTimeout.stop()
			root.appAdded(appId)
		}
	}

	// Moves the apps that the user removed, and that are no longer listed, to the toasts to show.
	function _checkRemovedApps() {
		// When venus-extension-manager stops, its apps are no longer listed, but they were not removed.
		if (!running) {
			return
		}
		const listed = _listedAppIds()
		const removing = {}
		const removed = []
		for (const appId in _removingApps) {
			if (listed.indexOf(appId) >= 0) {
				removing[appId] = _removingApps[appId]
			} else {
				removed.push(_removingApps[appId])
			}
		}
		if (removed.length > 0) {
			_removingApps = removing
			_removedTitles = _removedTitles.concat(removed)
			_showRemoved()
		}
	}

	// The toasts wait until the UI is shown, as removing an app that has plugins reloads the UI.
	function _showRemoved() {
		if (_removedTitles.length === 0 || Global.startupPhase !== VenusOS.Startup_Phase_Running) {
			return
		}
		const titles = _removedTitles
		_removedTitles = []
		for (const title of titles) {
			//: %1 = the app's name
			//% "%1 removed."
			const text = qsTrId("extensionmanager_removed").arg(title)
			Global.showToastNotification(VenusOS.Notification_Info, text, 3000, Qt.PlainText)
		}
	}

	function _updateEnabledAppCount() {
		let count = 0
		for (let i = 0; i < _appsInstantiator.count; ++i) {
			if (_appsInstantiator.objectAt(i)?.enabled) {
				++count
			}
		}
		_enabledAppCount = count
	}

	function _updateAppIds() {
		const ids = []
		for (let i = 0; i < _appsInstantiator.count; ++i) {
			const app = _appsInstantiator.objectAt(i)
			if (app) {
				ids.push(app.appId)
			}
		}
		_appIds = ids
	}

	// The count makes each value differ from the last, as a value that a path already has is not
	// sent again.
	function _sendKeepAlive() {
		_keepAlive.setValue(JSON.stringify({ "sessionId": sessionId, "count": ++_keepAliveCount }))
	}

	// Called when the reply or its sequence changes, as either may be published first. A reply is
	// taken only once, as its request is then no longer in _requestIds.
	function _takeRequestReply() {
		const reply = _replyTo(_requestIds, _requestReply.value)
		if (!reply) {
			return
		}
		const ids = _requestIds
		const index = ids.indexOf(reply.requestId)
		if (index === ids.length - 1) {
			_requestPending = false
			_requestTimeout.stop()
		}
		if (reply.result === 1) {
			// Older requests are dropped, so that a late reply to one of them does not replace the
			// session that this request started.
			_requestIds = ids.slice(index + 1)
			// In a browser, if this request's file has been dropped or replaced by a newer request's
			// file, nothing would be uploaded to the session that this request started.
			if (uploader.supported && (reply.requestId !== _lastRequestId || uploader.fileName.length === 0)) {
				_cancelUnusedSession(reply.sessionId ?? "")
				return
			}
			ownSessionId = reply.sessionId ?? ""
			// The session may have been published before the reply.
			_awaitingOwnSession = ownSessionId.length > 0 && ownSessionId !== _activeSessionId
			if (_awaitingOwnSession) {
				_ownSessionTimeout.restart()
			}
		} else {
			_requestIds = ids.filter(id => id !== reply.requestId)
			// A newer request has been written since, so the refusal of this one is only logged.
			if (reply.requestId !== _lastRequestId) {
				console.warn("ExtensionManager: earlier request refused:", reply.errorCode ?? 0, reply.error ?? "")
				return
			}
			if (!uploader.uploading) {
				uploader.clear()
			}
		}
		_handleReply(reply)
	}

	function _takeControlReply() {
		const reply = _replyTo([_pendingControlId], _controlReply.value)
		if (reply) {
			_pendingControlId = ""
			_handleReply(reply)
		}
	}

	// The text is made when the toast is shown, so that it is in the language that is in use then.
	function _showResult() {
		if (!_result || Global.startupPhase !== VenusOS.Startup_Phase_Running) {
			return
		}
		const result = _result
		_result = null
		let text
		if (result.failed) {
			const reason = failureText(result.errorCode, result.filename)
			text = result.isUpdate
					//: %1 = why the app could not be updated
					//% "The app could not be updated. %1"
					? qsTrId("extensionmanager_update_failed").arg(reason)
					//: %1 = why the app could not be added
					//% "The app could not be added. %1"
					: qsTrId("extensionmanager_add_failed").arg(reason)
		} else if (result.isUpdate) {
			text = result.title.length > 0
					//: %1 = the app's name
					//% "%1 updated."
					? qsTrId("extensionmanager_updated").arg(result.title)
					//% "App updated."
					: qsTrId("extensionmanager_updated_no_title")
		} else if (isPartnerPackFile(result.filename)) {
			// Unlike an app, a partner pack cannot be turned on or off in the Apps page, so the toast
			// does not say that it is turned off.
			text = result.title.length > 0
					//: %1 = the partner pack's name
					//% "%1 added."
					? qsTrId("extensionmanager_partner_pack_added").arg(result.title)
					//% "Partner pack added."
					: qsTrId("extensionmanager_partner_pack_added_no_title")
		} else {
			text = result.title.length > 0
					//: %1 = the app's name
					//% "%1 added. It is turned off."
					? qsTrId("extensionmanager_added").arg(result.title)
					//% "App added. It is turned off."
					: qsTrId("extensionmanager_added_no_title")
		}
		Global.showToastNotification(VenusOS.Notification_Info, text, 5000, Qt.PlainText)
	}

	onSessionIdChanged: _sessionChanged()
	onSessionStateChanged: {
		_sessionChanged()
		if (_keepingAlive) {
			_sendKeepAlive()
		}
	}
	// sessionActive may not have been updated yet when onSessionStateChanged is called.
	onSessionActiveChanged: _sessionChanged()
	onIsAppSessionChanged: _sessionChanged()
	onReviewChanged: _saveReview()
	onIsOwnSessionChanged: {
		Qt.callLater(root._handleOwnSessionEnd)
		Qt.callLater(root._followUpload)
	}
	onOwnSessionStartingChanged: Qt.callLater(root._followUpload)
	onTransferReadyChanged: Qt.callLater(root._followUpload)
	onCapabilityRefChanged: Qt.callLater(root._followUpload)
	// A failed session that was left to the Apps page is dismissed once that page has gone.
	onSessionPageChanged: Qt.callLater(root._handleOwnSessionEnd)
	on_KeepingAliveChanged: if (_keepingAlive) _sendKeepAlive()

	// The start requests whose replies are still handled, oldest first. A reply can come after the
	// time-out.
	property var _requestIds: []
	// The id of the last start request that was written.
	property string _lastRequestId
	property bool _requestPending
	property string _pendingControlId
	// The last session that was published as an active app session.
	property string _activeSessionId
	property bool _awaitingOwnSession
	property var _savedReview
	property string _savedReviewId
	// The session whose end this GUI has handled.
	property string _handledSessionId
	// The last session that this GUI asked venus-extension-manager to dismiss.
	property string _dismissedSessionId
	// The session whose file is no longer chosen, until this GUI dismisses it.
	property string _unusedSessionId
	// The result of this GUI's own session, until it is shown.
	property var _result
	// The AppName of the app that this GUI's own session added, until the app is listed.
	property string _addedAppName
	// The AppIds of the apps that were listed when this GUI last confirmed a session.
	property var _appIdsBeforeConfirm: []
	// The session that this GUI last confirmed.
	property string _confirmedSessionId
	// The AppId of the app that startSession() updates, or "" if it adds an app or a partner pack.
	property string _sessionAppId
	// The titles of the apps that the user removed, by AppId, until they are no longer listed.
	property var _removingApps: ({})
	// The titles of the removed apps, until the toasts are shown.
	property var _removedTitles: []
	property int _enabledAppCount
	property var _appIds: []
	property int _keepAliveCount
	// venus-extension-manager cancels this GUI's own session if it is not kept alive while it waits
	// for the file, or while the file is checked or reviewed. While the file is received, the
	// file keeps the session alive.
	readonly property bool _keepingAlive: isOwnSession
			&& (sessionState === VenusOS.FileExchange_State_Waiting
				|| sessionState === VenusOS.FileExchange_State_Validating
				|| sessionState === VenusOS.FileExchange_State_Review)

	// If no reply to a start request has come within 10 seconds, stop waiting for it, so that
	// another request can be started. A reply that comes later is still handled.
	readonly property Timer _requestTimeout: Timer {
		interval: 10000
		onTriggered: root._requestPending = false
	}

	// Without this, a session that venus-extension-manager never publishes would stop this GUI from
	// starting another session.
	readonly property Timer _ownSessionTimeout: Timer {
		interval: 10000
		onTriggered: {
			if (!root._awaitingOwnSession) {
				return
			}
			root._awaitingOwnSession = false
			// In a browser, the chosen file is then dropped (see _followUpload()), so a session that
			// venus-extension-manager publishes later would wait for a file that is never sent.
			if (root.uploader.supported) {
				const id = root.ownSessionId
				root.ownSessionId = ""
				root._cancelUnusedSession(id)
			}
		}
	}

	// The session stays until it is dismissed, so the dismiss is sent again if venus-extension-manager
	// refused it, or if the request was lost, such as when the connection dropped.
	readonly property Timer _dismissRetryTimer: Timer {
		interval: 10000
		repeat: true
		running: root.sessionEnded && root._dismissedSessionId === root.sessionId
		onTriggered: root._retryDismiss()
	}

	// Stops waiting for an added app to be listed.
	readonly property Timer _addedAppTimeout: Timer {
		interval: 5000
		onTriggered: root._addedAppName = ""
	}

	readonly property Timer _keepAliveTimer: Timer {
		interval: 1000
		repeat: true
		running: root._keepingAlive
		onTriggered: root._sendKeepAlive()
	}

	readonly property Connections _globalConnections: Connections {
		target: Global
		function onStartupPhaseChanged() {
			root._showResult()
			root._showRemoved()
		}
	}

	readonly property Connections _uploaderConnections: Connections {
		target: root.uploader

		function onFileChosen() {
			const forUpdate = root._sessionAppId.length > 0
			const maxSize = forUpdate ? root.updateMaxTransferSize : root.installMaxTransferSize
			if (maxSize > 0 && root.uploader.fileSize > maxSize) {
				root._showToast(root._fileTooLargeText(forUpdate))
				root.uploader.clear()
				return
			}
			root._startRequest()
		}

		function onUploadFinished() {
			root.uploader.clear()
		}

		function onUploadFailed(status, message) {
			root.uploader.clear()
			// The message comes from the GX device or the browser, and is not one of gui-v2's
			// translated texts, so it is only logged.
			if (status !== 0 || message.length > 0) {
				console.warn("ExtensionManager: the file could not be sent:", status, message)
			}
			// If the session has ended, such as when the user cancelled it, there is nothing to say.
			if (root.isOwnSession
					&& (root.sessionState === VenusOS.FileExchange_State_Waiting
						|| root.sessionState === VenusOS.FileExchange_State_Receiving)) {
				// The GX device refuses a file that is too large with 413, and a file that there
				// is not enough storage for with 507.
				root._showToast(status === 413 ? root._fileTooLargeText(root.isUpdate)
						: status === 507 ? root.errorText(VenusOS.ExtensionManager_Error_NoSpace)
						//% "The file could not be sent."
						: qsTrId("extensionmanager_upload_failed"))
				root.cancel()
			}
		}
	}

	// The listed apps, so that an added app is found by its AppName, a removed app is noticed, and
	// appIds and enabledAppCount are kept up to date.
	readonly property Instantiator _appsInstantiator: Instantiator {
		model: root.appsModel
		delegate: QtObject {
			id: app

			required property VeQItem item
			readonly property string uid: item.itemParent().uid
			readonly property string appId: uid.substring(uid.lastIndexOf("/") + 1)
			readonly property string appName: item.value ?? ""
			readonly property bool enabled: _enable.value === 1

			readonly property VeQuickItem _enable: VeQuickItem {
				uid: app.uid + "/Enable"
			}

			onAppNameChanged: Qt.callLater(root._emitAppAdded)
			onEnabledChanged: Qt.callLater(root._updateEnabledAppCount)
		}
		onObjectAdded: {
			Qt.callLater(root._emitAppAdded)
			Qt.callLater(root._updateEnabledAppCount)
			Qt.callLater(root._updateAppIds)
		}
		onObjectRemoved: {
			Qt.callLater(root._updateEnabledAppCount)
			Qt.callLater(root._updateAppIds)
			Qt.callLater(root._checkRemovedApps)
		}
	}

	readonly property VeQItemSortTableModel _partnerPackModel: VeQItemSortTableModel {
		filterFlags: VeQItemSortTableModel.FilterInvalid
		dynamicSortFilter: true
		model: VeQItemChildModel {
			model: VeQItemTableModel {
				uids: [ root.serviceUid + "/GxPartnerPack" ]
				flags: VeQItemTableModel.AddChildren | VeQItemTableModel.AddNonLeaves | VeQItemTableModel.DontAddItem
			}
			childId: "AppName"
		}
	}

	readonly property bool _secured: _securityProfile.value === VenusOS.Security_Profile_Secured

	readonly property VeQuickItem _mode: VeQuickItem {
		uid: root.serviceUid + "/Mode"
	}
	readonly property VeQuickItem _firmwareVersion: VeQuickItem {
		uid: Services.platform.serviceUid + "/Firmware/Installed/Version"
	}
	readonly property VeQuickItem _networkServices: VeQuickItem {
		uid: Services.platform.serviceUid + "/Network/Services"
	}
	readonly property VeQuickItem _securityProfile: VeQuickItem {
		uid: Services.settings.serviceUid + "/Settings/System/SecurityProfile"
	}

	readonly property VeQuickItem _request: VeQuickItem {
		uid: root.serviceUid + "/FileExchange/Request"
	}
	readonly property VeQuickItem _requestReply: VeQuickItem {
		uid: root.serviceUid + "/FileExchange/RequestReply"
		onValueChanged: root._takeRequestReply()
	}
	readonly property VeQuickItem _requestSequence: VeQuickItem {
		uid: root.serviceUid + "/FileExchange/RequestSequence"
		onValueChanged: root._takeRequestReply()
	}
	readonly property VeQuickItem _controlRequest: VeQuickItem {
		uid: root.serviceUid + "/FileExchange/ControlRequest"
	}
	readonly property VeQuickItem _controlReply: VeQuickItem {
		uid: root.serviceUid + "/FileExchange/ControlReply"
		onValueChanged: root._takeControlReply()
	}
	readonly property VeQuickItem _controlSequence: VeQuickItem {
		uid: root.serviceUid + "/FileExchange/ControlSequence"
		onValueChanged: root._takeControlReply()
	}
	readonly property VeQuickItem _keepAlive: VeQuickItem {
		uid: root.serviceUid + "/FileExchange/KeepAlive"
	}

	readonly property VeQuickItem _sessionId: VeQuickItem {
		uid: root.serviceUid + "/FileExchange/Session/Id"
	}
	readonly property VeQuickItem _action: VeQuickItem {
		uid: root.serviceUid + "/FileExchange/Session/Action"
	}
	readonly property VeQuickItem _state: VeQuickItem {
		uid: root.serviceUid + "/FileExchange/Session/State"
	}
	readonly property VeQuickItem _review: VeQuickItem {
		uid: root.serviceUid + "/FileExchange/Session/Review"
	}
	readonly property VeQuickItem _errorCode: VeQuickItem {
		uid: root.serviceUid + "/FileExchange/Session/ErrorCode"
	}
	readonly property VeQuickItem _error: VeQuickItem {
		uid: root.serviceUid + "/FileExchange/Session/Error"
	}
	readonly property VeQuickItem _canConfirm: VeQuickItem {
		uid: root.serviceUid + "/FileExchange/Session/CanConfirm"
	}
	readonly property VeQuickItem _canCancel: VeQuickItem {
		uid: root.serviceUid + "/FileExchange/Session/CanCancel"
	}
	readonly property VeQuickItem _transferReady: VeQuickItem {
		uid: root.serviceUid + "/FileExchange/Session/Transfer/Ready"
	}
	readonly property VeQuickItem _capabilityRef: VeQuickItem {
		uid: root.serviceUid + "/FileExchange/Session/Transfer/CapabilityRef"
	}
	readonly property VeQuickItem _filename: VeQuickItem {
		uid: root.serviceUid + "/FileExchange/Session/Transfer/Filename"
	}
	readonly property VeQuickItem _fileSize: VeQuickItem {
		uid: root.serviceUid + "/FileExchange/Session/Transfer/FileSize"
	}
	readonly property VeQuickItem _bytesTransferred: VeQuickItem {
		uid: root.serviceUid + "/FileExchange/Session/Transfer/BytesTransferred"
	}

	readonly property VeQuickItem _installAvailable: VeQuickItem {
		uid: root.serviceUid + "/FileExchange/Actions/app_install/Available"
	}
	readonly property VeQuickItem _installUnavailableReason: VeQuickItem {
		uid: root.serviceUid + "/FileExchange/Actions/app_install/UnavailableReason"
	}
	readonly property VeQuickItem _installMaxTransferSize: VeQuickItem {
		uid: root.serviceUid + "/FileExchange/Actions/app_install/MaxTransferSize"
	}
	readonly property VeQuickItem _updateAvailable: VeQuickItem {
		uid: root.serviceUid + "/FileExchange/Actions/app_update/Available"
	}
	readonly property VeQuickItem _updateUnavailableReason: VeQuickItem {
		uid: root.serviceUid + "/FileExchange/Actions/app_update/UnavailableReason"
	}
	readonly property VeQuickItem _updateMaxTransferSize: VeQuickItem {
		uid: root.serviceUid + "/FileExchange/Actions/app_update/MaxTransferSize"
	}
}
