/*
** Copyright (C) 2026 Victron Energy B.V.
** See LICENSE.txt for license information.
*/

#include "baseextensionmanager.h"
#include "backendconnection.h"
#include "enums.h"
#include "logging.h"

#include <QDateTime>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonParseError>
#include <QJsonValue>
#include <QRandomGenerator>
#include <QRegularExpression>
#include <QUrl>

#include <algorithm>
#include <cmath>

using namespace Victron::VenusOS;

namespace {

// Sorts the apps by name, case-insensitively. A corrupt app has an empty AppName, so it is sorted
// by its AppId.
class AppsSortModel : public VeQItemSortTableModel
{
public:
	using VeQItemSortTableModel::VeQItemSortTableModel;

protected:
	bool lessThan(const QModelIndex &left, const QModelIndex &right) const override
	{
		return sortName(left) < sortName(right);
	}

private:
	QString sortName(const QModelIndex &index) const
	{
		VeQItem *item = sourceModel()->data(index, VeQItemTableModel::ItemRole).value<VeQItem *>();
		if (!item) {
			return QString();
		}
		const QString name = item->getValue().toString();
		return (name.isEmpty() && item->itemParent() ? item->itemParent()->id() : name).toLower();
	}
};

bool isNull(const QVariant &value)
{
	return !value.isValid() || value.isNull();
}

// The text of a value, or "" if there is none.
QString text(const QVariant &value)
{
	return isNull(value) ? QString() : value.toString();
}

int intOr(const QVariant &value, int defaultValue)
{
	return isNull(value) ? defaultValue : value.toInt();
}

double doubleOr(const QVariant &value, double defaultValue)
{
	return isNull(value) ? defaultValue : value.toDouble();
}

// Whether the value is a number that equals n. A string or a boolean is not a number, even if it
// converts to one.
bool equalsNumber(const QVariant &value, double n)
{
	switch (value.typeId()) {
	case QMetaType::Int:
	case QMetaType::UInt:
	case QMetaType::Long:
	case QMetaType::ULong:
	case QMetaType::LongLong:
	case QMetaType::ULongLong:
	case QMetaType::Short:
	case QMetaType::UShort:
	case QMetaType::Char:
	case QMetaType::SChar:
	case QMetaType::UChar:
	case QMetaType::Float:
	case QMetaType::Double:
		return value.toDouble() == n;
	default:
		return false;
	}
}

QString jsonText(const QJsonObject &object, const QString &key)
{
	const QJsonValue value = object.value(key);
	return value.isUndefined() || value.isNull() ? QString() : value.toVariant().toString();
}

int jsonInt(const QJsonObject &object, const QString &key)
{
	const QJsonValue value = object.value(key);
	return value.isUndefined() || value.isNull() ? 0 : value.toVariant().toInt();
}

bool isSuccess(const QJsonObject &reply)
{
	const QJsonValue result = reply.value(QStringLiteral("result"));
	return result.isDouble() && result.toDouble() == 1;
}

// The whole number at the start of a review value, as JavaScript's parseInt() reads it, or 0 if
// there is none.
double reviewNumber(const QJsonValue &value)
{
	if (value.isDouble()) {
		return std::trunc(value.toDouble());
	}
	if (value.isString()) {
		static const QRegularExpression number(QStringLiteral("^\\s*([+-]?\\d+)"));
		const QRegularExpressionMatch match = number.match(value.toString());
		if (match.hasMatch()) {
			return match.captured(1).toDouble();
		}
	}
	return 0;
}

QVariant reviewFromJson(const QString &json)
{
	if (json.isEmpty()) {
		return QVariant();
	}
	// QJsonDocument reads only an object or an array, so the text is put in an array, as it may
	// hold any JSON value.
	QJsonParseError error;
	const QJsonDocument document = QJsonDocument::fromJson(
			(QLatin1Char('[') + json + QLatin1Char(']')).toUtf8(), &error);
	if (error.error != QJsonParseError::NoError || document.array().size() != 1) {
		qCWarning(venusGui).noquote() << "ExtensionManager: the review is not valid JSON:"
				<< (error.error != QJsonParseError::NoError ? error.errorString() : QStringLiteral("not a single value"));
		return QVariant();
	}
	const QJsonValue value = document.array().first();
	if (!value.isObject()) {
		return QVariant();
	}
	const QJsonObject review = value.toObject();
	const auto reviewText = [&review](const char *key) {
		const QJsonValue v = review.value(QLatin1String(key));
		return v.isString() ? v.toString() : QString();
	};
	return QVariantMap {
		{ QStringLiteral("appName"), reviewText("AppName") },
		{ QStringLiteral("version"), reviewText("Version") },
		{ QStringLiteral("minVenusOs"), reviewText("MinVenusOs") },
		{ QStringLiteral("description"), reviewText("Description") },
		{ QStringLiteral("company"), reviewText("Company") },
		{ QStringLiteral("website"), reviewText("Website") },
		{ QStringLiteral("license"), reviewText("license") },
		{ QStringLiteral("installedVersion"), reviewText("installedVersion") },
		{ QStringLiteral("appSize"), reviewNumber(review.value(QLatin1String("appSize"))) },
		{ QStringLiteral("components"), reviewNumber(review.value(QLatin1String("Components"))) },
	};
}

// The address of the first ethernet or wifi network that is connected, from /Network/Services.
QString addressFromNetworkServices(const QString &json)
{
	const QJsonDocument document = QJsonDocument::fromJson(json.toUtf8());
	if (!document.isObject()) {
		return QString();
	}
	const QJsonObject services = document.object();
	for (const QString &tech : { QStringLiteral("ethernet"), QStringLiteral("wifi") }) {
		const QJsonValue networks = services.value(tech);
		QJsonArray list;
		if (networks.isObject()) {
			const QJsonObject object = networks.toObject();
			for (auto it = object.constBegin(); it != object.constEnd(); ++it) {
				list.append(it.value());
			}
		} else if (networks.isArray()) {
			list = networks.toArray();
		}
		for (const QJsonValue &network : std::as_const(list)) {
			const QJsonValue address = network.toObject().value(QLatin1String("Address"));
			const QString state = network.toObject().value(QLatin1String("State")).toString();
			if (address.isString() && !address.toString().isEmpty()
					&& (state == QLatin1String("ready") || state == QLatin1String("online"))) {
				return address.toString();
			}
		}
	}
	return QString();
}

std::optional<QList<double>> versionNumbers(const QVariant &version)
{
	static const QRegularExpression numbers(QStringLiteral("^[vV]?(\\d+(?:\\.\\d+)*)"));
	const QRegularExpressionMatch match = numbers.match(text(version).trimmed());
	if (!match.hasMatch()) {
		return std::nullopt;
	}
	QList<double> result;
	for (const QString &number : match.captured(1).split(QLatin1Char('.'))) {
		result.append(number.toDouble());
	}
	return result;
}

}

