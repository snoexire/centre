import CloudKit
import Foundation
import Observation

// How Split groups are kept in CloudKit. Each shared group is one record
// zone ("Group-<id>") in its host's private database, shared as a whole
// with a CKShare. Every change in the group's log is one record; the log
// only grows, and SplitLedger merges by ID, so a change arriving twice is
// harmless. Join codes live in the public database: record name = code,
// holding the share link.
nonisolated enum SplitCloud {
    static let containerID = "iCloud.com.nonauthors.centre"
    static let changeType = "SplitChange"
    static let joinCodeType = "JoinCode"
    // A new group's link for a friend on Centre, left in a group the two
    // of you are already in (the smallest one), so only its members see it.
    static let inviteType = "FriendInvite"

    static func inviteRecord(url: URL, groupID: UUID, to recipient: String, zoneID: CKRecordZone.ID) -> CKRecord {
        let record = CKRecord(recordType: inviteType,
                              recordID: CKRecord.ID(recordName: "Invite-\(groupID.uuidString)-\(recipient)", zoneID: zoneID))
        record["to"] = recipient as NSString
        record["url"] = url.absoluteString as NSString
        return record
    }

    // The link in an invite for `recipient`, if it is one.
    static func inviteURL(from record: CKRecord, to recipient: String) -> URL? {
        guard record.recordType == inviteType, record["to"] as? String == recipient,
              let text = record["url"] as? String, text.count <= 512,
              let url = URL(string: text), url.scheme == "https" else { return nil }
        return url
    }

    // When a group's home in iCloud is gone, the member who re-hosts it
    // leaves its new link here, under the group's ID and the old host, which
    // only members know. The first to save it wins; everyone else follows.
    static let rehostType = "GroupRehost"

    static func rehostRecordID(_ groupID: UUID, oldHost: String) -> CKRecord.ID {
        CKRecord.ID(recordName: "Rehost-\(groupID.uuidString)-\(oldHost)")
    }

    static func zoneName(_ groupID: UUID) -> String { "Group-\(groupID.uuidString)" }

    static func groupID(zoneName: String) -> UUID? {
        guard zoneName.hasPrefix("Group-") else { return nil }
        return UUID(uuidString: String(zoneName.dropFirst("Group-".count)))
    }

    static func record(for change: SplitChange, zoneID: CKRecordZone.ID) throws -> CKRecord {
        let record = CKRecord(recordType: changeType,
                              recordID: CKRecord.ID(recordName: change.id.uuidString, zoneID: zoneID))
        record["payload"] = try JSONEncoder().encode(change) as NSData
        record["groupID"] = change.groupID.uuidString as NSString
        record["createdAt"] = change.createdAt as NSDate
        return record
    }

    // Anyone in a shared group can write to it, so a record is only taken
    // if it is small and is the change its record name says it is.
    static let maxPayloadBytes = 32 * 1024

    static func change(from record: CKRecord) -> SplitChange? {
        guard record.recordType == changeType,
              let data = record["payload"] as? Data,
              data.count <= maxPayloadBytes,
              let change = try? JSONDecoder().decode(SplitChange.self, from: data),
              change.id.uuidString == record.recordID.recordName,
              groupID(zoneName: record.recordID.zoneID.zoneName) == change.groupID
        else { return nil }
        return change
    }

    // Six characters without look-alikes (no 0/O, 1/I/L), shown K7Q-2MX.
    static let codeAlphabet = Array("ABCDEFGHJKMNPQRSTUVWXYZ23456789")

    // Uses the system's secure random generator.
    static func newCode() -> String {
        String((0..<6).map { _ in codeAlphabet[Int.random(in: codeAlphabet.indices)] })
    }

    static func display(_ code: String) -> String {
        guard code.count == 6 else { return code }
        return "\(code.prefix(3))-\(code.suffix(3))"
    }

    // What someone typed, as a code: "k7q 2mx" → "K7Q2MX". Nil if it can't be one.
    static func normalized(_ typed: String) -> String? {
        let letters = typed.uppercased().filter { $0.isLetter || $0.isNumber }
        guard letters.count == 6, letters.allSatisfy(codeAlphabet.contains) else { return nil }
        return String(letters)
    }
}

enum SplitSyncError: LocalizedError {
    case noAccount, noStorage, codeNotFound, notAGroup

