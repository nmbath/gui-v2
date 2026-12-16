/*
** Copyright (C) 2026 Victron Energy B.V.
** See LICENSE.txt for license information.
*/

#include "appfileuploader.h"

#include <QHash>

using namespace Victron::VenusOS;

#if defined(VENUS_WEBASSEMBLY_BUILD)
#include <emscripten.h>
#include <emscripten/bind.h>

namespace {

// The uploaders, by the id that JavaScript knows them by.
QHash<int, AppFileUploader *> &uploaders()
{
	static QHash<int, AppFileUploader *> instances;
	return instances;
}

int nextUploaderId = 1;

}

// Each uploader's chosen file is kept in JavaScript, as a File, so the file is not copied into
// the application's memory.
EM_JS(void, appFileUploaderChooseFile, (int id, const char *accept), {
	const input = document.createElement('input');
	input.type = 'file';
	input.accept = UTF8ToString(accept);
	input.style.display = 'none';
	input.addEventListener('change', () => {
		const file = input.files && input.files.length > 0 ? input.files[0] : null;
		input.remove();
		if (file) {
			Module.appFileUploaderFiles = Module.appFileUploaderFiles || {};
			Module.appFileUploaderFiles[id] = file;
			Module.jsAppFileUploaderChosen(id, file.name, file.size);
		}
	});
	input.addEventListener('cancel', () => input.remove());
	document.body.appendChild(input);
	input.click();
});

// Sends the file in two requests, as venus-extension-manager expects: the admit request asks to send a
// file of this size and name, and its reply gives the address to send the file to. The file is
// sent with its name again, as venus-extension-manager accepts only a file with the name and size that
// were admitted. Via VRM, gxUrl is the address of VRM's relay to the GX device, which refuses the
// browser's CORS preflight requests. So these are requests that need none: a POST with no headers of
// its own, and a file without a type. The result of an upload that appFileUploaderClear() stopped is not reported, so
// that it does not affect a file that is chosen after it.
EM_JS(void, appFileUploaderUpload, (int id, const char *capabilityRef, const char *gxUrl), {
	const file = Module.appFileUploaderFiles ? Module.appFileUploaderFiles[id] : null;
	if (!file) {
		Module.jsAppFileUploaderFailed(id, 0, '');
		return;
	}
	const controller = new AbortController();
	Module.appFileUploaderControllers = Module.appFileUploaderControllers || {};
	Module.appFileUploaderControllers[id] = controller;
	const reply = (response) => response.json()
		.catch(() => ({}))
		.then((json) => ({ ok: response.ok, status: response.status, json: json || {} }));
	const refused = (result) => {
		const error = new Error(result.json.message || '');
		error.status = result.status;
		return error;
	};
	const gxOrigin = UTF8ToString(gxUrl) || location.origin;
	const admitUrl = new URL('/exchange/' + encodeURIComponent(UTF8ToString(capabilityRef)) + '/admit', gxOrigin);
	admitUrl.searchParams.set('size', file.size);
	admitUrl.searchParams.set('name', file.name);
	fetch(admitUrl.href, {
		method: 'POST',
		credentials: 'include',
		signal: controller.signal
	}).then(reply).then((admit) => {
		if (!admit.ok || !admit.json.accepted || !admit.json.uploadUrl) {
			throw refused(admit);
		}
		const uploadUrl = new URL(admit.json.uploadUrl, gxOrigin);
		uploadUrl.searchParams.set('name', file.name);
		return fetch(uploadUrl.href, {
			method: 'POST',
			credentials: 'include',
			body: new Blob([file]),
			signal: controller.signal
		}).then(reply);
	}).then((upload) => {
		if (!upload.ok || !upload.json.accepted) {
			throw refused(upload);
		}
	}).then(() => {
		if (!controller.signal.aborted) {
			Module.jsAppFileUploaderFinished(id);
		}
	}, (error) => {
		if (!controller.signal.aborted) {
			Module.jsAppFileUploaderFailed(id,
				(error && Number.isInteger(error.status)) ? error.status : 0,
				(error && error.message) ? String(error.message) : '');
		}
	});
});