BaseExtensionManager::BaseExtensionManager(QObject *parent)
	: QObject(parent)
	, m_serviceUid(BackendConnection::create()->serviceUidForType(QStringLiteral("extensionmanager")))
{
	const QString platformUid = BackendConnection::create()->serviceUidForType(QStringLiteral("platform"));
	const QString settingsUid = BackendConnection::create()->serviceUidForType(QStringLiteral("settings"));
	const QString fileExchangeUid = m_serviceUid + QStringLiteral("/FileExchange/");
	const QString sessionUid = fileExchangeUid + QStringLiteral("Session/");
	const QString transferUid = sessionUid + QStringLiteral("Transfer/");
	const QString installUid = fileExchangeUid + QStringLiteral("Actions/app_install/");
	const QString updateUid = fileExchangeUid + QStringLiteral("Actions/app_update/");
	const QHash<Item, QString> uids = {
		{ Mode, m_serviceUid + QStringLiteral("/Mode") },
		{ FirmwareVersion, platformUid + QStringLiteral("/Firmware/Installed/Version") },
		{ NetworkServices, platformUid + QStringLiteral("/Network/Services") },
		{ SecurityProfile, settingsUid + QStringLiteral("/Settings/System/SecurityProfile") },
		{ Request, fileExchangeUid + QStringLiteral("Request") },
		{ RequestReply, fileExchangeUid + QStringLiteral("RequestReply") },
		{ RequestSequence, fileExchangeUid + QStringLiteral("RequestSequence") },
		{ ControlRequest, fileExchangeUid + QStringLiteral("ControlRequest") },
		{ ControlReply, fileExchangeUid + QStringLiteral("ControlReply") },
		{ ControlSequence, fileExchangeUid + QStringLiteral("ControlSequence") },
		{ KeepAlive, fileExchangeUid + QStringLiteral("KeepAlive") },
		{ SessionId, sessionUid + QStringLiteral("Id") },
		{ SessionAction, sessionUid + QStringLiteral("Action") },
		{ SessionState, sessionUid + QStringLiteral("State") },
		{ SessionReview, sessionUid + QStringLiteral("Review") },
		{ SessionErrorCode, sessionUid + QStringLiteral("ErrorCode") },
		{ SessionError, sessionUid + QStringLiteral("Error") },
		{ SessionCanConfirm, sessionUid + QStringLiteral("CanConfirm") },
		{ SessionCanCancel, sessionUid + QStringLiteral("CanCancel") },
		{ TransferReady, transferUid + QStringLiteral("Ready") },
		{ TransferCapabilityRef, transferUid + QStringLiteral("CapabilityRef") },
		{ TransferFilename, transferUid + QStringLiteral("Filename") },
		{ TransferFileSize, transferUid + QStringLiteral("FileSize") },
		{ TransferBytesTransferred, transferUid + QStringLiteral("BytesTransferred") },
		{ InstallAvailable, installUid + QStringLiteral("Available") },
		{ InstallUnavailableReason, installUid + QStringLiteral("UnavailableReason") },
		{ InstallMaxTransferSize, installUid + QStringLiteral("MaxTransferSize") },
		{ UpdateAvailable, updateUid + QStringLiteral("Available") },
		{ UpdateUnavailableReason, updateUid + QStringLiteral("UnavailableReason") },
		{ UpdateMaxTransferSize, updateUid + QStringLiteral("MaxTransferSize") },
	};
	for (int i = 0; i < ItemCount; ++i) {
		m_items[i].setUid(uids.value(static_cast<Item>(i)));
	}

	// The apps' AppName items, without the apps whose AppName is not valid.
	m_appsTableModel = new VeQItemTableModel(
			VeQItemTableModel::AddChildren | VeQItemTableModel::AddNonLeaves | VeQItemTableModel::DontAddItem, this);
	m_appsTableModel->setUids({ m_serviceUid + QStringLiteral("/GxApps") });
	m_appsTableModel->componentComplete();
	m_appsChildModel = new VeQItemChildModel(this);
	m_appsChildModel->setChildId(QStringLiteral("AppName"));
	m_appsChildModel->setSourceModel(m_appsTableModel);
	m_appsModel = new AppsSortModel(this);
	m_appsModel->setFilterFlags(VeQItemSortTableModel::FilterInvalid);
	m_appsModel->setModel(m_appsChildModel);
	m_appsModel->componentComplete();
	m_appsModel->sort(VeQItemTableModel::ValueColumn);

	m_partnerPackTableModel = new VeQItemTableModel(
			VeQItemTableModel::AddChildren | VeQItemTableModel::AddNonLeaves | VeQItemTableModel::DontAddItem, this);
	m_partnerPackTableModel->setUids({ m_serviceUid + QStringLiteral("/GxPartnerPack") });
	m_partnerPackTableModel->componentComplete();
	m_partnerPackChildModel = new VeQItemChildModel(this);
	m_partnerPackChildModel->setChildId(QStringLiteral("AppName"));
	m_partnerPackChildModel->setSourceModel(m_partnerPackTableModel);
	m_partnerPackModel = new VeQItemSortTableModel(this);
	m_partnerPackModel->setFilterFlags(VeQItemSortTableModel::FilterInvalid);
	m_partnerPackModel->setModel(m_partnerPackChildModel);
	m_partnerPackModel->componentComplete();

	m_uploader = new AppFileUploader(this);

	m_requestTimeout.setInterval(10000);
	m_requestTimeout.setSingleShot(true);
	m_ownSessionTimeout.setInterval(10000);
	m_ownSessionTimeout.setSingleShot(true);
	m_dismissRetryTimer.setInterval(10000);
	m_addedAppTimeout.setInterval(5000);
	m_addedAppTimeout.setSingleShot(true);
	m_keepAliveTimer.setInterval(1000);

	for (int i = 0; i < ItemCount; ++i) {
		switch (i) {
		case Request:
		case ControlRequest:
		case KeepAlive:
			break;
		case RequestReply:
		case RequestSequence:
			// Either may be published first.
			connect(&m_items[i], &VeQuickItem::valueChanged, this, &BaseExtensionManager::takeRequestReply);
			break;
		case ControlReply:
		case ControlSequence:
			connect(&m_items[i], &VeQuickItem::valueChanged, this, &BaseExtensionManager::takeControlReply);
			break;
		default:
			connect(&m_items[i], &VeQuickItem::valueChanged, this, &BaseExtensionManager::update);
			break;
		}
	}

	// The listed apps, so that an added app is found by its AppName, a removed app is noticed, and
	// enabledAppCount is kept up to date.
	connect(m_appsModel, &QAbstractItemModel::rowsInserted, this, [this]() {
		schedule(EmitAppAdded | UpdateEnabledAppCount);
	});
	connect(m_appsModel, &QAbstractItemModel::rowsRemoved, this, [this]() {
		schedule(UpdateEnabledAppCount | CheckRemovedApps);
	});
	connect(m_appsModel, &QAbstractItemModel::modelReset, this, [this]() {
		schedule(EmitAppAdded | UpdateEnabledAppCount | CheckRemovedApps);
	});
	connect(m_appsModel, &QAbstractItemModel::layoutChanged, this, [this]() {
		schedule(EmitAppAdded | UpdateEnabledAppCount | CheckRemovedApps);
	});
	connect(m_appsModel, &QAbstractItemModel::dataChanged, this, [this]() {
		schedule(EmitAppAdded);
	});
	connect(m_partnerPackModel, &VeQItemSortTableModel::rowCountChanged, this, &BaseExtensionManager::update);

	connect(m_uploader, &AppFileUploader::fileChosen, this, &BaseExtensionManager::fileChosen);
	connect(m_uploader, &AppFileUploader::uploadFinished, m_uploader, &AppFileUploader::clear);
	connect(m_uploader, &AppFileUploader::uploadFailed, this, &BaseExtensionManager::uploadFailed);

	connect(&m_requestTimeout, &QTimer::timeout, this, [this]() {
		m_requestPending = false;
		update();
	});
	connect(&m_ownSessionTimeout, &QTimer::timeout, this, &BaseExtensionManager::ownSessionTimedOut);
	connect(&m_dismissRetryTimer, &QTimer::timeout, this, &BaseExtensionManager::retryDismiss);
	connect(&m_addedAppTimeout, &QTimer::timeout, this, [this]() {
		m_addedAppName.clear();
	});
	connect(&m_keepAliveTimer, &QTimer::timeout, this, &BaseExtensionManager::sendKeepAlive);

	update();
	schedule(EmitAppAdded | UpdateEnabledAppCount);
}