    var errorDescription: String? {
        switch self {
        case .noAccount: "Sign in to iCloud in Settings to share groups."
        case .noStorage: "Oops, looks like you don't have enough iCloud storage to create a group."
        case .codeNotFound: "No group has that code. Check it with your friend."
        case .notAGroup: "That link isn't a Centre group."
        }
    }
}

// Keeps shared groups in step with iCloud: one sync engine for groups you
// host (private database) and one for groups you joined (shared database).
// Groups that were never shared stay on this iPhone only.
@Observable
@MainActor
final class SplitSync {
    static private(set) var shared: SplitSync?

    let store: SplitStore
    private(set) var lastError: String?

    @ObservationIgnored private let folder: URL
    @ObservationIgnored private var container: CKContainer { CKContainer(identifier: SplitCloud.containerID) }
    @ObservationIgnored private var privateEngine: CKSyncEngine?
    @ObservationIgnored private var sharedEngine: CKSyncEngine?
    @ObservationIgnored private lazy var delegate = SplitSyncDelegate(sync: self)
    @ObservationIgnored private var zoneTokens: [UUID: CKServerChangeToken] = [:]
    @ObservationIgnored private var myID: String?
    // Invite links already tried this session, so a bad one isn't retried.
    @ObservationIgnored private var triedInvites: Set<URL> = []
    @ObservationIgnored private var inviting: Set<UUID> = []

    init(store: SplitStore,
         folder: URL = URL.applicationSupportDirectory.appending(path: "Split", directoryHint: .isDirectory)) {
        self.store = store
        self.folder = folder
        Self.shared = self
        store.onAppend = { [weak self] changes, groupID in
            self?.queue(changes, in: groupID)
            self?.inviteNewFriends(in: groupID)
        }
        if !store.cloud.isEmpty { start() }
    }

    // MARK: - Engines

    private func start() {
        guard privateEngine == nil else { return }
        privateEngine = CKSyncEngine(CKSyncEngine.Configuration(
            database: container.privateCloudDatabase,
            stateSerialization: loadState("private"),
            delegate: delegate
        ))
        sharedEngine = CKSyncEngine(CKSyncEngine.Configuration(
            database: container.sharedCloudDatabase,
            stateSerialization: loadState("shared"),
            delegate: delegate
        ))
    }

    private func stateURL(_ name: String) -> URL { folder.appending(path: "sync-\(name).state") }