EM_JS(void, appFileUploaderClear, (int id), {
	const controller = Module.appFileUploaderControllers ? Module.appFileUploaderControllers[id] : null;
	if (controller) {
		controller.abort();
		delete Module.appFileUploaderControllers[id];
	}
	if (Module.appFileUploaderFiles) {
		delete Module.appFileUploaderFiles[id];
	}
});

void jsAppFileUploaderChosen(int id, std::string fileName, double fileSize)
{
	if (AppFileUploader *uploader = uploaders().value(id)) {
		uploader->handleFileChosen(QString::fromStdString(fileName), static_cast<qint64>(fileSize));
	}
}

void jsAppFileUploaderFinished(int id)
{
	if (AppFileUploader *uploader = uploaders().value(id)) {
		uploader->handleUploadFinished();
	}
}

void jsAppFileUploaderFailed(int id, int status, std::string message)
{
	if (AppFileUploader *uploader = uploaders().value(id)) {
		uploader->handleUploadFailed(status, QString::fromStdString(message));
	}
}

EMSCRIPTEN_BINDINGS(appfileuploader_bindings) {
	using namespace emscripten;
	function("jsAppFileUploaderChosen", &jsAppFileUploaderChosen);
	function("jsAppFileUploaderFinished", &jsAppFileUploaderFinished);
	function("jsAppFileUploaderFailed", &jsAppFileUploaderFailed);
}
#endif

AppFileUploader::AppFileUploader(QObject *parent)
	: QObject(parent)
{
#if defined(VENUS_WEBASSEMBLY_BUILD)
	m_id = nextUploaderId++;
	uploaders().insert(m_id, this);
#endif
}

AppFileUploader::~AppFileUploader()
{
#if defined(VENUS_WEBASSEMBLY_BUILD)
	uploaders().remove(m_id);
	appFileUploaderClear(m_id);
#endif
}

bool AppFileUploader::supported() const
{
#if defined(VENUS_WEBASSEMBLY_BUILD)
	return true;
#else
	return false;
#endif
}

QString AppFileUploader::fileName() const
{
	return m_fileName;
}

qint64 AppFileUploader::fileSize() const
{
	return m_fileSize;
}

bool AppFileUploader::uploading() const
{
	return m_uploading;
}

void AppFileUploader::chooseFile(const QString &accept)
{
#if defined(VENUS_WEBASSEMBLY_BUILD)
	appFileUploaderChooseFile(m_id, accept.toUtf8().constData());
#else
	Q_UNUSED(accept)
#endif
}

void AppFileUploader::upload(const QString &capabilityRef, const QString &gxUrl)
{
	if (m_uploading) {
		return;
	}
#if defined(VENUS_WEBASSEMBLY_BUILD)
	setUploading(true);
	appFileUploaderUpload(m_id, capabilityRef.toUtf8().constData(), gxUrl.toUtf8().constData());
#else
	Q_UNUSED(capabilityRef)
	Q_UNUSED(gxUrl)
	Q_EMIT uploadFailed(0, QString());
#endif
}

void AppFileUploader::clear()
{
#if defined(VENUS_WEBASSEMBLY_BUILD)
	appFileUploaderClear(m_id);
#endif
	setUploading(false);
	if (!m_fileName.isEmpty() || m_fileSize != 0) {
		m_fileName.clear();
		m_fileSize = 0;
		Q_EMIT fileChanged();
	}
}

void AppFileUploader::handleFileChosen(const QString &fileName, qint64 fileSize)
{
	m_fileName = fileName;
	m_fileSize = fileSize;
	Q_EMIT fileChanged();
	Q_EMIT fileChosen();
}

void AppFileUploader::handleUploadFinished()
{
	setUploading(false);
	Q_EMIT uploadFinished();
}

void AppFileUploader::handleUploadFailed(int status, const QString &message)
{
	setUploading(false);
	Q_EMIT uploadFailed(status, message);
}

void AppFileUploader::setUploading(bool uploading)
{
	if (m_uploading != uploading) {
		m_uploading = uploading;
		Q_EMIT uploadingChanged();
	}
}