BaseExtensionManager::~BaseExtensionManager()
{
	// The models are deleted first, so that they do not call this while its items are destroyed.
	delete m_appsModel;
	delete m_appsChildModel;
	delete m_appsTableModel;
	delete m_partnerPackModel;
	delete m_partnerPackChildModel;
	delete m_partnerPackTableModel;
	qDeleteAll(m_enableItems);
}

void BaseExtensionManager::setOwnSessionId(const QString &ownSessionId)
{
	if (m_ownSessionId != ownSessionId) {
		m_ownSessionId = ownSessionId;
		update();
	}
}

void BaseExtensionManager::setSessionPage(QQuickItem *sessionPage)
{
	if (m_sessionPage == sessionPage) {
		return;
	}
	if (m_sessionPage) {
		disconnect(m_sessionPage, &QObject::destroyed, this, nullptr);
	}
	m_sessionPage = sessionPage;
	if (m_sessionPage) {
		connect(m_sessionPage, &QObject::destroyed, this, [this]() {
			m_sessionPage = nullptr;
			Q_EMIT sessionPageChanged();
			// A failed session that was left to the Apps page is dismissed once that page has gone.
			schedule(HandleOwnSessionEnd);
		});
	}
	Q_EMIT sessionPageChanged();
	schedule(HandleOwnSessionEnd);
}

void BaseExtensionManager::startSession(const QString &updateAppId)
{
	m_sessionAppId = updateAppId;
	if (m_uploader->supported()) {
		// The file of an earlier session may still be being sent. It is dropped, so that it does
		// not affect the new session.
		m_uploader->clear();
		m_uploader->chooseFile(fileTypes(!updateAppId.isEmpty()));
	} else {
		startRequest();
	}
}

void BaseExtensionManager::startInstall()
{
	writeRequest(QStringLiteral("app-install"), QJsonObject());
}

void BaseExtensionManager::startUpdate(const QString &appId)
{
	writeRequest(QStringLiteral("app-update"), QJsonObject { { QStringLiteral("name"), appId } });
}

void BaseExtensionManager::confirm()
{
	if (!m_state.isOwnSession) {
		return;
	}
	// Another app may have the same name as the app that is added, so the apps that are listed now
	// are not taken to be the added app.
	m_appIdsBeforeConfirm = listedAppIds();
	m_confirmedSessionId = m_state.sessionId;
	update();
	writeControl(QStringLiteral("confirm"));
}

void BaseExtensionManager::cancel()
{
	writeControl(QStringLiteral("cancel"));
}

