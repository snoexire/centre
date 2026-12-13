import Foundation

// Someone from your groups. Friends on Centre are known by their hidden
// iCloud ID, so the same person is one friend in every group, and new
// groups with them are shared with them automatically. Guests (added by
// name, no Centre) are known by name only.
nonisolated struct SplitFriend: Identifiable, Equatable {
    let name: String
    // Their member in the newest group they're in, for the avatar colour.
    let memberID: UUID
    let fromGroup: String
    // Only known from a split with just the two of you.
    let isPair: Bool
    // Their hidden iCloud ID; nil for a guest.
    let participantID: String?
    // Someone new, typed by name: never matched to an existing person.
    var isNew = false
    var photo: Data? = nil

    var id: String {
        if let participantID { return participantID }
        return isNew ? "new:\(memberID)" : "guest:\(nameKey)"
    }
    var isOnCentre: Bool { participantID != nil }
    var nameKey: String { Self.key(name) }
    var firstName: String { String(name.split(whereSeparator: \.isWhitespace).first ?? "") }

    // "On Centre · from Hotpot", "from Hotpot" or "Personal split".
    var summary: String {
        if isNew { return "New" }
        let parts = [isOnCentre ? "On Centre" : nil, isPair ? nil : "from \(fromGroup)"].compactMap { $0 }
        return parts.isEmpty ? "Personal split" : parts.joined(separator: " · ")
    }

    // Someone new, typed by name.
    static func guest(named name: String) -> SplitFriend {
        SplitFriend(name: name, memberID: UUID(), fromGroup: "", isPair: false, participantID: nil, isNew: true)
    }

    static func key(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespaces).lowercased()
    }
}

nonisolated struct GuestLinkTarget {
    let member: SplitMember
    let group: SplitGroup
    let participantID: String
}

// Keep the original member and group together. Two guests called Leo
// can belong to different splits, even though Friends shows one name.
nonisolated struct GuestLinkCandidate: Identifiable {
    let member: SplitMember
    let group: SplitGroup
    let isPair: Bool
    let participantIDs: Set<String>

    var id: UUID { member.id }
    var firstName: String { String(member.displayName.split(whereSeparator: \.isWhitespace).first ?? "") }

    func canLink(to participantID: String) -> Bool {
        !member.isOnCentre && !participantIDs.contains(participantID)
    }

    // Prefer personal splits, then a full match, keeping the newest
    // group first for ties. A shared first name alone isn't enough when
    // the guest also has a surname.
    static func bestMatch(for name: String, participantID: String, in guests: [Self],
                          dismissed: [UUID: Set<String>]) -> Self? {
        func key(_ name: String) -> String {
            name.filter { !$0.isWhitespace }.lowercased()
        }
        let full = key(name)
        guard let first = name.split(whereSeparator: \.isWhitespace).first?.lowercased() else { return nil }
        var best: Self?
        var bestRank = -1
        for guest in guests where guest.canLink(to: participantID) && dismissed[guest.id]?.contains(participantID) != true {
            let guestName = key(guest.member.displayName)
            guard guestName == full || guestName == first else { continue }
            let rank = (guest.isPair ? 2 : 0) + (guestName == full ? 1 : 0)
            if rank > bestRank {
                best = guest
                bestRank = rank
            }
        }
        return best
    }
}

extension SplitStore {
    func linkTarget(_ memberID: UUID, in groupID: UUID) -> GuestLinkTarget? {
        guard let ledger = groups[groupID], let group = ledger.group, !group.archived,
              !leftGroups.contains(groupID), let me = me(in: groupID), memberID != me,
              let member = ledger.members[memberID], let id = participantID(of: member, in: groupID) else { return nil }
        return GuestLinkTarget(member: member, group: group, participantID: id)
    }

    func linkCandidates(except groupID: UUID) -> [GuestLinkCandidate] {
        var guests: [GuestLinkCandidate] = []
        for ledger in sortedGroups {
            guard let group = ledger.group, group.id != groupID, let me = me(in: group.id) else { continue }
            let ids = Set(ledger.members.values.compactMap { participantID(of: $0, in: group.id) })
            for member in ledger.members.values where member.id != me && !member.isOnCentre {
                guests.append(GuestLinkCandidate(member: member, group: group, isPair: ledger.isPair(me: me),
                                                 participantIDs: ids))
            }
        }
        return guests
    }

