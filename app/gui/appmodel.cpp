#include "appmodel.h"
#include "fork/clienthardware.h" // [fork]
#include "fork/forkmultidisplay.h" // [fork]
#include "fork/streamprofiles.h" // [fork]

#include <utility>

AppModel::AppModel(QObject *parent)
    : QAbstractListModel(parent)
{
    connect(&m_BoxArtManager, &BoxArtManager::boxArtLoadComplete,
            this, &AppModel::handleBoxArtLoaded);
}

void AppModel::initialize(ComputerManager* computerManager, int computerIndex, bool showHiddenGames)
{
    m_ComputerManager = computerManager;
    connect(m_ComputerManager, &ComputerManager::computerStateChanged,
            this, &AppModel::handleComputerStateChanged);

    // [fork] No PC at this row (as for the screenshot harness's sample apps) leaves the model empty,
    // where upstream asserted
    if (computerIndex < 0 || computerIndex >= m_ComputerManager->getComputers().count()) {
        return;
    }
    m_Computer = m_ComputerManager->getComputers().at(computerIndex);
    // [fork] What ran on a PC that's away no longer does (currentGameId is stale once it's offline)
    m_ForkWasOffline = m_Computer->state != NvComputer::CS_ONLINE;
    m_CurrentGameId = m_ForkWasOffline ? 0 : m_Computer->currentGameId;
    m_ShowHiddenGames = showHiddenGames;

    // [fork] The multi-display app comes and goes with the Mac's displays
    connect(ClientHardware::get(), &ClientHardware::changed, this, [this]() {
        updateAppList(m_AllApps);
    });

    updateAppList(m_Computer->appList);
}

void AppModel::forkInitializeFor(ComputerManager* computerManager, const QString& uuid, bool showHiddenGames)
{
    int row = -1;
    const QVector<NvComputer*> computers = computerManager->getComputers();
    for (int i = 0; i < computers.count(); i++) {
        QReadLocker lock(&computers[i]->lock);
        if (computers[i]->uuid == uuid) {
            row = i;
            break;
        }
    }
    initialize(computerManager, row, showHiddenGames);
}

// [fork] ComputerManager::deleteHost() takes the PC out of the list, tells every model, then deletes it
// on a worker thread. A model that kept the pointer (a page under Settings, where the PC was removed,
// or one not destroyed yet) read freed memory on its next use: it lets go of it here instead.
void AppModel::forkForget()
{
    beginResetModel();
    m_Computer = nullptr;
    m_AllApps.clear();
    m_VisibleApps.clear();
    m_CurrentGameId = 0;
    m_ForkLost = true;
    endResetModel();
    emit computerLost();
}

void AppModel::forkKeepWhenOffline(bool keep)
{
    m_ForkKeepOffline = keep;
}

int AppModel::getRunningAppId()
{
    return m_CurrentGameId;
}

QString AppModel::getRunningAppName()
{
    if (m_CurrentGameId != 0) {
        for (int i = 0; i < m_AllApps.count(); i++) {
            if (m_AllApps[i].id == m_CurrentGameId) {
                return m_AllApps[i].name;
            }
        }
    }

    return nullptr;
}

Session* AppModel::createSessionForApp(int appIndex)
{
    if (m_Computer == nullptr || appIndex < 0 || appIndex >= m_VisibleApps.count()) { // [fork] was only asserted
        return nullptr;
    }
    NvApp app = m_VisibleApps.at(appIndex);

    return StreamProfiles::createSession(m_Computer, app); // [fork]
}

int AppModel::forkIndexOfApp(int appId)
{
    for (int i = 0; i < m_VisibleApps.count(); i++) {
        if (m_VisibleApps[i].id == appId) {
            return i;
        }
    }
    return -1;
}

void AppModel::forkSetNameFilter(const QString& text)
{
    QString filter = text.trimmed();
    if (filter == m_ForkNameFilter) {
        return;
    }

    m_ForkNameFilter = filter;
    updateAppList(m_AllApps);
}