void BaseExtensionManager::dismiss()
{
	// Otherwise the retry timer would dismiss another GUI's session.
	if (!m_state.isOwnSession) {
		return;
	}
	m_handledSessionId = m_state.sessionId;
	m_dismissedSessionId = m_state.sessionId;
	update();
	writeControl(QStringLiteral("dismiss"));
}

void BaseExtensionManager::watchRemoval(const QString &appId, const QString &appTitle)
{
	for (QPair<QString, QString> &app : m_removingApps) {
		if (app.first == appId) {
			app.second = appTitle;
			return;
		}
	}
	m_removingApps.append({ appId, appTitle });
}

bool BaseExtensionManager::isPartnerPackFile(const QVariant &filename) const
{
	return text(filename).toLower().endsWith(QLatin1String(".gx-partner-pack"));
}

QString BaseExtensionManager::fileTypes(bool forUpdate) const
{
	return forUpdate || m_state.partnerPackInstalled ? QStringLiteral(".gx-app") : QStringLiteral(".gx-app,.gx-partner-pack");
}

bool BaseExtensionManager::isVictronCompany(const QVariant &company) const
{
	return text(company).trimmed().toLower() == QLatin1String("victron energy");
}

bool BaseExtensionManager::versionAtLeast(const QVariant &version, const QVariant &minimum) const
{
	const std::optional<QList<double>> versionNumbers = ::versionNumbers(version);
	const std::optional<QList<double>> minimumNumbers = ::versionNumbers(minimum);
	if (!versionNumbers || !minimumNumbers) {
		return true;
	}
	for (qsizetype i = 0; i < std::max(versionNumbers->size(), minimumNumbers->size()); ++i) {
		const double a = versionNumbers->value(i, 0);
		const double b = minimumNumbers->value(i, 0);
		if (a != b) {
			return a > b;
		}
	}
	return true;
}

QString BaseExtensionManager::displayVersion(const QVariant &version) const
{
	const QString versionText = text(version);
	return versionText.startsWith(QLatin1Char('v')) || versionText.startsWith(QLatin1Char('V'))
			? versionText.mid(1) : versionText;
}

QString BaseExtensionManager::formatSize(double bytes) const
{
	if (bytes < 1000) {
		return QString::number(bytes) + QStringLiteral(" B");
	}
	static const QString units[] = { QStringLiteral("kB"), QStringLiteral("MB"), QStringLiteral("GB") };
	double size = bytes / 1000;
	int unit = 0;
	// A size that rounds to 1000 is shown in the next unit, as "1.0 MB" rather than "1000.0 kB".
	while (unit < 2 && QString::number(size, 'f', 1).toDouble() >= 1000) {
		size /= 1000;
		++unit;
	}
	return QString::number(size, 'f', 1) + QLatin1Char(' ') + units[unit];
}

QVariant BaseExtensionManager::parseReview(const QVariant &json) const
{
	return orNull(reviewFromJson(text(json)));
}

QString BaseExtensionManager::websiteUrl(const QVariant &website) const
{
	static const QRegularExpression httpScheme(QStringLiteral("^[hH][tT][tT][pP][sS]?://"));
	// A colon followed by a digit is a port, not a scheme.
	static const QRegularExpression otherScheme(QStringLiteral("^[a-zA-Z][a-zA-Z0-9+.-]*:(?!\\d)"));
	// BackendConnection.openUrl() puts the address in a script, so quotes, backslashes, angle
	// brackets and white space are not allowed.
	static const QRegularExpression allowed(QStringLiteral("^[^\\s\\x{feff}\"'\\\\<>]+$"),
			QRegularExpression::UseUnicodePropertiesOption);
	const QString site = text(website).trimmed();
	const bool http = httpScheme.match(site).hasMatch();
	if (site.isEmpty() || (site.contains(QLatin1Char('@')) && !http)) {
		return QString();
	}
	const QString url = http ? site
			: otherScheme.match(site).hasMatch() ? QString()
			: QStringLiteral("https://") + site;
	return allowed.match(url).hasMatch() ? url : QString();
}

QVariant BaseExtensionManager::orNull(const QVariant &value)
{
	return value.isValid() ? value : QVariant::fromValue(nullptr);
}

QVariant BaseExtensionManager::value(Item item)
{
	return m_items[item].getValue();
}