    // Recheck the identities and the split described on the sheet in
    // case either group refreshed while the user was deciding.
    func canLink(_ guest: GuestLinkCandidate, to target: GuestLinkTarget) -> Bool {
        guard let current = linkTarget(target.member.id, in: target.group.id),
              current.participantID == target.participantID,
              current.member.displayName == target.member.displayName else { return false }
        return linkCandidates(except: target.group.id).contains {
            $0.group.id == guest.group.id && $0.id == guest.id && $0.canLink(to: target.participantID)
                && $0.member.displayName == guest.member.displayName && $0.isPair == guest.isPair
                && $0.group.name == guest.group.name
        }
    }

    // The manual list follows Friends, including guests dismissed as
    // suggestions. Prefer their personal split if Friends found a newer group.
    func manualLinkCandidates(except groupID: UUID, to participantID: String) -> [GuestLinkCandidate] {
        let guests = linkCandidates(except: groupID).filter { $0.canLink(to: participantID) }
        return friends(except: groupID).filter { !$0.isOnCentre }.compactMap { friend in
            if let pair = pairGroup(with: friend), let guest = guests.first(where: { $0.group.id == pair }) {
                return guest
            }
            return guests.first { $0.id == friend.memberID }
        }
    }

    // A member's hidden iCloud ID. The host of a group you joined was added
    // before sharing, so theirs is the owner of the group's iCloud zone.
    func participantID(of member: SplitMember, in groupID: UUID) -> String? {
        if let id = member.participantID { return id }
        guard !member.isGuest, member.id != me(in: groupID),
              let info = cloud[groupID], info.scope == .joined else { return nil }
        return info.ownerName
    }

    // Everyone from your groups (newest group first), once each. A guest
    // with the same name as a friend on Centre is taken to be them.
    func friends(except groupID: UUID? = nil) -> [SplitFriend] {
        var result: [SplitFriend] = []
        let ledgers = groups.values
            .filter { $0.group.map { !$0.archived && $0.id != groupID } ?? false }
            .sorted { $0.lastUsed > $1.lastUsed }
        for ledger in ledgers {
            guard let group = ledger.group else { continue }
            let me = me(in: group.id)
            for member in ledger.members.values.sorted(by: { $0.displayName < $1.displayName })
            where member.id != me {
                let friend = SplitFriend(name: member.displayName, memberID: member.id, fromGroup: group.name,
                                         isPair: isPair(ledger),
                                         participantID: participantID(of: member, in: group.id),
                                         photo: member.photo)
                if let id = friend.participantID {
                    guard !result.contains(where: { $0.participantID == id }) else { continue }
                    if let guest = result.firstIndex(where: { $0.participantID == nil && $0.nameKey == friend.nameKey }) {
                        result[guest] = friend
                    } else {
                        result.append(friend)
                    }
                } else if !result.contains(where: { $0.nameKey == friend.nameKey }) {
                    result.append(friend)
                }
            }
        }
        return result
    }

    // Hidden IDs of everyone on Centre you share a group with, including
    // groups you left: where friends' invites are looked for.
    var friendIDs: Set<String> {
        var ids = Set<String>()
        for (groupID, ledger) in groups {
            let me = me(in: groupID)
            for member in ledger.members.values where member.id != me {
                if let id = participantID(of: member, in: groupID) { ids.insert(id) }
            }
        }
        return ids
    }

    // Groups you're in with this friend, newest first.
    func groups(with friend: SplitFriend) -> [SplitLedger] {
        sortedGroups.filter { ledger in
            guard let groupID = ledger.group?.id else { return false }
            return ledger.members.values.contains { member in
                member.id != me(in: groupID) && (friend.participantID.map { participantID(of: member, in: groupID) == $0 }
                    ?? (participantID(of: member, in: groupID) == nil
                        && SplitFriend.key(member.displayName) == friend.nameKey))
            }
        }
    }