QVariantMap AppModel::forkHostInfo()
{
    QVariantMap info;
    if (m_Computer == nullptr) {
        return info;
    }

    QReadLocker lock(&m_Computer->lock);

    info.insert(QStringLiteral("address"), m_Computer->activeAddress.isNull() ? QString() : m_Computer->activeAddress.address());
    info.insert(QStringLiteral("local"), !m_Computer->activeAddress.isNull() && m_Computer->activeAddress == m_Computer->localAddress);
    info.insert(QStringLiteral("remote"), !m_Computer->activeAddress.isNull() && m_Computer->activeAddress == m_Computer->remoteAddress);
    // As ComputerModel names it for the PC cards
    info.insert(QStringLiteral("software"), m_Computer->isApolloServerSoftware ? QStringLiteral("Apollo")
                                          : m_Computer->isNvidiaServerSoftware ? QStringLiteral("GeForce Experience")
                                          : QStringLiteral("Sunshine"));
    info.insert(QStringLiteral("uuid"), m_Computer->uuid);
    // [fork] An asleep PC's page: whether it answers now, and the address it had (activeAddress is
    // empty after a restart)
    info.insert(QStringLiteral("online"), m_Computer->state == NvComputer::CS_ONLINE);
    QString last;
    for (const NvAddress& a : { m_Computer->localAddress, m_Computer->manualAddress, m_Computer->remoteAddress, m_Computer->ipv6Address }) {
        if (!a.isNull()) {
            last = a.address();
            break;
        }
    }
    info.insert(QStringLiteral("lastAddress"), last);
    return info;
}

QVariantMap AppModel::forkRunningApp()
{
    QVariantMap info;
    if (m_Computer == nullptr || m_CurrentGameId == 0) {
        return info;
    }

    for (const NvApp& app : std::as_const(m_AllApps)) {
        if (app.id == m_CurrentGameId) {
            info.insert(QStringLiteral("id"), app.id);
            info.insert(QStringLiteral("name"), app.name);
            int row = forkIndexOfApp(app.id);
            if (row >= 0) {
                info.insert(QStringLiteral("boxart"), data(createIndex(row, 0), BoxArtRole));
            }
            break;
        }
    }
    return info;
}

int AppModel::getDirectLaunchAppIndex()
{
    for (int i = 0; i < m_VisibleApps.count(); i++) {
        if (m_VisibleApps[i].directLaunch) {
            return i;
        }
    }

    return -1;
}

int AppModel::rowCount(const QModelIndex &parent) const
{
    // For list models only the root node (an invalid parent) should return the list's size. For all
    // other (valid) parents, rowCount() should return 0 so that it does not become a tree model.
    if (parent.isValid())
        return 0;

    return m_VisibleApps.count();
}

QVariant AppModel::data(const QModelIndex &index, int role) const
{
    // [fork] No PC any more, or a row past the list: was only asserted
    if (!index.isValid() || m_Computer == nullptr || index.row() < 0 || index.row() >= m_VisibleApps.count())
        return QVariant();

    NvApp app = m_VisibleApps.at(index.row());

    switch (role)
    {
    case NameRole:
        return app.name;
    case RunningRole:
        // [fork] Nothing runs on a PC that's away
        return m_Computer->state == NvComputer::CS_ONLINE && m_Computer->currentGameId == app.id;
    case BoxArtRole:
        // [fork] A PC that's away has no art to fetch: the cached art, or the placeholder
        if (m_Computer->state != NvComputer::CS_ONLINE) {
            return const_cast<BoxArtManager&>(m_BoxArtManager).cachedBoxArt(m_Computer, app.id);
        }
        // FIXME: const-correctness
        return const_cast<BoxArtManager&>(m_BoxArtManager).loadBoxArt(m_Computer, app);
    case HiddenRole:
        return app.hidden;
    case AppIdRole:
        return app.id;
    case DirectLaunchRole:
        return app.directLaunch;
    case AppCollectorGameRole:
        return app.isAppCollectorGame;
    default:
        return QVariant();
    }
}

QHash<int, QByteArray> AppModel::roleNames() const
{
    QHash<int, QByteArray> names;

    names[NameRole] = "name";
    names[RunningRole] = "running";
    names[BoxArtRole] = "boxart";
    names[HiddenRole] = "hidden";
    names[AppIdRole] = "appid";
    names[DirectLaunchRole] = "directLaunch";
    names[AppCollectorGameRole] = "appCollectorGame";

    return names;
}

