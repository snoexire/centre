# Centre handoff (14 Dec 2026)

Read this first. It replaces the 8 Dec handoff (in git history).

- **What Centre is, every feature, and the full roadmap:** [`Docs/Centre.md`](Docs/Centre.md) (with the Places screens in `Docs/images/`).
- **Plans and task lists:** Notion → Centre ("Release plan: Centre 1.0" is the current plan).
- **Last commits (on `main`, not pushed):** `18fa2e6` Octopus/vending spot learning + place code merged, `df28c86` merchant learning needs 3 matching answers, `9bec140` budget counts only your share of split payments, `53c8140` multi-currency. TestFlight 2.0 (9) is uploaded.
- **Uncommitted on purpose:** `Centre.storekit` (Xcode keeps touching it), `Design/CUHK-places.xlsx` (the college places data), `Design/split-joining-demo.mp4`, `tasks/` (`next.md` = last Codex brief + report; `learn-3x-brief.md`, `back-tap-brief.md` = old briefs).
- Branch `codex/learn-3x` is merged into `main` (fast-forward); safe to delete.
- **Back Tap (AlipayHK, WeChat Pay) is NOT in Launch 1.** It lives only on branch `codex/back-tap` (`cf4e1a2`); don't merge it.

## Where things stand

**Launch 1 scope (decided 14 Dec):** automatic recording (Apple Pay, Octopus), manual add, multi-currency, budget, Bundles, Split, the CUHK college tier, Centre Board look everywhere. **Out:** Recurring payments (moved to 1.1 on 14 Dec), AlipayHK/WeChat Pay Back Tap, Support Centre tips and any profile-photo perk (hide the tips; payments are on hold for legal reasons), widgets (Launch 2), Quick Log, receipt scanning, the HK$300 "Split this?" prompt (dropped; swipe-to-split stays), crowd agreement on places (2–3 people confirm a spot; later).

**Done this session:**
- **Multi-currency.** `CentreExpense` keeps `amountInCents` as the HK$ figure (budgets, bundles, totals unchanged) plus `originalAmountMinor`, `originalCurrency`, `rateToHKD`. Add/Edit expense has a currency picker (`CurrencyPickerSheet`) with a live "About HK$…" line, a numbers-only amount field and "Who did you pay?". `CardNotificationParser.parseForeignAmount` reads "¥1,200", "JPY 1,200" etc.; the payment is saved in that currency with HK$ 0 until `ForeignRates.fillWaiting` gets the day's rate (runs at launch and when the app becomes active). Octopus parser is still HK$ only.
- **Budget share.** `BudgetShare` + `CentreExpense.countedCents(store)`: Spending total, breakdown and list total count only your share of a split payment (`SplitSummary.totalCents` added).
- **Place learning, one system: `Location/LearnedPlaces.swift`** (replaces `LearnedMerchants` + `LearnedVendingMachines`). **Read [`Docs/Places.md`](Docs/Places.md) before touching places** (what each file does, what to change where).
  - By card name (Codex built, reviewed): confirmed at 3 votes → filled in. A different answer costs the old one 1 vote; confirmed stays until 0. Edit expense teaches the name only when the place changed.
  - By spot (Octopus, vending, any location ≤50 m): taps within 25 m = one spot, pin = median of last 20 taps. Confirmed (3) with 2/3 of votes → listed first in "What was it for?"; 10 votes + 80% → filled in when the payment arrives. A spot becomes a pin only once confirmed (one wrong tap never adds a pin).
  - One UserDefaults key `centre.learnedPlaces`; old keys migrate once (old entries count as confirmed). `PlaceReporter` uploads confirmed card names and vending spots only (no new CloudKit types).
  - Merged duplicates: `CentrePlaceChoice` (group+service), `ExpensePlaceAnnotation` is the only "NA — Canteen" reader, `CentrePlaceMatcher.usableLocation/isMatch` used by the detail screen and Capture Log, `CentrePlaceCatalog.allPlaces`.