    private func loadState(_ name: String) -> CKSyncEngine.State.Serialization? {
        guard let data = try? Data(contentsOf: stateURL(name)) else { return nil }
        return try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: data)
    }

    fileprivate func saveState(_ state: CKSyncEngine.State.Serialization, isShared: Bool) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: stateURL(isShared ? "shared" : "private"),
                        options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func engine(for info: SplitStore.CloudInfo) -> CKSyncEngine? {
        info.scope == .hosted ? privateEngine : sharedEngine
    }

    private func zoneID(_ groupID: UUID, _ info: SplitStore.CloudInfo) -> CKRecordZone.ID {
        CKRecordZone.ID(zoneName: SplitCloud.zoneName(groupID), ownerName: info.ownerName ?? CKCurrentUserDefaultName)
    }

    // New changes in a shared group go to iCloud.
    private func queue(_ changes: [SplitChange], in groupID: UUID) {
        guard let info = store.cloud[groupID], let engine = engine(for: info) else { return }
        let zone = zoneID(groupID, info)
        engine.state.add(pendingRecordZoneChanges: changes.map {
            .saveRecord(CKRecord.ID(recordName: $0.id.uuidString, zoneID: zone))
        })
    }

    // Called when Centre comes to the front and while Split is open, as
    // well as by push. The sync engine only fetches after a push, and a
    // push can be late or missing (simulators never get them), so this
    // reads each shared group's zone straight from iCloud. A change token
    // per group means only what's new comes down.
    func fetch() async {
        for (groupID, info) in store.cloud where info.lostAt == nil {
            await fetchZone(groupID)
        }
        for (groupID, info) in store.cloud where info.lostAt != nil {
            await recover(groupID)
        }
        // New groups shared with you show up as database changes.
        try? await sharedEngine?.fetchChanges()
        // Invites that failed before, for example while offline.
        for groupID in store.groups.keys where !uninvitedFriends(in: groupID).isEmpty {
            await inviteFriends(in: groupID)
        }
    }

    private func fetchZone(_ groupID: UUID) async {
        guard let info = store.cloud[groupID] else { return }
        let database = info.scope == .hosted ? container.privateCloudDatabase : container.sharedCloudDatabase
        let zone = zoneID(groupID, info)
        var invites: [CKRecord] = []
        var fetched = false
        do {
            var token = zoneTokens[groupID]
            var moreComing = true
            while moreComing {
                let result = try await database.recordZoneChanges(inZoneWith: zone, since: token)
                let records = result.modificationResultsByID.values.compactMap { try? $0.get().record }
                let changes = records.compactMap(SplitCloud.change(from:))
                store.mergeRemote(changes.filter { $0.groupID == groupID }, in: groupID)
                invites += records.filter { $0.recordType == SplitCloud.inviteType }
                token = result.changeToken
                moreComing = result.moreComing
            }
            zoneTokens[groupID] = token
            fetched = true
        } catch let error as CKError where info.scope == .joined
                    && [.zoneNotFound, .userDeletedZone].contains(error.code) {
            // The host's copy is gone: someone in the group takes it over.
            markLost(groupID)
        } catch {
            // Offline or the zone is gone; the engine and the next try cover it.
        }
        if fetched { await findMe(in: groupID) }
        for invite in invites {
            await follow(invite, in: database)
        }
    }

    // In a group you joined: the member with your hidden ID is you (a
    // friend added you). Otherwise you're added with your name from setup;
    // if a guest was you, anyone in the group can merge them.
    private func findMe(in groupID: UUID) async {
        guard store.me(in: groupID) == nil, store.cloud[groupID]?.scope == .joined,
              let myID = await currentUserID() else { return }
        if let member = store.groups[groupID]?.members.values.first(where: { $0.participantID == myID }) {
            store.setMe(member.id, in: groupID)
        } else {
            let name = UserDefaults.standard.string(forKey: SplitStore.myNameKey)?
                .trimmingCharacters(in: .whitespaces) ?? ""
            store.join(as: name.isEmpty ? "Me" : name, participantID: myID, in: groupID)
        }
    }

    // While a Split screen is open: check every 15 seconds, in case a push
    // is late or missing.
    // Keeps checking even while no group is in iCloud yet, so a screen
    // opened before the first invite still sees people join.
    func keepFresh() async {
        while !Task.isCancelled {
            if !store.cloud.isEmpty { await fetch() }
            try? await Task.sleep(for: .seconds(15))
        }
    }

    // MARK: - Sharing a group

    // The group's link and a join code, for anyone in the group to send.
    // The first time, a group of yours is put in your iCloud and shared.
    // Safe to call again: it returns the existing link and code.
    func share(_ groupID: UUID) async throws -> SplitStore.CloudInfo {
        if let info = store.cloud[groupID], info.shareURL != nil, info.joinCode != nil { return info }
        let url = try await link(for: groupID)
        var info = store.cloud[groupID] ?? SplitStore.CloudInfo(scope: .hosted)
        info.joinCode = try await saveJoinCode(for: url)
        store.setCloud(info, for: groupID)
        return info
    }

    // The group's share link. A group you joined has its host's link; a
    // group of yours is put in your iCloud and shared with anyone who has
    // the link. CloudKit can't add a friend by their hidden ID, so friends
    // get the link instead (see inviteFriends).
    private func link(for groupID: UUID) async throws -> URL {
        if let url = store.cloud[groupID]?.shareURL { return url }
        guard try await container.accountStatus() == .available else { throw SplitSyncError.noAccount }
        if var info = store.cloud[groupID], info.scope == .joined {
            let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID(groupID, info))
            guard let share = try await container.sharedCloudDatabase.record(for: shareID) as? CKShare,
                  let url = share.url else { throw SplitSyncError.notAGroup }
            info.shareURL = url
            store.setCloud(info, for: groupID)
            return url
        }
        start()
        let database = container.privateCloudDatabase
        let zone = CKRecordZone(zoneName: SplitCloud.zoneName(groupID))
        do {
            if store.cloud[groupID] == nil {
                _ = try await database.modifyRecordZones(saving: [zone], deleting: [])
                store.setCloud(SplitStore.CloudInfo(scope: .hosted), for: groupID)
                queue(store.changes(in: groupID), in: groupID)
                try await privateEngine?.sendChanges()
            }
            let share = try await zoneShare(zone.zoneID, title: store.groups[groupID]?.group?.name ?? "Centre group")
            guard let url = share.url else { throw SplitSyncError.notAGroup }
            var info = store.cloud[groupID] ?? SplitStore.CloudInfo(scope: .hosted)
            info.shareURL = url
            store.setCloud(info, for: groupID)
            return url
        } catch let error as CKError where error.code == .quotaExceeded {
            throw SplitSyncError.noStorage
        }
    }

    private func zoneShare(_ zoneID: CKRecordZone.ID, title: String) async throws -> CKShare {
        let database = container.privateCloudDatabase
        let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID)
        let share: CKShare
        if let existing = try? await database.record(for: shareID) as? CKShare {
            guard existing.publicPermission != .readWrite else { return existing }
            share = existing
        } else {
            share = CKShare(recordZoneID: zoneID)
            share[CKShare.SystemFieldKey.title] = title as NSString
        }
        share.publicPermission = .readWrite
        let saved = try await database.modifyRecords(saving: [share], deleting: []).saveResults[share.recordID]
        return try (saved?.get() as? CKShare) ?? share
    }

    // MARK: - Re-hosting

    private func markLost(_ groupID: UUID) {
        guard var info = store.cloud[groupID], info.lostAt == nil else { return }
        info.lostAt = Date()
        store.setCloud(info, for: groupID)
    }

    // A group whose home is gone: follow whoever re-hosted it, or re-host
    // it if it's this phone's turn. Silent either way.
    private func recover(_ groupID: UUID) async {
        guard let info = store.cloud[groupID], let lostAt = info.lostAt,
              let myID = await currentUserID() else { return }
        let oldHost = info.ownerName ?? myID
        let order = store.rehostOrder(for: groupID, oldHost: oldHost)
        let recordID = SplitCloud.rehostRecordID(groupID, oldHost: oldHost)
        do {
            let record = try await container.publicCloudDatabase.record(for: recordID)
            guard let creator = record.creatorUserRecordID?.recordName, order.contains(creator),
                  record.recordType == SplitCloud.rehostType,
                  let text = record["url"] as? String, let url = URL(string: text), url.scheme == "https",
                  let metadata = try? await container.shareMetadata(for: url),
                  SplitCloud.groupID(zoneName: metadata.share.recordID.zoneID.zoneName) == groupID else { return }
            zoneTokens[groupID] = nil
            if info.scope == .hosted {
                // This phone was the host (its iCloud is full): it joins the new home like everyone else.
                store.setCloud(SplitStore.CloudInfo(scope: .joined, ownerName: myID, lostAt: lostAt), for: groupID)
            }
            _ = try? await accept(metadata)
        } catch let error as CKError where error.code == .unknownItem {
            guard SplitStore.rehostCandidate(order: order, lostAt: lostAt) == myID else { return }
            await rehost(groupID, previous: info, recordID: recordID)
        } catch {
            // Offline: try again next time.
        }
    }

    // Puts this phone's full copy of the group in its own iCloud, shares
    // it and leaves the link for the others.
    private func rehost(_ groupID: UUID, previous: SplitStore.CloudInfo, recordID: CKRecord.ID) async {
        let database = container.privateCloudDatabase
        let zone = CKRecordZone(zoneName: SplitCloud.zoneName(groupID))
        do {
            start()
            _ = try await database.modifyRecordZones(saving: [zone], deleting: [])
            store.setCloud(SplitStore.CloudInfo(scope: .hosted), for: groupID)
            zoneTokens[groupID] = nil
            queue(store.changes(in: groupID), in: groupID)
            try await privateEngine?.sendChanges()
            let share = try await zoneShare(zone.zoneID, title: store.groups[groupID]?.group?.name ?? "Centre group")
            guard let url = share.url else { throw SplitSyncError.notAGroup }
            let record = CKRecord(recordType: SplitCloud.rehostType, recordID: recordID)
            record["url"] = url.absoluteString as NSString
            let saved = try await container.publicCloudDatabase.modifyRecords(
                saving: [record], deleting: [], savePolicy: .ifServerRecordUnchanged
            ).saveResults[record.recordID]
            guard case .success = saved else {
                // Someone else re-hosted first: drop this copy and follow theirs.
                _ = try? await database.modifyRecordZones(saving: [], deleting: [zone.zoneID])
                store.setCloud(previous, for: groupID)
                return
            }
            store.setCloud(SplitStore.CloudInfo(scope: .hosted, shareURL: url), for: groupID)
        } catch {
            store.setCloud(previous, for: groupID)
        }
    }

    // MARK: - Friends

    // After a change in a group: friends on Centre in it who haven't been
    // invited get it shared with them.
    private func inviteNewFriends(in groupID: UUID) {
        guard !inviting.contains(groupID),
              !uninvitedFriends(in: groupID).isEmpty else { return }
        Task { await inviteFriends(in: groupID) }
    }

    private func uninvitedFriends(in groupID: UUID) -> Set<String> {
        guard let ledger = store.groups[groupID], ledger.group?.archived == false,
              !store.leftGroups.contains(groupID) else { return [] }
        let me = store.me(in: groupID)
        let ids = ledger.members.values.filter { $0.id != me }.compactMap(\.participantID)
        return Set(ids).subtracting(store.cloud[groupID]?.invited ?? [])
    }

    // Shares the group and leaves each friend on Centre in it an invite in
    // a group you're both in; their Centre joins by itself.
    func inviteFriends(in groupID: UUID) async {
        guard inviting.insert(groupID).inserted else { return }
        defer { inviting.remove(groupID) }
        guard let myID = await currentUserID() else { return }
        let friends = uninvitedFriends(in: groupID).subtracting([myID])
        guard !friends.isEmpty else { return }
        do {
            let url = try await link(for: groupID)
            var sent: [String] = []
            for friend in friends.sorted() {
                guard let carrier = store.sharedGroups(with: friend).first(where: { $0 != groupID }),
                      let info = store.cloud[carrier] else { continue }
                let database = info.scope == .hosted ? container.privateCloudDatabase : container.sharedCloudDatabase
                let record = SplitCloud.inviteRecord(url: url, groupID: groupID, to: friend,
                                                     zoneID: zoneID(carrier, info))
                _ = try await database.modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)
                sent.append(friend)
            }
            var info = store.cloud[groupID] ?? SplitStore.CloudInfo(scope: .hosted)
            info.invited = Array(Set(info.invited ?? []).union(sent)).sorted()
            store.setCloud(info, for: groupID)
        } catch {
            lastError = error.localizedDescription
        }
    }

    // An invite for you from a friend: joins the group if a friend wrote it
    // and you haven't been in it (a group you left stays left).
    private func follow(_ invite: CKRecord, in database: CKDatabase) async {
        guard let myID = await currentUserID(),
              let url = SplitCloud.inviteURL(from: invite, to: myID),
              let sender = invite.creatorUserRecordID?.recordName, sender != CKCurrentUserDefaultName,
              store.friendIDs.contains(sender),
              !store.cloud.values.contains(where: { $0.shareURL == url }),
              triedInvites.insert(url).inserted,
              let metadata = try? await container.shareMetadata(for: url),
              let groupID = SplitCloud.groupID(zoneName: metadata.share.recordID.zoneID.zoneName),
              store.cloud[groupID] == nil else { return }
        if (try? await accept(metadata)) != nil {
            // Followed; nobody else in the group needs to see it.
            _ = try? await database.deleteRecord(withID: invite.recordID)
        }
    }

    // A new code pointing at the link. Codes are random, so try again if
    // one is already taken.
    private func saveJoinCode(for url: URL) async throws -> String {
        let database = container.publicCloudDatabase
        for _ in 0..<5 {
            let code = SplitCloud.newCode()
            let record = CKRecord(recordType: SplitCloud.joinCodeType, recordID: CKRecord.ID(recordName: code))
            record["url"] = url.absoluteString as NSString
            let result = try await database.modifyRecords(saving: [record], deleting: [], savePolicy: .ifServerRecordUnchanged)
            switch result.saveResults[record.recordID] {
            case .success: return code
            case .failure(let error as CKError) where error.code == .serverRecordChanged: continue
            case .failure(let error): throw error
            case nil: continue
            }
        }
        throw CKError(.serverRecordChanged)
    }

    // MARK: - Joining

    func join(code typed: String) async throws -> UUID {
        guard let code = SplitCloud.normalized(typed) else { throw SplitSyncError.codeNotFound }
        guard try await container.accountStatus() == .available else { throw SplitSyncError.noAccount }
        let record: CKRecord
        do {
            record = try await container.publicCloudDatabase.record(for: CKRecord.ID(recordName: code))
        } catch let error as CKError where error.code == .unknownItem {
            throw SplitSyncError.codeNotFound
        }
        guard let text = record["url"] as? String, let url = URL(string: text) else {
            throw SplitSyncError.codeNotFound
        }
        let metadata = try await container.shareMetadata(for: url)
        return try await accept(metadata)
    }

    // From a share link (tapped in Messages) or a join code.
    @discardableResult
    func accept(_ metadata: CKShare.Metadata) async throws -> UUID {
        let zoneID = metadata.share.recordID.zoneID
        guard let groupID = SplitCloud.groupID(zoneName: zoneID.zoneName) else { throw SplitSyncError.notAGroup }
        // Your own group's link: nothing to join.
        if metadata.participantRole == .owner || store.cloud[groupID]?.scope == .hosted {
            return groupID
        }
        if metadata.participantStatus != .accepted {
            _ = try await container.accept(metadata)
        }
        store.setCloud(SplitStore.CloudInfo(scope: .joined, ownerName: zoneID.ownerName,
                                            shareURL: metadata.share.url), for: groupID)
        start()
        await fetchZone(groupID)
        return groupID
    }

    func clearError() { lastError = nil }

    private func currentUserID() async -> String? {
        if let myID { return myID }
        myID = try? await container.userRecordID().recordName
        return myID
    }

    // MARK: - Engine events (from SplitSyncDelegate)

    fileprivate func received(_ changes: [SplitChange], zoneID: CKRecordZone.ID, isShared: Bool) {
        guard let groupID = SplitCloud.groupID(zoneName: zoneID.zoneName) else { return }
        if store.cloud[groupID] == nil {
            store.setCloud(SplitStore.CloudInfo(scope: isShared ? .joined : .hosted,
                                                ownerName: isShared ? zoneID.ownerName : nil), for: groupID)
        }
        store.mergeRemote(changes.filter { $0.groupID == groupID }, in: groupID)
    }

    fileprivate func record(for id: CKRecord.ID) -> CKRecord? {
        guard let groupID = SplitCloud.groupID(zoneName: id.zoneID.zoneName),
              let change = store.changes(in: groupID).first(where: { $0.id.uuidString == id.recordName })
        else { return nil }
        return try? SplitCloud.record(for: change, zoneID: id.zoneID)
    }

    fileprivate func failedToSend(_ failures: [(CKRecord.ID, CKError)], isShared: Bool) {
        guard let engine = isShared ? sharedEngine : privateEngine else { return }
        for (recordID, error) in failures {
            switch error.code {
            case .serverRecordChanged:
                // Already in iCloud; changes never change, so that's fine.
                continue
            case .zoneNotFound where !isShared:
                engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: recordID.zoneID))])
                engine.state.add(pendingRecordZoneChanges: [.saveRecord(recordID)])
            case .quotaExceeded:
                // The host's iCloud is full: the group moves to someone else's.
                if let groupID = SplitCloud.groupID(zoneName: recordID.zoneID.zoneName) { markLost(groupID) }
            default:
                lastError = error.localizedDescription
            }
        }
    }
}