void AppModel::quitRunningApp()
{
    if (m_Computer == nullptr) { // [fork] the PC was removed
        return;
    }
    m_ComputerManager->quitRunningApp(m_Computer);
}

bool AppModel::isAppCurrentlyVisible(const NvApp& app)
{
    for (const NvApp& visibleApp : std::as_const(m_VisibleApps)) {
        if (app.id == visibleApp.id) {
            return true;
        }
    }

    return false;
}

QVector<NvApp> AppModel::getVisibleApps(const QVector<NvApp>& appList)
{
    QVector<NvApp> visibleApps;
    if (m_Computer == nullptr) { // [fork] the PC was removed (the display watcher still calls)
        return visibleApps;
    }

    for (const NvApp& app : appList) {
        // Don't immediately hide games that were previously visible. This
        // allows users to easily uncheck the "Hide App" checkbox if they
        // check it by mistake.
        // [fork] The multi-display app shows only when this Mac and the host can stream several
        // displays, or while it runs (so it can be quit)
        if (ForkMultiDisplay::isGroupApp(m_Computer, app) && app.id != m_CurrentGameId &&
                !ForkMultiDisplay::canStreamGroup(m_Computer)) {
            continue;
        }

        // [fork] The apps page's search (forkSetNameFilter()); the running app always stays
        if (!m_ForkNameFilter.isEmpty() && app.id != m_CurrentGameId &&
                !app.name.contains(m_ForkNameFilter, Qt::CaseInsensitive)) {
            continue;
        }

        if (m_ShowHiddenGames || !app.hidden || isAppCurrentlyVisible(app)) {
            visibleApps.append(app);
        }
    }

    return visibleApps;
}

void AppModel::updateAppList(QVector<NvApp> newList)
{
    m_AllApps = newList;

    QVector<NvApp> newVisibleList = getVisibleApps(newList);

    // Process removals and updates first
    for (int i = 0; i < m_VisibleApps.count(); i++) {
        const NvApp& existingApp = m_VisibleApps.at(i);

        bool found = false;
        for (const NvApp& newApp : std::as_const(newVisibleList)) {
            if (existingApp.id == newApp.id) {
                // If the data changed, update it in our list
                if (existingApp != newApp) {
                    m_VisibleApps.replace(i, newApp);
                    emit dataChanged(createIndex(i, 0), createIndex(i, 0));
                }

                found = true;
                break;
            }
        }

        if (!found) {
            beginRemoveRows(QModelIndex(), i, i);
            m_VisibleApps.removeAt(i);
            endRemoveRows();
            i--;
        }
    }

    // Process additions now
    for (const NvApp& newApp : std::as_const(newVisibleList)) {
        int insertionIndex = m_VisibleApps.size();
        bool found = false;

        for (int i = 0; i < m_VisibleApps.count(); i++) {
            const NvApp& existingApp = m_VisibleApps.at(i);

            if (existingApp.id == newApp.id) {
                found = true;
                break;
            }
            else if (existingApp.name.toLower() > newApp.name.toLower()) {
                insertionIndex = i;
                break;
            }
        }

        if (!found) {
            beginInsertRows(QModelIndex(), insertionIndex, insertionIndex);
            m_VisibleApps.insert(insertionIndex, newApp);
            endInsertRows();
        }
    }

    Q_ASSERT(newVisibleList == m_VisibleApps);
}

void AppModel::setAppHidden(int appIndex, bool hidden)
{
    if (m_Computer == nullptr || appIndex < 0 || appIndex >= m_VisibleApps.count()) { // [fork] was only asserted
        return;
    }
    int appId = m_VisibleApps.at(appIndex).id;

    {
        QWriteLocker lock(&m_Computer->lock);

        for (NvApp& app : m_Computer->appList) {
            if (app.id == appId) {
                app.hidden = hidden;
                break;
            }
        }
    }

    m_ComputerManager->clientSideAttributeUpdated(m_Computer);
}

