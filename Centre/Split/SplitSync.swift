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
    // Set after joining, so Split can ask which member is you.
    var justJoined: UUID?
    private(set) var lastError: String?

    @ObservationIgnored private let folder: URL
    @ObservationIgnored private var container: CKContainer { CKContainer(identifier: SplitCloud.containerID) }
    @ObservationIgnored private var privateEngine: CKSyncEngine?
    @ObservationIgnored private var sharedEngine: CKSyncEngine?
    @ObservationIgnored private lazy var delegate = SplitSyncDelegate(sync: self)
    @ObservationIgnored private var zoneTokens: [UUID: CKServerChangeToken] = [:]

    init(store: SplitStore,
         folder: URL = URL.applicationSupportDirectory.appending(path: "Split", directoryHint: .isDirectory)) {
        self.store = store
        self.folder = folder
        Self.shared = self
        store.onAppend = { [weak self] changes, groupID in
            self?.queue(changes, in: groupID)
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
        for (groupID, info) in store.cloud {
            let database = info.scope == .hosted ? container.privateCloudDatabase : container.sharedCloudDatabase
            let zone = zoneID(groupID, info)
            do {
                var token = zoneTokens[groupID]
                var moreComing = true
                while moreComing {
                    let result = try await database.recordZoneChanges(inZoneWith: zone, since: token)
                    let changes = result.modificationResultsByID.values
                        .compactMap { try? $0.get().record }
                        .compactMap(SplitCloud.change(from:))
                    store.mergeRemote(changes.filter { $0.groupID == groupID }, in: groupID)
                    token = result.changeToken
                    moreComing = result.moreComing
                }
                zoneTokens[groupID] = token
            } catch {
                // Offline or the zone is gone; the engine and the next try cover it.
            }
        }
        // New groups shared with you show up as database changes.
        try? await sharedEngine?.fetchChanges()
    }

    // While a Split screen is open: check every 15 seconds, in case a push
    // is late or missing.
    func keepFresh() async {
        while !Task.isCancelled, !store.cloud.isEmpty {
            await fetch()
            try? await Task.sleep(for: .seconds(15))
        }
    }

    // MARK: - Sharing a group

    // Puts the group in your iCloud, shares it and makes a join code.
    // Safe to call again: it returns the existing link and code.
    func share(_ groupID: UUID) async throws -> SplitStore.CloudInfo {
        if let info = store.cloud[groupID], info.shareURL != nil, info.joinCode != nil { return info }
        guard try await container.accountStatus() == .available else { throw SplitSyncError.noAccount }
        start()
        let database = container.privateCloudDatabase
        let zone = CKRecordZone(zoneName: SplitCloud.zoneName(groupID))
        do {
            _ = try await database.modifyRecordZones(saving: [zone], deleting: [])
            var info = store.cloud[groupID] ?? SplitStore.CloudInfo(scope: .hosted)
            store.setCloud(info, for: groupID)
            queue(store.changes(in: groupID), in: groupID)
            try await privateEngine?.sendChanges()

            let share = try await zoneShare(zone.zoneID, title: store.groups[groupID]?.group?.name ?? "Centre group")
            guard let url = share.url else { throw SplitSyncError.notAGroup }
            info.shareURL = url
            info.joinCode = try await saveJoinCode(for: url)
            store.setCloud(info, for: groupID)
            return info
        } catch let error as CKError where error.code == .quotaExceeded {
            throw SplitSyncError.noStorage
        }
    }

    private func zoneShare(_ zoneID: CKRecordZone.ID, title: String) async throws -> CKShare {
        let database = container.privateCloudDatabase
        let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID)
        if let existing = try? await database.record(for: shareID) as? CKShare { return existing }
        let share = CKShare(recordZoneID: zoneID)
        share[CKShare.SystemFieldKey.title] = title as NSString
        share.publicPermission = .readWrite
        let saved = try await database.modifyRecords(saving: [share], deleting: []).saveResults[share.recordID]
        return try (saved?.get() as? CKShare) ?? share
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
            justJoined = nil
            return groupID
        }
        if metadata.participantStatus != .accepted {
            _ = try await container.accept(metadata)
        }
        store.setCloud(SplitStore.CloudInfo(scope: .joined, ownerName: zoneID.ownerName,
                                            shareURL: metadata.share.url), for: groupID)
        start()
        try? await sharedEngine?.fetchChanges()
        if store.me(in: groupID) == nil { justJoined = groupID }
        return groupID
    }

    // Your hidden iCloud ID, saved on the member that's you.
    func myParticipantID() async -> String {
        (try? await container.userRecordID().recordName) ?? "unknown"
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
                lastError = SplitSyncError.noStorage.localizedDescription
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