- Tested in the simulator: multi-currency (picker, yen save, list, detail, edit) and spot learning (3 vending answers at SHHO Café → listed first). 221 tests pass. Not tried in the app: fill-in at 10, migration of old data, live CloudKit upload. The BBDA simulator's three HK$62 test Octopus payments are now SHHO vending.

## Known gaps
- Suica notification format is a guess; capture a real one with the Capture Log and check the parser.
- Cards to record screen may still show a foreign payment's amount as HK$.
- Offline error ("Couldn't get today's rate") not tried; foreign payment via the Shortcut not tried on a phone.
- "What was it?" chips on Edit expense are hard-coded (Canteen, Laundry, Air conditioning, Vending machine).
- The "What was it for?" college list shows only near a campus pin, a confirmed spot or a known alias (off campus gets Food, Groceries, …); off-campus places aren't learned.
- Edit expense can't teach a spot (the draft has no location).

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
- Tests: Swift Testing. 221 passing (xcodebuild's "Executed 0 tests" is XCTest; read the "Test run with N tests" line). SwiftData tests use `ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)`. `HomeCollege.defaults` is injectable so tests don't touch the app's saved college.
- **Payments database must stay local:** `ModelConfiguration(cloudKitDatabase: .none)`, or SwiftData tries to sync and crashes.
- Build and test:

```bash
xcodebuild -project Centre.xcodeproj -scheme Centre -destination 'platform=iOS Simulator,name=iPhone 18 Pro Max' test
```

## Layout

- `App/`: `CentreApp`, `RootTabView` (Spending | Bundles | Split).
- `DesignSystem/`: `CentreStyle.swift` (button styles, `.centreCard()`, `CentreRing`, …), `CentreChips.swift` (`CentreChip`, `FlowLayout`), `MemberAvatar.swift` (initials or photo).
- `Payments/`: App Intent, parsers; `Import/PaymentImportService.swift` is the single recording path. Shortcut input is untrusted (length limits, no future dates, coordinate checks). Notification text is not stored.
- `Location/`: `CentrePlaceCatalog` (49 CUHK places), `CentrePlaceMatcher`, `CampusMerchantAliases`, `ExpensePlaceAnnotation`, `LearnedPlaces`, `PlaceReporter` (public DB); guide in `Docs/Places.md`, `AreaLookup` (off-campus "Near Mong Kok").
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

1. **Place learning: done** (card names + spots). Crowd agreement (other people's answers) is after launch; uploads already exist for it.
2. **Finish Bundles:** fly-in stack in hold-and-gather, and link a bundle to a Split group (model has `splitGroupID`, no UI).
3. **College tier:** one pin per college (middle of the main building; the user only knows Morningside's exact spots). Laundry offered in every college. Everything else (air-con, electricity, other charges) under **College bills**. Vending machine option offered in every college without a known pin. Offered by home college, not by location. Chung Chi stays one entry. I-House and postgraduate halls get one pin each. Add an Electricity/bills service; fill the catalog from `Design/CUHK-places.xlsx`; rename/delete shops last (the user does that).
4. **Recurring payments: moved to 1.1** (nothing built). Suggest v1 = manual subscriptions with reminders; auto-detecting repeats later.
5. **Centre Board look everywhere,** design system first, then dark mode.
6. **App Store:** hide Support Centre, privacy policy and terms (the user does these last), privacy label, listing, review notes, remove "beta". CloudKit schema: deployed to Production 14 Dec; any new record type or field needs another deploy.
7. Tidy: big files (`OnboardingView`, `ExpenseDetailView`, `PaymentImportService`); tests for `PlaceReporter`, `PermissionWarnings`.

## For the user to do

- **CloudKit Console:** schema deployed to Production on 14 Dec (SplitChange, JoinCode, FriendInvite, GroupRehost, LearnedMerchant, VendingMachine). Redeploy after any new type or field; Production fields can never be deleted.
- Capture a real Suica notification (Capture Log) for the parser.
- Test re-hosting on two real iPhones.
- Turn on Precise Location for Shortcuts.
- Rename and delete shops in the places list at the end.
