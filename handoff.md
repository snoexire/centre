# Centre handoff (8 Dec 2026)

Read this first. It replaces the 5 Dec handoff (in git history).

- **What Centre is, every feature, and the full roadmap:** [`Docs/Centre.md`](Docs/Centre.md) (with the Places screens in `Docs/images/`).
- **Plans and task lists:** Notion → Centre ("Release plan: Centre 1.0" is the current plan).
- **Last commit:** `80e48e8` Split phase 1 (on `main`, **not pushed**). Last pushed: `d0285b6`, tag `v2.0-beta.8` (= TestFlight Beta 2.0 (8)).
- **Uncommitted on purpose:** `Centre.storekit` (Xcode keeps touching it), `Design/CentreBoard/` changes (the user's design board), `Design/split-joining-demo.mp4`.

## Where things stand

- **Phase 1 (Split, finished): code done.** Re-hosting, rename people, profile photos, Friends screen, partial Mark paid, error banner. Verified on two simulators: joining with a code, merging a guest ("Leo joined as…"), auto-invite of friends, open screens refreshing. **Not yet tried on real phones: re-hosting and photos.** Then TestFlight 2.0 (9).
- **Next: Phase 2 (Spending, finished)**, then Phase 3 (Centre Board look), Phase 4 (App Store). Checklists in `Docs/Centre.md` → Release plan.
- **Before 2.0 (9) reaches testers:** the user must deploy the `FriendInvite` and `GroupRehost` record types to Production in CloudKit Console.

## The person you're working with

- Anvay. Builds in Xcode and also uses Claude in Xcode on the same files; Xcode can overwrite your edits with an older buffer, so re-read a file if an edit seems to have vanished.
- Writes fast with typos; wants plain, short answers. Tests on a real iPhone and in two simulators.
- **Commit only when asked**, with `git -c user.name=vay -c user.email=anvaykemkar123@gmail.com commit …`, ending the message with the Co-Authored-By trailer. **Push only when asked.**
- Never type passwords; they sign in to iCloud on simulators themselves.
- Contact: centreinfo@nonauthors.com. Team 8H6N82M36C, bundle `com.nonauthors.centre`, container `iCloud.com.nonauthors.centre`.

## Project setup

- Xcode project with folder-synchronised groups: new files in `Centre/` are picked up automatically. Nothing outside `Centre/` (e.g. `Docs/`, `Design/`, `Config/`) is in the app.
- iOS 27, Swift 5 mode, **default MainActor isolation**, member import visibility (import every module you use). Pure data types are `nonisolated`.
- Asset catalog generates colour symbols (`Color.centreGreen`); don't redeclare them.
- Tests: Swift Testing. 163 passing. SwiftData tests use `ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)`. `HomeCollege.defaults` is injectable so tests don't touch the app's saved college.
- **Payments database must stay local:** `ModelConfiguration(cloudKitDatabase: .none)`, or SwiftData tries to sync and crashes.
- Build and test:

```bash
xcodebuild -project Centre.xcodeproj -scheme Centre -destination 'platform=iOS Simulator,name=iPhone 18 Pro Max' test
```

## Layout

- `App/`: `CentreApp`, `RootTabView` (Spending | Bundles | Split).
- `DesignSystem/`: `CentreStyle.swift` (button styles, `.centreCard()`, `CentreRing`, …), `CentreChips.swift` (`CentreChip`, `FlowLayout`), `MemberAvatar.swift` (initials or photo).
- `Payments/`: App Intent, parsers; `Import/PaymentImportService.swift` is the single recording path. Shortcut input is untrusted (length limits, no future dates, coordinate checks). Notification text is not stored.
- `Location/`: `CentrePlaceCatalog` (49 CUHK places), `CentrePlaceMatcher`, `CampusMerchantAliases`, `ExpensePlaceAnnotation`, `LearnedMerchants`, `LearnedVendingMachines`, `PlaceReporter` (public DB), `AreaLookup` (off-campus "Near Mong Kok").
- `Split/`: `SplitModels` (change log), `SplitEngine` (maths), `SplitLedger` (replay, merges, renames, photos), `SplitStore` (one JSON file per group in Application Support/Split), `SplitSync` (CloudKit), `SplitFriends` (friends, re-host order).
- `Features/Split/`: Split home, group page, add/edit expense, `PeopleSearch` (the one way to add people), `NotOnCentre` (guest ⋯ menu), `FriendsView`, join with code, invite.
- `Features/Onboarding/`: setup flow (`OnboardingView`), `AboutYouView`, `ProfilePhoto`, `PermissionWarnings`.
- `Features/Overview/`: Spending, Control panel pieces (`MyCollegeView` holds the Split profile).
- `Features/Support/`: StoreKit 2 tips `centre.support.milktea/.lunch/.dinner`.
- `Admin/`, `Diagnostics/`: DEBUG-only (Admin Tools, Capture Log).
- `Config/Info.plist`: keys Xcode can't generate (`CKSharingSupported`, `remote-notification`).
- `Design/CentreBoard/`: the design board, one `.html` per screen; `README.md` is the build spec.

## How Split sync works (the tricky part)

- A group is local until someone invites. Then it becomes zone `Group-<id>` in the host's private DB, shared zone-wide (read-write via link). One `SplitChange` record per change (JSON payload, ≤32 KB, record name = change ID).
- Two `CKSyncEngine`s (private = hosted, shared = joined) plus direct `recordZoneChanges` fetches. `SplitSync.keepFresh()` fetches every 15 s while a Split screen is open (it keeps looping even before any group is in iCloud).
- **Join codes:** `JoinCode` records in the public DB (record name = code, field `url`).
- **Joining:** you're the member with your hidden iCloud ID, or you're added with your setup name, college and photo. No "Which one is you?".
- **Friends:** CloudKit can't add share participants by user record ID ("Share participant not found"), so a new group's link goes in a `FriendInvite` record (`to`, `url`) in the smallest shared zone you're both in. It's followed only if its creator is that friend, then deleted.
- **Changes:** `memberAdded`, `memberClaimed`, `memberMerged` (guest → person; `SplitLedger.applyMerges` moves expenses, shares, payments), `memberRenamed` (name only), `memberPhoto` (≤24 KB JPEG).
- **Re-hosting:** zone deleted or quota exceeded → `CloudInfo.lostAt`. Members on Centre take over in join order (`rehostOrder`; the candidate moves on each day). New link saved in a public `GroupRehost` record `Rehost-<groupID>-<oldHost>` (first save wins); others follow it.

## Design rules

- Follow the Centre Board: grey grouped background, white rounded cards, bold left-aligned titles, pill buttons, chips.
- Black (white in dark mode) for primary buttons and selected states; blue only for tappable text in settings-style lists; green for money owed to you and the logo; red for money you owe and delete. Money always has words, not only colour.
- No pop-up menu pickers: segmented control for 2–4 options, chips or a checkmark list for more.
- Don't copy other companies' illustrations. Animations respect Reduce Motion.

## Simulator tips

- Two signed-in simulators: iPhone 18 Pro Max `BBDA4165-368E-4ECB-BCF5-57CEF64AF6CF` (Anvay, Morningside) and iPhone 18 Pro `A7841785-BFED-4406-B61D-BB3C3300A84D` (Jay, United). Both iCloud accounts still have old test groups.
- The first tap after a screen change is often lost: tap a field, wait a second, then type.
- Record: `xcrun simctl io <id> recordVideo --codec=h264 --force file.mov`, stop with `pkill -INT -f recordVideo`.

## Open work (in order)

1. Test re-hosting and photos on two real iPhones; upload TestFlight 2.0 (9) (after the user deploys the schema).
2. Phase 2: "Split this" from a payment, budget counts your share only, places learning (3 answers → filled in), Help improve places for every type (rounded to ~10 m), Bundles, Recurring payments.
3. Phase 3: Centre Board look everywhere, design system first.
4. Phase 4: privacy policy, terms, privacy label, store listing, review notes, remove "beta".
5. Tidy: big files (`OnboardingView`, `ExpenseDetailView`, `PaymentImportService`); tests for `PlaceReporter`, learned places, `PermissionWarnings`.

## For the user to do

- CloudKit Console: deploy `FriendInvite` and `GroupRehost` to Production.
- App Store Connect: Paid Apps agreement and tip products (or remove Support Centre).
- Turn on Precise Location for Shortcuts (locations were ±100 m without it).
- Decide: Recurring payments and Quick Log free or Supporter perks.