BaseExtensionManager::State BaseExtensionManager::computeState()
{
	State s;
	const QVariant mode = value(Mode);
	s.mode = mode.isValid() ? mode.toInt() : 0;
	s.running = s.mode != 0;
	s.partnerPackInstalled = m_partnerPackModel->rowCount() > 0;
	s.enabledAppCount = m_enabledAppCount;
	s.firmwareVersion = text(value(FirmwareVersion));

	s.sessionId = text(value(SessionId));
	s.action = text(value(SessionAction));
	s.isAppSession = s.action == QLatin1String("app-install") || s.action == QLatin1String("app-update");
	s.isUpdate = s.action == QLatin1String("app-update");
	s.sessionState = intOr(value(SessionState), Enums::FileExchange_State_Idle);
	s.sessionActive = s.sessionState != Enums::FileExchange_State_Idle;
	s.sessionEnded = s.sessionState == Enums::FileExchange_State_Complete
			|| s.sessionState == Enums::FileExchange_State_Failed
			|| s.sessionState == Enums::FileExchange_State_Cancelled;
	const QString reviewText = text(value(SessionReview));
	if (reviewText != m_reviewText) {
		m_reviewText = reviewText;
		m_reviewValue = reviewFromJson(reviewText);
	}
	s.review = m_reviewValue;
	s.errorCode = intOr(value(SessionErrorCode), 0);
	s.error = text(value(SessionError));
	const QVariant canConfirm = value(SessionCanConfirm);
	s.canConfirm = equalsNumber(canConfirm, 1);
	s.notEnoughStorage = s.sessionState == Enums::FileExchange_State_Review
			&& equalsNumber(canConfirm, 0) && m_confirmedSessionId != s.sessionId;
	s.canCancel = equalsNumber(value(SessionCanCancel), 1);
	s.transferReady = equalsNumber(value(TransferReady), 1);
	s.capabilityRef = text(value(TransferCapabilityRef));
	s.filename = text(value(TransferFilename));
	const QVariant fileSize = value(TransferFileSize);
	s.fileSize = fileSize.isValid() ? fileSize.toDouble() : -1;
	s.bytesTransferred = doubleOr(value(TransferBytesTransferred), 0);

	s.installAvailable = equalsNumber(value(InstallAvailable), 1);
	s.installUnavailableReason = intOr(value(InstallUnavailableReason), 0);
	s.installMaxTransferSize = doubleOr(value(InstallMaxTransferSize), 0);
	s.updateAvailable = equalsNumber(value(UpdateAvailable), 1);
	s.updateUnavailableReason = intOr(value(UpdateUnavailableReason), 0);
	s.updateMaxTransferSize = doubleOr(value(UpdateMaxTransferSize), 0);

	s.requestPending = m_requestPending;
	s.ownSessionId = m_ownSessionId;
	s.isOwnSession = !s.sessionId.isEmpty() && s.sessionId == m_ownSessionId;
	s.ownSessionStarting = m_requestPending || m_awaitingOwnSession;
	s.sessionReview = s.review.isValid() ? s.review
			: !m_savedReviewId.isEmpty() && m_savedReviewId == s.sessionId ? m_savedReview
			: QVariant();

	s.canStartInstall = s.mode == Enums::ExtensionManager_Mode_Normal
			&& s.installAvailable && !s.sessionActive && !s.ownSessionStarting;
	s.canStartUpdate = s.mode == Enums::ExtensionManager_Mode_Normal
			&& s.updateAvailable && !s.sessionActive && !s.ownSessionStarting;
	s.canRemoveApp = s.running && s.mode != Enums::ExtensionManager_Mode_Locked
			&& !s.sessionActive && !s.ownSessionStarting;

	const QString networkServicesText = text(value(NetworkServices));
	if (networkServicesText != m_networkServicesText) {
		m_networkServicesText = networkServicesText;
		m_networkServicesAddress = addressFromNetworkServices(networkServicesText);
	}
	s.gxAddress = m_networkServicesAddress;
	if (!s.gxAddress.isEmpty() && !s.capabilityRef.isEmpty()) {
		const bool secured = equalsNumber(value(SecurityProfile), Enums::Security_Profile_Secured);
		s.uploadUrl = QStringLiteral("%1://%2/exchange/%3").arg(
				secured ? QStringLiteral("https") : QStringLiteral("http"),
				s.gxAddress,
				QString::fromLatin1(QUrl::toPercentEncoding(s.capabilityRef, "!*'()")));
	}

	s.keepingAlive = s.isOwnSession
			&& (s.sessionState == Enums::FileExchange_State_Waiting
				|| s.sessionState == Enums::FileExchange_State_Validating
				|| s.sessionState == Enums::FileExchange_State_Review);
	s.retryingDismiss = s.sessionEnded && m_dismissedSessionId == s.sessionId;
	return s;
}

template<typename T>
bool BaseExtensionManager::notify(T State::*field, void (BaseExtensionManager::*signal)())
{
	if (m_notified.*field == m_state.*field) {
		return false;
	}
	m_notified.*field = m_state.*field;
	Q_EMIT (this->*signal)();
	return true;
}

// Called whenever a value that the properties depend on has changed. A handler of a change signal
// may change a value again, and so call this again before the other changes have been notified.
// m_notified ensures that each change is still notified, and handled below, once.
void BaseExtensionManager::update()
{
	m_state = computeState();

	notify(&State::mode, &BaseExtensionManager::modeChanged);
	notify(&State::running, &BaseExtensionManager::runningChanged);
	notify(&State::partnerPackInstalled, &BaseExtensionManager::partnerPackInstalledChanged);
	notify(&State::enabledAppCount, &BaseExtensionManager::enabledAppCountChanged);
	notify(&State::firmwareVersion, &BaseExtensionManager::firmwareVersionChanged);
	const bool sessionIdChanged = notify(&State::sessionId, &BaseExtensionManager::sessionIdChanged);
	notify(&State::action, &BaseExtensionManager::actionChanged);
	const bool isAppSessionChanged = notify(&State::isAppSession, &BaseExtensionManager::isAppSessionChanged);
	notify(&State::isUpdate, &BaseExtensionManager::isUpdateChanged);
	const bool sessionStateChanged = notify(&State::sessionState, &BaseExtensionManager::sessionStateChanged);
	const bool sessionActiveChanged = notify(&State::sessionActive, &BaseExtensionManager::sessionActiveChanged);
	notify(&State::sessionEnded, &BaseExtensionManager::sessionEndedChanged);
	const bool reviewChanged = notify(&State::review, &BaseExtensionManager::reviewChanged);
	notify(&State::errorCode, &BaseExtensionManager::errorCodeChanged);
	notify(&State::error, &BaseExtensionManager::errorChanged);
	notify(&State::canConfirm, &BaseExtensionManager::canConfirmChanged);
	notify(&State::notEnoughStorage, &BaseExtensionManager::notEnoughStorageChanged);
	notify(&State::canCancel, &BaseExtensionManager::canCancelChanged);
	const bool transferReadyChanged = notify(&State::transferReady, &BaseExtensionManager::transferReadyChanged);
	const bool capabilityRefChanged = notify(&State::capabilityRef, &BaseExtensionManager::capabilityRefChanged);
	notify(&State::filename, &BaseExtensionManager::filenameChanged);
	notify(&State::fileSize, &BaseExtensionManager::fileSizeChanged);
	notify(&State::bytesTransferred, &BaseExtensionManager::bytesTransferredChanged);
	notify(&State::installAvailable, &BaseExtensionManager::installAvailableChanged);
	notify(&State::installUnavailableReason, &BaseExtensionManager::installUnavailableReasonChanged);
	notify(&State::installMaxTransferSize, &BaseExtensionManager::installMaxTransferSizeChanged);
	notify(&State::updateAvailable, &BaseExtensionManager::updateAvailableChanged);
	notify(&State::updateUnavailableReason, &BaseExtensionManager::updateUnavailableReasonChanged);
	notify(&State::updateMaxTransferSize, &BaseExtensionManager::updateMaxTransferSizeChanged);
	notify(&State::requestPending, &BaseExtensionManager::requestPendingChanged);
	notify(&State::ownSessionId, &BaseExtensionManager::ownSessionIdChanged);
	const bool isOwnSessionChanged = notify(&State::isOwnSession, &BaseExtensionManager::isOwnSessionChanged);
	const bool ownSessionStartingChanged = notify(&State::ownSessionStarting, &BaseExtensionManager::ownSessionStartingChanged);
	notify(&State::sessionReview, &BaseExtensionManager::sessionReviewChanged);
	notify(&State::canStartInstall, &BaseExtensionManager::canStartInstallChanged);
	notify(&State::canStartUpdate, &BaseExtensionManager::canStartUpdateChanged);
	notify(&State::canRemoveApp, &BaseExtensionManager::canRemoveAppChanged);
	notify(&State::uploadUrl, &BaseExtensionManager::uploadUrlChanged);
	notify(&State::gxAddress, &BaseExtensionManager::gxAddressChanged);
	const bool keepingAliveChanged = m_notified.keepingAlive != m_state.keepingAlive;
	m_notified.keepingAlive = m_state.keepingAlive;
	m_notified.retryingDismiss = m_state.retryingDismiss;

	if (sessionIdChanged || sessionStateChanged || sessionActiveChanged || isAppSessionChanged) {
		sessionChanged();
	} else if (reviewChanged) {
		saveReview();
	}
	if (m_state.keepingAlive && (keepingAliveChanged || sessionStateChanged)) {
		sendKeepAlive();
	}
	if (isOwnSessionChanged) {
		schedule(HandleOwnSessionEnd | FollowUpload);
	}
	if (ownSessionStartingChanged || transferReadyChanged || capabilityRefChanged) {
		schedule(FollowUpload);
	}

	if (m_state.keepingAlive != m_keepAliveTimer.isActive()) {
		if (m_state.keepingAlive) {
			m_keepAliveTimer.start();
		} else {
			m_keepAliveTimer.stop();
		}
	}
	if (m_state.retryingDismiss != m_dismissRetryTimer.isActive()) {
		if (m_state.retryingDismiss) {
			m_dismissRetryTimer.start();
		} else {
			m_dismissRetryTimer.stop();
		}
	}
}

