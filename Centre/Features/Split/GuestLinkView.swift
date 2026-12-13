import Foundation
import SwiftUI

struct GuestLinkCard: View {
    let target: GuestLinkTarget
    let guest: GuestLinkCandidate

    @Environment(SplitStore.self) private var store
    @State private var selected: GuestLinkCandidate?

    private var detail: String {
        let name = guest.member.displayName
        guard guest.isPair else { return "\(name) is in your group \(guest.group.name)." }
        let balance = store.groups[guest.group.id]?.balances[guest.id] ?? 0
        guard balance != 0 else { return "You have a personal split with \(name)." }
        let cents = abs(balance)
        let amount = cents.isMultiple(of: 100) ? hkdWhole(cents) : hkd(cents)
        let words = balance < 0 ? "\(name) owes you" : "you owe \(name)"
        return "You have a personal split where \(words) \(amount)."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Split with a \(guest.firstName) before?")
                .font(.headline)
            Text(detail)
                .font(.subheadline)
                .monospacedDigit()
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { actions }
                VStack(alignment: .leading, spacing: 8) { actions }
            }
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.centreGreen.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
        .sheet(item: $selected) { pick in
            ConfirmGuestLink(target: target, guest: pick)
        }
    }

    @ViewBuilder private var actions: some View {
        Button("Link to \(guest.firstName)") { selected = guest }
            .buttonStyle(.centreSmall)
        Button("Not him") { store.dismissLink(guest, to: target.participantID) }
            .buttonStyle(.centreSmallSecondary)
    }
}

struct GuestLinkPicker: View {
    let target: GuestLinkTarget

    @Environment(SplitStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var selected: GuestLinkCandidate?
    @State private var linked = false

    var body: some View {
        let guests = store.manualLinkCandidates(except: target.group.id, to: target.participantID)
        List(guests) { guest in
            Button {
                selected = guest
            } label: {
                HStack(spacing: 12) {
                    MemberAvatar(name: guest.member.displayName, id: guest.id, size: 34, photo: guest.member.photo)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(guest.member.displayName).font(.body.weight(.semibold))
                        Text(guest.isPair ? "Personal split" : "from \(guest.group.name)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if selected?.id == guest.id {
                        Image(systemName: "checkmark").font(.headline)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected?.id == guest.id ? .isSelected : [])
        }
        .listStyle(.insetGrouped)
        .overlay {
            if guests.isEmpty {
                ContentUnavailableView("No guests in other splits", systemImage: "person.2")
            }
        }
        .navigationTitle("Link to \(target.member.displayName)")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selected, onDismiss: { if linked { dismiss() } }) { guest in
            ConfirmGuestLink(target: target, guest: guest) { linked = true }
        }
    }
}

private struct ConfirmGuestLink: View {
    let target: GuestLinkTarget
    let guest: GuestLinkCandidate
    var onLinked: () -> Void = {}

    @Environment(SplitStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    private var sharing: String {
        if guest.isPair {
            return "Your personal split with \(guest.member.displayName) is shared with \(target.member.displayName)."
        }
        return "Your group \(guest.group.name) is shared with \(target.member.displayName)."
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 16) {
                    MemberAvatar(name: guest.member.displayName, id: guest.id, size: 62, photo: guest.member.photo)
                    Image(systemName: "link")
                        .font(.title2.bold())
                        .foregroundStyle(Color.centreGreen)
                    MemberAvatar(name: target.member.displayName, id: target.member.id, size: 62, photo: target.member.photo)
                }
                .accessibilityHidden(true)
                .frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Link \(guest.member.displayName) to \(target.member.displayName)?")
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                    Text("\(target.member.displayName) just joined \(target.group.name).")
                        .foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 12) {
                    line(1, sharing)
                    line(2, "They show as one friend, with one total.")
                    line(3, "Nothing is merged or deleted. Each split keeps its own balance.")
                }
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(Color.centreBackground, in: RoundedRectangle(cornerRadius: 18))
                VStack(spacing: 6) {
                    Button("Link them") {
                        guard store.canLink(guest, to: target) else { return }
                        store.link(guest.id, to: target.participantID, in: guest.group.id)
                        onLinked()
                        dismiss()
                    }
                    .buttonStyle(.centrePrimary)
                    .disabled(!store.canLink(guest, to: target))
                    .transaction { if reduceMotion { $0.disablesAnimations = true } }
                    Button("Not now") { dismiss() }
                        .font(.headline)
                        .tint(.centreGreen)
                        .frame(minHeight: 44)
                }
            }
            .padding(24)
            .padding(.top, 8)
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.height(520), .large])
        .presentationDragIndicator(.visible)
    }

    private func line(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(number).").bold()
            Text(text)
        }
        .accessibilityElement(children: .combine)
    }
}