void AppModel::setAppDirectLaunch(int appIndex, bool directLaunch)
{
    if (m_Computer == nullptr || appIndex < 0 || appIndex >= m_VisibleApps.count()) { // [fork] was only asserted
        return;
    }
    int appId = m_VisibleApps.at(appIndex).id;

    {
        QWriteLocker lock(&m_Computer->lock);

        for (NvApp& app : m_Computer->appList) {
            if (directLaunch) {
                // We must clear direct launch from all other apps
                // to set it on the new app.
                app.directLaunch = app.id == appId;
            }
            else if (app.id == appId) {
                // If we're clearing direct launch, we're done once we
                // find our matching app ID.
                app.directLaunch = false;
                break;
            }
        }
    }

    m_ComputerManager->clientSideAttributeUpdated(m_Computer);
}

void AppModel::handleComputerStateChanged(NvComputer* computer)
{
    // Ignore updates for computers that aren't ours
    if (m_Computer == nullptr || computer != m_Computer) { // [fork] or none any more
        return;
    }

    // [fork] Removed: deleteHost() took it out of the list before telling us, and deletes it next
    if (!m_ComputerManager->getComputers().contains(computer)) {
        forkForget();
        return;
    }

    // If the computer has gone offline or we've been unpaired,
    // signal the UI so we can go back to the PC view.
    // [fork] Unless the page stays for an asleep PC (forkKeepWhenOffline()): then only losing the pairing counts
    if (m_Computer->pairState == NvComputer::PS_NOT_PAIRED ||
            (m_Computer->state == NvComputer::CS_OFFLINE && !m_ForkKeepOffline)) {
        emit computerLost();
        return;
    }

    // [fork] Away and kept: the list stays as of the last visit, and what ran there no longer does
    if (m_ForkKeepOffline && m_Computer->state != NvComputer::CS_ONLINE) {
        if (m_CurrentGameId != 0) {
            const int was = forkIndexOfApp(m_CurrentGameId);
            m_CurrentGameId = 0;
            if (was >= 0) {
                emit dataChanged(createIndex(was, 0), createIndex(was, 0), QVector<int>() << RunningRole);
            }
        }
        m_ForkWasOffline = true;
        updateAppList(m_AllApps);
        return;
    }
    if (m_ForkKeepOffline && m_ForkWasOffline) {
        // Back: art that wasn't cached can be fetched now
        m_ForkWasOffline = false;
        if (!m_VisibleApps.isEmpty()) {
            emit dataChanged(createIndex(0, 0), createIndex(m_VisibleApps.count() - 1, 0),
                             QVector<int>() << BoxArtRole << RunningRole);
        }
    }

    // First, process additions/removals from the app list. This
    // is required because the new game may now be running, so
    // we can't check that first.
    if (computer->appList != m_AllApps) {
        updateAppList(computer->appList);
    }

    // Finally, process changes to the active app
    if (computer->currentGameId != m_CurrentGameId) {
        // First, invalidate the running state of newly running game
        for (int i = 0; i < m_VisibleApps.count(); i++) {
            if (m_VisibleApps[i].id == computer->currentGameId) {
                emit dataChanged(createIndex(i, 0),
                                 createIndex(i, 0),
                                 QVector<int>() << RunningRole);
                break;
            }
        }

        // Next, invalidate the running state of the old game (if it exists)
        if (m_CurrentGameId != 0) {
            for (int i = 0; i < m_VisibleApps.count(); i++) {
                if (m_VisibleApps[i].id == m_CurrentGameId) {
                    emit dataChanged(createIndex(i, 0),
                                     createIndex(i, 0),
                                     QVector<int>() << RunningRole);
                    break;
                }
            }
        }

        // Now update our internal state
        m_CurrentGameId = m_Computer->currentGameId;
    }

    // [fork] Whether the multi-display app shows depends on what runs and what the host offers
    updateAppList(m_AllApps);
}

void AppModel::handleBoxArtLoaded(NvComputer* computer, NvApp app, QUrl /* image */)
{
    // [fork] Art for a PC removed since it was asked for (was an assert)
    if (m_Computer == nullptr || computer != m_Computer) {
        return;
    }

    int index = m_VisibleApps.indexOf(app);

    // Make sure we're not delivering a callback to an app that's already been removed
    if (index >= 0) {
        // Let our view know the box art data has changed for this app
        emit dataChanged(createIndex(index, 0),
                         createIndex(index, 0),
                         QVector<int>() << BoxArtRole);
    }
    else {
        qWarning() << "App not found for box art callback:" << app.name;
    }
}