void BaseExtensionManager::schedule(int calls)
{
	const bool posted = m_deferredCalls != 0;
	m_deferredCalls |= calls;
	if (!posted) {
		QMetaObject::invokeMethod(this, &BaseExtensionManager::runDeferredCalls, Qt::QueuedConnection);
	}
}

void BaseExtensionManager::runDeferredCalls()
{
	const int calls = m_deferredCalls;
	m_deferredCalls = 0;
	if (calls & HandleOwnSessionEnd) {
		handleOwnSessionEnd();
	}
	if (calls & FollowUpload) {
		followUpload();
	}
	if (calls & DismissUnusedSession) {
		dismissUnusedSession();
	}
	if (calls & EmitAppAdded) {
		emitAppAdded();
	}
	if (calls & UpdateEnabledAppCount) {
		updateEnabledAppCount();
	}
	if (calls & CheckRemovedApps) {
		checkRemovedApps();
	}
}

QString BaseExtensionManager::newRequestId() const
{
	return QStringLiteral("gui-v2-%1-%2").arg(
			QString::number(QDateTime::currentMSecsSinceEpoch(), 36),
			QString::number(QRandomGenerator::global()->bounded(0x7fffffff), 36));
}

void BaseExtensionManager::writeJson(Item item, const QJsonObject &object)
{
	m_items[item].setValue(QString::fromUtf8(QJsonDocument(object).toJson(QJsonDocument::Compact)));
}

void BaseExtensionManager::startRequest()
{
	if (m_sessionAppId.isEmpty()) {
		startInstall();
	} else {
		startUpdate(m_sessionAppId);
	}
}

void BaseExtensionManager::writeRequest(const QString &action, const QJsonObject &parameters)
{
	const QString requestId = newRequestId();
	m_requestIds.append(requestId);
	m_lastRequestId = requestId;
	m_requestPending = true;
	m_requestTimeout.start();
	update();
	writeJson(Request, QJsonObject {
		{ QStringLiteral("requestId"), requestId },
		{ QStringLiteral("action"), action },
		{ QStringLiteral("parameters"), parameters },
	});
}

void BaseExtensionManager::writeControl(const QString &command)
{
	if (!m_state.isOwnSession) {
		return;
	}
	const QString requestId = newRequestId();
	m_pendingControlId = requestId;
	writeJson(ControlRequest, QJsonObject {
		{ QStringLiteral("requestId"), requestId },
		{ QStringLiteral("sessionId"), m_state.sessionId },
		{ QStringLiteral("command"), command },
	});
}

// The user did not ask to cancel, so a refusal is not shown.
void BaseExtensionManager::cancelUnusedSession(const QString &id)
{
	if (id.isEmpty()) {
		return;
	}
	m_unusedSessionId = id;
	// venus-extension-manager may have ended the session already, such as when it was not kept
	// alive.
	if (m_state.sessionId == id && m_state.sessionEnded) {
		dismissUnusedSession();
		return;
	}
	qCWarning(venusGui).noquote() << "ExtensionManager: cancelling session" << id << "as its file is no longer chosen";
	writeJson(ControlRequest, QJsonObject {
		{ QStringLiteral("requestId"), newRequestId() },
		{ QStringLiteral("sessionId"), id },
		{ QStringLiteral("command"), QStringLiteral("cancel") },
	});
}

// The session is not this GUI's own, so handleOwnSessionEnd() does not dismiss it. The user did
// not ask to dismiss it, so a refusal is not shown.
void BaseExtensionManager::dismissUnusedSession()
{
	if (m_unusedSessionId.isEmpty() || m_state.sessionId != m_unusedSessionId || !m_state.sessionEnded) {
		return;
	}
	const QString id = m_unusedSessionId;
	m_dismissedSessionId = id;
	m_unusedSessionId.clear();
	update();
	writeJson(ControlRequest, QJsonObject {
		{ QStringLiteral("requestId"), newRequestId() },
		{ QStringLiteral("sessionId"), id },
		{ QStringLiteral("command"), QStringLiteral("dismiss") },
	});
}

