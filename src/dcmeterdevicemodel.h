/*
** Copyright (C) 2025 Victron Energy B.V.
** See LICENSE.txt for license information.
*/

#ifndef VICTRON_GUIV2_DCMETERDEVICEMODEL_H
#define VICTRON_GUIV2_DCMETERDEVICEMODEL_H

#include <QtGlobal>
#include <QPointer>
#include <QHash>
#include <QAbstractListModel>
#include <QQmlParserStatus>

#include <veutil/qt/ve_qitem.hpp>

#include "device.h"

class QTimerEvent;

namespace Victron {
namespace VenusOS {

/*
	A model of DC meter devices.

	Set serviceTypes to the required DC meter types, such as "alternator" or "dcgenset".
	The meterTypeFilter can also be set to additionally restrict the model to devices of that type,
	and excludedMeterTypes to exclude devices of those types. When either is set, devices are
	added or removed if their meter type changes, e.g. when the /Settings/MonitorMode of a dcsource
	service is received or changed.

	For "charger" services, which do not publish /Dc/0/Power, totalPower uses voltage * current.

	Note this model is not sorted.
*/
class DcMeterDeviceModel : public QAbstractListModel, public QQmlParserStatus
{
	Q_OBJECT
	QML_ELEMENT
	Q_INTERFACES(QQmlParserStatus)
	Q_PROPERTY(int count READ count NOTIFY countChanged FINAL)
	Q_PROPERTY(Device *firstObject READ firstObject NOTIFY firstObjectChanged FINAL)
	Q_PROPERTY(int firstMeterType READ firstMeterType NOTIFY firstMeterTypeChanged FINAL)
	Q_PROPERTY(QStringList serviceTypes READ serviceTypes WRITE setServiceTypes NOTIFY serviceTypesChanged FINAL)
	Q_PROPERTY(int meterTypeFilter READ meterTypeFilter WRITE setMeterTypeFilter NOTIFY meterTypeFilterChanged FINAL)
	Q_PROPERTY(QList<int> excludedMeterTypes READ excludedMeterTypes WRITE setExcludedMeterTypes NOTIFY excludedMeterTypesChanged FINAL)
	Q_PROPERTY(int meterTypeCount READ meterTypeCount NOTIFY meterTypeCountChanged FINAL)
	Q_PROPERTY(int commonMeterType READ commonMeterType NOTIFY commonMeterTypeChanged FINAL)
	Q_PROPERTY(qreal totalPower READ totalPower NOTIFY totalPowerChanged FINAL)
	Q_PROPERTY(qreal totalCurrent READ totalCurrent NOTIFY totalCurrentChanged FINAL)
public:
	enum Role {
		DeviceRole = Qt::UserRole,
		MeterTypeRole
	};
	Q_ENUM(Role)

	explicit DcMeterDeviceModel(QObject *parent = nullptr);
	~DcMeterDeviceModel();

	int count() const;
	Device *firstObject() const;
	int firstMeterType() const;

	qreal totalPower() const;
	qreal totalCurrent() const;
	int meterTypeCount() const; // the number of different meter types in the model
	int commonMeterType() const; // if all devices have the same meter type, this is the type, otherwise -1

	QStringList serviceTypes() const;
	void setServiceTypes(const QStringList &serviceTypes);

	int meterTypeFilter() const;
	void setMeterTypeFilter(int meterTypeFilter);

	QList<int> excludedMeterTypes() const;
	void setExcludedMeterTypes(const QList<int> &excludedMeterTypes);

	QVariant data(const QModelIndex& index, int role) const override;
	int rowCount(const QModelIndex &parent) const override;

	void classBegin() override;
	void componentComplete() override;

	Q_INVOKABLE Device *deviceAt(int index) const; // Note: object has CppOwnership.
	Q_INVOKABLE int meterTypeAt(int index);

Q_SIGNALS:
	void countChanged();
	void firstObjectChanged();
	void serviceTypesChanged();
	void totalPowerChanged();
	void totalCurrentChanged();
	void firstMeterTypeChanged();
	void meterTypeFilterChanged();
	void excludedMeterTypesChanged();
	void meterTypeCountChanged();
	void commonMeterTypeChanged();

protected:
	QHash<int, QByteArray> roleNames() const override;
	void timerEvent(QTimerEvent *event) override;

private:
	struct DcMeter {
		void disconnect(DcMeterDeviceModel *model);

		int type = -1;
		QPointer<VeQItem> powerItem;
		QPointer<VeQItem> currentItem;
		QPointer<VeQItem> voltageItem;
		QPointer<VeQItem> monitorModeItem;
		QPointer<Device> device;
	};

	bool hasMeterTypeFilters() const;
	bool includeServiceType(Device *device) const;
	bool includeDevice(Device *device);
	void watchMonitorMode(Device *device);
	void unwatchMonitorModes();
	void scheduleResetMeters();
	int indexOf(const QString &serviceUid) const;
	void resetMeters();
	void clearMeters();
	void addMatchingMeters();
	void sourceDeviceAdded(const QModelIndex &parent, int first, int last);
	void sourceDeviceAboutToBeRemoved(const QModelIndex &parent, int first, int last);
	void addMeterDevice(Device *device);
	void monitorModeChanged();
	void scheduleUpdateTotals();
	void updateTotals();
	void updateFirstMeter();
	void updateMeterTypeCount();
	void updateCommonMeterType();

	QVector<DcMeter> m_meters;
	QHash<QString, QPointer<VeQItem>> m_monitorModeWatches; // service uid -> /Settings/MonitorMode
	QList<int> m_excludedMeterTypes;
	QStringList m_serviceTypes;
	QString m_firstUid;
	qreal m_totalPower = 0;
	qreal m_totalCurrent = 0;
	int m_timerId = 0;
	int m_firstMeterType = -1;
	int m_meterTypeFilter = -1;
	int m_meterTypeCount = 0;
	int m_commonMeterType = -1;
	bool m_completed = false;
	bool m_resetPending = false;
};

} /* VenusOS */
} /* Victron */

#endif // VICTRON_GUIV2_DCMETERDEVICEMODEL_H