// CKSyncEngine calls this from its own queue; it hands everything to
// SplitSync on the main actor.
nonisolated final class SplitSyncDelegate: CKSyncEngineDelegate, @unchecked Sendable {
    private weak var sync: SplitSync?

    @MainActor init(sync: SplitSync) { self.sync = sync }

    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        let isShared = syncEngine.database.databaseScope == .shared
        switch event {
        case .stateUpdate(let update):
            let state = update.stateSerialization
            await MainActor.run { sync?.saveState(state, isShared: isShared) }

        case .fetchedRecordZoneChanges(let changes):
            var byZone: [CKRecordZone.ID: [SplitChange]] = [:]
            for modification in changes.modifications {
                if let change = SplitCloud.change(from: modification.record) {
                    byZone[modification.record.recordID.zoneID, default: []].append(change)
                }
            }
            for (zoneID, list) in byZone {
                await MainActor.run { sync?.received(list, zoneID: zoneID, isShared: isShared) }
            }

        case .sentRecordZoneChanges(let sent):
            let failures = sent.failedRecordSaves.map { ($0.record.recordID, $0.error) }
            if !failures.isEmpty {
                await MainActor.run { sync?.failedToSend(failures, isShared: isShared) }
            }

        default:
            break
        }
    }

    func nextRecordZoneChangeBatch(
        _ context: CKSyncEngine.SendChangesContext,
        syncEngine: CKSyncEngine
    ) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let pending = syncEngine.state.pendingRecordZoneChanges.filter { context.options.scope.contains($0) }
        let sync = self.sync
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: pending) { recordID in
            await MainActor.run { sync?.record(for: recordID) }
        }
    }
}