// The user did not ask to dismiss the session again, so a refusal is not shown.
void BaseExtensionManager::retryDismiss()
{
	qCWarning(venusGui).noquote() << "ExtensionManager: dismissing session" << m_state.sessionId << "again";
	writeJson(ControlRequest, QJsonObject {
		{ QStringLiteral("requestId"), newRequestId() },
		{ QStringLiteral("sessionId"), m_state.sessionId },
		{ QStringLiteral("command"), QStringLiteral("dismiss") },
	});
}

std::optional<QJsonObject> BaseExtensionManager::replyTo(const QStringList &requestIds, Item replyItem)
{
	const QString json = text(value(replyItem));
	if (json.isEmpty()) {
		return std::nullopt;
	}
	const QJsonDocument document = QJsonDocument::fromJson(json.toUtf8());
	const QJsonValue requestId = document.object().value(QLatin1String("requestId"));
	if (!document.isObject() || !requestId.isString() || requestId.toString().isEmpty()
			|| !requestIds.contains(requestId.toString())) {
		return std::nullopt;
	}
	return document.object();
}

// A reply is taken only once, as its request is then no longer in m_requestIds.
void BaseExtensionManager::takeRequestReply()
{
	const std::optional<QJsonObject> reply = replyTo(m_requestIds, RequestReply);
	if (!reply) {
		return;
	}
	const QString requestId = reply->value(QLatin1String("requestId")).toString();
	const qsizetype index = m_requestIds.indexOf(requestId);
	if (index == m_requestIds.size() - 1) {
		m_requestPending = false;
		m_requestTimeout.stop();
	}
	if (isSuccess(*reply)) {
		// Older requests are dropped, so that a late reply to one of them does not replace the
		// session that this request started.
		m_requestIds = m_requestIds.mid(index + 1);
		// In a browser, if this request's file has been dropped or replaced by a newer request's
		// file, nothing would be uploaded to the session that this request started.
		if (m_uploader->supported() && (requestId != m_lastRequestId || m_uploader->fileName().isEmpty())) {
			update();
			cancelUnusedSession(jsonText(*reply, QStringLiteral("sessionId")));
			return;
		}
		m_ownSessionId = jsonText(*reply, QStringLiteral("sessionId"));
		// The session may have been published before the reply.
		m_awaitingOwnSession = !m_ownSessionId.isEmpty() && m_ownSessionId != m_activeSessionId;
		if (m_awaitingOwnSession) {
			m_ownSessionTimeout.start();
		}
	} else {
		m_requestIds.removeAll(requestId);
		// A newer request has been written since, so the refusal of this one is only logged.
		if (requestId != m_lastRequestId) {
			qCWarning(venusGui).noquote() << "ExtensionManager: earlier request refused:"
					<< jsonInt(*reply, QStringLiteral("errorCode")) << jsonText(*reply, QStringLiteral("error"));
			update();
			return;
		}
		if (!m_uploader->uploading()) {
			m_uploader->clear();
		}
	}
	update();
	handleReply(*reply);
}

void BaseExtensionManager::takeControlReply()
{
	if (m_pendingControlId.isEmpty()) {
		return;
	}
	const std::optional<QJsonObject> reply = replyTo({ m_pendingControlId }, ControlReply);
	if (reply) {
		m_pendingControlId.clear();
		handleReply(*reply);
	}
}

void BaseExtensionManager::handleReply(const QJsonObject &reply)
{
	if (isSuccess(reply)) {
		return;
	}
	const int code = jsonInt(reply, QStringLiteral("errorCode"));
	const QString error = jsonText(reply, QStringLiteral("error"));
	qCWarning(venusGui).noquote() << "ExtensionManager: request refused:" << code << error;
	Q_EMIT requestRefused(code, error);
}

void BaseExtensionManager::sessionChanged()
{
	if (m_state.sessionActive && m_state.isAppSession && !m_state.sessionId.isEmpty()) {
		m_activeSessionId = m_state.sessionId;
		if (m_state.sessionId == m_ownSessionId) {
			m_awaitingOwnSession = false;
		}
	}
	saveReview();
	update();
	schedule(HandleOwnSessionEnd | FollowUpload | DismissUnusedSession);
}

// Keeps the review, as venus-extension-manager may clear it after the review step.
void BaseExtensionManager::saveReview()
{
	if (m_state.sessionState == Enums::FileExchange_State_Review && m_state.review.isValid()
			&& !m_state.sessionId.isEmpty()) {
		m_savedReview = m_state.review;
		m_savedReviewId = m_state.sessionId;
	}
}

// Dismisses this GUI's own session when it has ended, and reports the result.
void BaseExtensionManager::handleOwnSessionEnd()
{
	if (!m_state.isOwnSession || !m_state.sessionEnded || m_handledSessionId == m_state.sessionId) {
		return;
	}
	const int state = m_state.sessionState;
	// The Apps page shows why the session failed, in a dialog that dismisses the session when the
	// user closes it.
	if (state == Enums::FileExchange_State_Failed && m_sessionPage) {
		return;
	}
	const QString sessionId = m_state.sessionId;
	const bool isUpdate = m_state.isUpdate;
	const QString filename = m_state.filename;
	const QString appName = m_state.sessionReview.toMap().value(QStringLiteral("appName")).toString();
	m_handledSessionId = sessionId;
	if (state != Enums::FileExchange_State_Cancelled) {
		Q_EMIT ownSessionResult(state == Enums::FileExchange_State_Failed, isUpdate, appName,
				m_state.errorCode, filename);
	}
	if (state == Enums::FileExchange_State_Complete && !isUpdate && !isPartnerPackFile(filename)
			&& !appName.isEmpty()) {
		m_addedAppName = appName;
		m_addedAppTimeout.start();
		emitAppAdded();
	}
	m_dismissedSessionId = sessionId;
	update();
	writeControl(QStringLiteral("dismiss"));
}