    // Shared groups you and this friend are both in, smallest first: where
    // an invite to a new group is left for them.
    func sharedGroups(with friendID: String) -> [UUID] {
        groups.compactMap { groupID, ledger -> (UUID, Int)? in
            guard cloud[groupID] != nil, !leftGroups.contains(groupID), ledger.group?.archived == false,
                  ledger.members.values.contains(where: {
                      $0.id != me(in: groupID) && participantID(of: $0, in: groupID) == friendID
                  }) else { return nil }
            return (groupID, ledger.members.count)
        }
        .sorted { $0.1 < $1.1 }
        .map(\.0)
    }

    // The split with just you and this friend, if there is one. For a
    // friend on Centre, a split with a guest of the same name counts: it's
    // them from before they were on Centre.
    func pairGroup(with friend: SplitFriend) -> UUID? {
        guard !friend.isNew else { return nil }
        let pairs = sortedPairs.sorted { $0.lastUsed > $1.lastUsed }
        func other(_ ledger: SplitLedger) -> (member: SplitMember, id: String?)? {
            guard let groupID = ledger.group?.id, let member = ledger.other(than: me(in: groupID)) else { return nil }
            return (member, participantID(of: member, in: groupID))
        }
        if let id = friend.participantID,
           let match = pairs.first(where: { other($0)?.id == id }) {
            return match.group?.id
        }
        return pairs.first { ledger in
            guard let other = other(ledger) else { return false }
            return SplitFriend.key(other.member.displayName) == friend.nameKey
                && (other.id == nil || friend.participantID == nil)
        }?.group?.id
    }

    // A friend as a new member. Friends on Centre keep their hidden ID, so
    // the group is shared with them.
    func member(for friend: SplitFriend) -> SplitMember {
        SplitMember(displayName: friend.name, isGuest: !friend.isOnCentre, participantID: friend.participantID)
    }
}

extension SplitStore {
    // A split with one person is the two of you's own personal split, not a
    // group. Opens the one you already have (and shares it if they're on
    // Centre now), or makes it the first time.
    @discardableResult
    func personalSplit(with friend: SplitFriend, myName: String) -> UUID {
        if let existing = pairGroup(with: friend) {
            if let id = friend.participantID,
               let other = groups[existing]?.other(than: me(in: existing)) {
                link(other.id, to: id, in: existing)
            }
            return existing
        }
        return createGroup(
            name: friend.name,
            myName: myName,
            guests: friend.isOnCentre ? [] : [friend.name],
            friends: friend.isOnCentre ? [friend] : [],
            pair: true
        )
    }
}

extension SplitStore {
    // Who takes over a group whose home in iCloud is gone: members on
    // Centre other than the old host, in the order they joined.
    func rehostOrder(for groupID: UUID, oldHost owner: String) -> [String] {
        var order: [String] = []
        let changes = changes(in: groupID).sorted { $0.createdAt < $1.createdAt }
        for change in changes {
            guard let member = change.member,
                  let id = groups[groupID]?.members[member.id].flatMap({ participantID(of: $0, in: groupID) }),
                  id != owner, !order.contains(id) else { continue }
            order.append(id)
        }
        return order
    }

    // The member whose turn it is to re-host: the first in line, then the
    // next one for each full day nobody has, in case someone is offline.
    nonisolated static func rehostCandidate(order: [String], lostAt: Date, now: Date = Date()) -> String? {
        guard !order.isEmpty else { return nil }
        let days = max(0, Int(now.timeIntervalSince(lostAt) / 86_400))
        return order[days % order.count]
    }
}

extension SplitMember {
    // "Morningside", shown next to the name to tell people apart.
    var collegeName: String? {
        college.flatMap(CentrePlaceGroup.init(rawValue:)).map(HomeCollege.label(for:))
    }
}

extension SplitLedger {
    // When the group was last used: its newest expense, or when it was made.
    var lastUsed: Date {
        let made = group?.createdAt ?? .distantPast
        guard let newest = activeExpenses.first?.date else { return made }
        return max(newest, made)
    }
}
