import Foundation
import Testing
@testable import Centre

@Suite("New Split sheet")
struct NewSplitSheetTests {
    @Test func nobodyAdded() {
        let mode = NewSplitMode(people: [])
        #expect(mode.title == "New Split")
        #expect(mode.buttonLabel == "Create")
        #expect(!mode.showsNameField)
        #expect(!mode.isEnabled)
        #expect(mode.footer == nil)
    }

    @Test func onePerson() {
        let mode = NewSplitMode(people: [.guest(named: "Bay Chan")])
        #expect(mode.title == "Split with Bay")
        #expect(mode.buttonLabel == "Start")
        #expect(!mode.showsNameField)
        #expect(mode.isEnabled)
        #expect(mode.footer == nil)
    }

    @Test func threePeople() {
        let mode = NewSplitMode(people: [.guest(named: "Bay"), .guest(named: "Sam"), .guest(named: "Leo")])
        #expect(mode.title == "New Group")
        #expect(mode.buttonLabel == "Create")
        #expect(mode.showsNameField)
        #expect(mode.isEnabled)
        #expect(mode.footer == nil)
    }

    @Test func friendOnCentre() {
        let friend = SplitFriend(name: "Bay Chan", memberID: UUID(), fromGroup: "Lunch",
                                 isPair: false, participantID: "_bay")
        #expect(NewSplitMode(people: [friend]).footer == "Friends on Centre see the split in their own Centre straight away.")
        let group = NewSplitMode(people: [.guest(named: "Sam"), friend])
        #expect(group.showsNameField)
        #expect(group.footer == "Friends on Centre see the group in their own Centre straight away.")
    }

    @Test func personalSplitSummary() {
        let friend = SplitFriend(name: "Sam", memberID: UUID(), fromGroup: "Sam",
                                 isPair: true, participantID: nil)
        #expect(friend.summary == "Personal split")
    }
}