// Sends the chosen file once this GUI's own session waits for it.
void BaseExtensionManager::followUpload()
{
	if (!m_uploader->supported()) {
		return;
	}
	if (m_state.isOwnSession && m_state.isAppSession && m_state.sessionActive) {
		// The mock backend has no file exchange to send the file to, and simulates the transfer.
		if (BackendConnection::create()->type() != BackendConnection::MockSource
				&& !m_uploader->fileName().isEmpty() && !m_uploader->uploading() && m_state.transferReady
				&& m_state.sessionState == Enums::FileExchange_State_Waiting && !m_state.capabilityRef.isEmpty()) {
			const BackendConnection *backend = BackendConnection::create();
			m_uploader->upload(m_state.capabilityRef, backend->isVrm() ? backend->gxRelayUrl() : QString());
		}
	} else if (!m_uploader->uploading() && !m_state.ownSessionStarting && m_requestIds.isEmpty()) {
		// The file is kept while this GUI's own session starts, as the session may look idle until
		// its id, action and state have all been published. It is also kept while a start request
		// has no reply, as venus-extension-manager may still have started a session for it.
		m_uploader->clear();
	}
}

void BaseExtensionManager::emitAppAdded()
{
	if (m_addedAppName.isEmpty()) {
		return;
	}
	const QString appId = addedAppId(m_addedAppName);
	if (!appId.isEmpty()) {
		m_addedAppName.clear();
		m_addedAppTimeout.stop();
		Q_EMIT appAdded(appId);
	}
}

// Reports the apps that the user removed, and that are no longer listed.
void BaseExtensionManager::checkRemovedApps()
{
	// When venus-extension-manager stops, its apps are no longer listed, but they were not removed.
	if (!m_state.running) {
		return;
	}
	const QStringList listed = listedAppIds();
	QStringList removed;
	for (auto it = m_removingApps.begin(); it != m_removingApps.end();) {
		if (listed.contains(it->first)) {
			++it;
		} else {
			removed.append(it->second);
			it = m_removingApps.erase(it);
		}
	}
	for (const QString &title : std::as_const(removed)) {
		Q_EMIT appRemoved(title);
	}
}

void BaseExtensionManager::updateEnabledAppCount()
{
	QHash<QString, VeQuickItem *> enableItems;
	int count = 0;
	for (const ListedApp &app : listedApps()) {
		VeQuickItem *item = m_enableItems.take(app.uid);
		if (!item) {
			item = new VeQuickItem;
			item->setParent(this);
			item->setUid(app.uid + QStringLiteral("/Enable"));
			connect(item, &VeQuickItem::valueChanged, this, [this]() {
				schedule(UpdateEnabledAppCount);
			});
		}
		enableItems.insert(app.uid, item);
		if (equalsNumber(item->getValue(), 1)) {
			++count;
		}
	}
	qDeleteAll(m_enableItems);
	m_enableItems = enableItems;
	if (m_enabledAppCount != count) {
		m_enabledAppCount = count;
		update();
	}
}

// The count makes each value differ from the last, as a value that a path already has is not sent
// again.
void BaseExtensionManager::sendKeepAlive()
{
	writeJson(KeepAlive, QJsonObject {
		{ QStringLiteral("sessionId"), m_state.sessionId },
		{ QStringLiteral("count"), ++m_keepAliveCount },
	});
}

void BaseExtensionManager::ownSessionTimedOut()
{
	if (!m_awaitingOwnSession) {
		return;
	}
	m_awaitingOwnSession = false;
	update();
	// In a browser, the chosen file is then dropped (see followUpload()), so a session that
	// venus-extension-manager publishes later would wait for a file that is never sent.
	if (m_uploader->supported()) {
		const QString id = m_ownSessionId;
		m_ownSessionId.clear();
		update();
		cancelUnusedSession(id);
	}
}

void BaseExtensionManager::fileChosen()
{
	const bool forUpdate = !m_sessionAppId.isEmpty();
	const qreal maxSize = forUpdate ? m_state.updateMaxTransferSize : m_state.installMaxTransferSize;
	if (maxSize > 0 && m_uploader->fileSize() > maxSize) {
		Q_EMIT fileTooLarge(forUpdate);
		m_uploader->clear();
		return;
	}
	startRequest();
}

void BaseExtensionManager::uploadFailed(int status, const QString &message)
{
	m_uploader->clear();
	// The message comes from the GX device or the browser, and is not one of gui-v2's translated
	// texts, so it is only logged.
	if (status != 0 || !message.isEmpty()) {
		qCWarning(venusGui).noquote() << "ExtensionManager: the file could not be sent:" << status << message;
	}
	// If the session has ended, such as when the user cancelled it, there is nothing to say.
	if (m_state.isOwnSession
			&& (m_state.sessionState == Enums::FileExchange_State_Waiting
				|| m_state.sessionState == Enums::FileExchange_State_Receiving)) {
		Q_EMIT fileNotSent(status);
		cancel();
	}
}

QList<BaseExtensionManager::ListedApp> BaseExtensionManager::listedApps() const
{
	QList<ListedApp> apps;
	for (int row = 0; row < m_appsModel->rowCount(); ++row) {
		VeQItem *item = m_appsModel->data(m_appsModel->index(row, 0), VeQItemTableModel::ItemRole).value<VeQItem *>();
		VeQItem *app = item ? item->itemParent() : nullptr;
		if (app) {
			apps.append({ app->uniqueId(), app->id(), text(item->getValue()) });
		}
	}
	return apps;
}

QStringList BaseExtensionManager::listedAppIds() const
{
	QStringList appIds;
	for (const ListedApp &app : listedApps()) {
		appIds.append(app.appId);
	}
	return appIds;
}

QString BaseExtensionManager::addedAppId(const QString &appName) const
{
	for (const ListedApp &app : listedApps()) {
		if (app.appName == appName && !m_appIdsBeforeConfirm.contains(app.appId)) {
			return app.appId;
		}
	}
	return QString();
}
