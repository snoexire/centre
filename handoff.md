# Centre handoff (5 Dec 2026)

Read this first. It replaces the 1 Dec Capture Log handoff (still in git history).
Last commit: `d815ad0`. Working tree clean except `Centre.storekit` (Xcode keeps touching it; leave it out of commits unless asked).

Full diary, code review and a one-line description of every file: Notion → Centre → "Dev Diary · 4 Dec 2026".
Task lists: Notion → Centre → "Release 1" and "Centre Split" (Centre Split Tasks). Feature idea: Notion → Centre → "Bundles".

## What Centre is
iOS expense tracker for Hong Kong students (CUHK). A Shortcut automation calls the App Intent **Record Payment in Centre** after each Apple Pay / Octopus-in-Wallet payment, passing the notification text, date and (optionally) location. Centre records it, guesses the place on campus, and tracks a monthly budget. Free, no account, no ads. Payments stay on the phone.

## The person you're working with
- Builds in Xcode, also uses Claude in Xcode on the same files. Xcode can overwrite your edits with an older buffer: ask them to save in Xcode before you edit, and re-read a file if an edit seems to have vanished.
- Writes quickly with typos; wants plain, short answers. Tests on a real iPhone and pastes build errors.
- Commits: they've approved committing after they confirm it builds/runs. Use the previous commit's author identity (`git -c user.name=... -c user.email=...`), the repo has no git identity set.
- Brand/contact: centreinfo@nonauthors.com (iCloud+ custom domain). Developer team 8H6N82M36C, bundle `com.nonauthors.centre`.

## Project setup
- Xcode project with folder-synchronised groups: new files in `Centre/` are picked up automatically. Project file is `Centre.xcodeproj/project.xcproj` (JSON-like).
- iOS deployment target 27.0, Swift 5 mode, **default MainActor isolation** (`SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`) and **member import visibility** (import every module you use, e.g. `CoreLocation`, `Combine`). Pure data/maths types are marked `nonisolated`.
- Asset catalog generates Swift symbols: a colour set `CentreGreen` already gives you `Color.centreGreen`. Don't declare your own (that caused "invalid redeclaration").
- Tests: Swift Testing (`@Test`, `#expect`). SwiftData tests use `ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)`.
- iCloud capability with CloudKit container `iCloud.com.nonauthors.centre` (`Centre/Centre.entitlements`).
- **The payments database must stay local.** `CentreDataStore` uses `ModelConfiguration(cloudKitDatabase: .none)`. Without it SwiftData tries to sync to iCloud and crashes on launch (non-optional attributes).

## Layout (short)
- `App/`: `CentreApp` (stores, launch tasks), `RootTabView` (Spending | Split tabs; tab bar black, content tinted blue).
- `DesignSystem/CentreStyle.swift`: the look. `centrePrimary` / `centreSmall` button styles, `.centreCard()`, `IconBadge`, `StepNumber`, `StepProgressBar`, `CircleBackButton`, `CentreRing` (logo drawn like the app icon, animatable) and `CentreMark` (logo in its tile).
- `Payments/`: intent, routers, parsers; `Import/PaymentImportService.swift` is the single recording path (Shortcut and Payment Simulator both use it). Shortcut input is untrusted: length limits, no future dates, coordinate checks. Raw notification text is not stored.
- Off-campus payments: `CentreExpense.areaName` ("Mong Kok"), looked up once with Apple Maps (`AreaLookup.fillArea`) and shown as "Near Mong Kok" under the title. Octopus's "Octopus purchase" is replaced by the place once one is chosen (`ExpensePlaceAnnotation.isUnnamed`).
- `Location/`: `CentrePlaceCatalog` (49 CUHK places from OpenStreetMap + CUHK lists, student names like "Morningside Canteen", "Ebeneezer's"; My college), `CentrePlaceMatcher`, `CampusMerchantAliases` (FOTD, Social Corner, IVM with refunded HK$1 hold, Ebeneezer's, Keeta), `ExpensePlaceAnnotation` (short names "Social Corner · Morningside Café"), `LearnedMerchants`, `LearnedVendingMachines`, `PlaceReporter`.
- `Split/`: `SplitModels` (change log), `SplitEngine` (maths), `SplitLedger` (replay + conflict rules), `SplitStore` (one JSON file per group in Application Support/Split). `Features/Split/`: Split tab, group page, add/edit expense.
- `Features/Onboarding/`: startup flow (v3 design), permission state, `PermissionWarnings` (shown in Control panel and Payment Setup). `AboutYouView` (Board › SetupAboutYou): name, "Are you a CUHK student?" Yes/No, college chips; step after the automation step, and shown once to people who set up before it existed. Chips: `DesignSystem/CentreChips.swift` (`CentreChip`, `FlowLayout`).
- `Features/Support/`: StoreKit 2 tips `centre.support.milktea/.lunch/.dinner` (test file `Centre.storekit`).
- `Admin/`: DEBUG-only tools, `AdminToolsView` (Payment Simulator, sample data, cleanup, current location).
- `Diagnostics/`: the Capture Log (notification text and precise locations). Records only in DEBUG builds (`CaptureLogFeature`); never in TestFlight or the App Store.
- `Config/Info.plist`: Info.plist keys Xcode can't generate (`CKSharingSupported`, `remote-notification`). Kept outside `Centre/` because everything in that synced folder is copied into the app.
- `Docs/Archive/`: old Codex handoffs and the Beta 1 review/checklist, kept for history. Nothing in `Docs/` may be added to the app target.
- `Design/Centre Onboarding v3.html`: the design reference the whole app should follow.

## Design rules (from the user)
- Follow `Design/Centre Onboarding v3.html`: grey grouped background, white rounded cards, bold left-aligned titles, pill buttons, round tinted icons.
- App colour: **Apple blue** (AccentColor). Black looked bad in places. Tab bar is black.
- Green (`Color.centreGreen`) only for small things: logo, rings, "View breakdown", "See all". Not everywhere.
- Spending tab icon: `CentreGlyph` (logo, joined ring, hollow dot). Split tab icon: `SplitGlyph` (torn banknote).
- Don't copy other companies' illustrations (a Wise-like ribbon art was removed for that).
- Animations respect Reduce Motion.

## Decisions already made
- Split is in **Release 1**; free for everyone; its own tab; FPS details set once in Control panel; budget will show both your share and what's owed back.
- SwiftData can't do CKShare, so Split sharing uses CloudKit directly (`Split/SplitSync.swift`, 6 Dec): a group is local until someone taps Invite; then it becomes a zone `Group-<id>` in the host's private DB, shared zone-wide (read-write via link), one `SplitChange` record per log change (payload = JSON). Two `CKSyncEngine`s (private = hosted, shared = joined), state in `Application Support/Split/sync-*.state`; pushes + fetch on foreground. Join codes = `JoinCode` records in the public DB (record name = code, field `url`). Links open via `CentreSceneDelegate` (`CKSharingSupported` + `remote-notification` in `Config/Info.plist`). After joining, "Which one is you?" claims a guest (`memberClaimed`) or adds you. Leaving a shared group is local. Pairs (one-person splits, `SplitGroup.isPair`) show under People. Tested on two simulators with two Apple IDs; schema deployed to Production 6 Dec. Incoming records are checked (32 KB max, record name = change ID, zone = group) and a change can't replace its group. **Friends (6 Dec):** friends come from your groups, keyed by hidden iCloud ID (`Split/SplitFriends.swift`; the host of a joined group is its zone owner). A guest with a friend's name is treated as that friend. Adding a friend on Centre to a group of yours shares it automatically: CloudKit can't add share participants by user record ID ("Share participant not found"), so the group's link goes in a `FriendInvite` record (`to`, `url`) in the smallest shared zone you're both in; their Centre accepts it only if the record's creator and the share's owner are that friend, then picks the member with its own ID as "me". **Joining (6 Dec, later):** anyone in a group can share its link/code (`SplitSync.link(for:)` reads the host's share for joined groups). Joining never asks "Which one is you?": you're the member with your hidden ID, or you're added with your setup name and college. A guest who turns out to be someone who joined is merged from the guest's ⋯ menu ("Leo joined as…" → person → confirm): `memberMerged` change, `SplitLedger.applyMerges` moves expenses/shares/payments; only guests can be merged. Members carry `college` (shown under their name). **Adding people** is one component everywhere (`Features/Split/PeopleSearch.swift`): a search over your friends; a new person is a separate "Add “X”" row, "Add a different “X”" when the name exists, and Return picks an exact match, so duplicates only happen on purpose. "You" is the name from setup (Control panel › Split profile), not editable per group. **Deploy the `FriendInvite` record type to Production before shipping.**
- Startup flow: no Skip on permissions, no test-payment step.
- Learned places are **sent automatically** to the CloudKit **public** database (`PlaceReporter`): record types `LearnedMerchant` (name, group, service, appVersion) and `VendingMachine` (group, location, appVersion). Never amounts/dates/cards/payments. On by default, switch "Help improve places" in Control panel; in-app privacy text and the onboarding legal screen say so. Email sharing was removed. Note: CloudKit private data is NOT visible to the developer; only the public DB is.

## Open work (priority order)
1. **UI overhaul:** spec in Notion → Centre → "UI overhaul plan". Mockups: **`Design/CentreBoard/`** (README.md = build spec, one .html per screen; live board https://claude.ai/artifact/Q9hG66XtAnkSfPjmqx3QUk) (colours, type, components, and Spending, Bundles, Split, group page, add expense, add people, Control panel, My college; each has a Dark switch). New Split tab icon already in `SplitGlyph.imageset` (torn note, half coin each side; uncommitted). Mockups first, then build design system → screens, screenshot after each. Decided: blue only in settings-style lists (black elsewhere); tabs Spending | Bundles | Split; currencies show original + estimate in group currency at that day's saved rate; Archive → Leave group (only when settled). Fix Split icon (one circle torn into two semicircles). Control panel: drop Payments header, Run Setup Again → Admin Tools, Capture Log out of release, no Forget learned places, no menu pickers.
2. Before release (from the code review):
   - Update Notion Privacy Policy and the App Store privacy label (learned places are sent).
   - Round vending machine coordinates (~10 m) in `PlaceReporter` before sending.
   - CloudKit Console: add a queryable `recordName` index for both record types; Deploy Schema Changes to Production.
   - Confirm the automation demo wording (Notify When Run, Run Immediately) against a real iPhone.
3. Tests missing for `SplitStore`, `PlaceReporter`, `LearnedMerchants/LearnedVendingMachines.unsent/markSent`, `PermissionWarnings`.
4. `SplitStore.load()` silently skips unreadable group files and `lastError` is never shown; "Paid" can only record the full amount.
5. Next features: "Split this" from a payment (swipe + prompt over HK$300), then Bundles (swipe/Select, hold-and-gather animation, link to a Split group). Spec on the Notion Bundles page.
6. Split phase 2: CloudKit sharing. **Built 6 Dec except re-hosting, Friends list, `memberRenamed` and pictures.** **Plan: Notion → Centre → Centre Split → "Split: adding friends (plan)".** Summary: everyone has a name + picture (Apple Contacts-style initials, photo or Memoji); hidden ID = the iCloud user record ID, never shown. No group admins. Join by a short code (6 chars, unambiguous alphabet, shown `K7Q-2MX`, typed in Split → Join with code) or the group's iCloud share link (no domain for now; an optional short link on our own domain can come later). Code → CKShare URL lives in the public DB as a `JoinCode` record (record name = code, no queryable index). Hosting: the group lives in one member's iCloud (creator first, then join order); every member keeps a full local copy. If the host's save fails with quota exceeded, they leave, or the group is unreachable, the next member silently re-hosts from their copy, re-shares and updates JoinCode; others rejoin in the background (change log merge is idempotent by ID). No alerts at all, except when creating a group fails for lack of iCloud storage: "Oops, looks like you don't have enough iCloud storage to create a group." Apps can't read anyone's free iCloud space, so "most storage" is approximated by moving on when a save fails. Also a remembered Friends list (add by hidden ID + auto-accepted invite; test on two iPhones first). Guests claim their name with "That's me". Same names: anyone in a group can rename anyone in that group (`memberRenamed` change). Not doing: phone/email/contacts lookup, #tags, QR, Nearby, admins.
7. Tidy: big files (OnboardingView ~810 lines, ExpenseDetailView ~740, PaymentImportService ~745); old handoff docs in the repo root.

## For the user to do
- App Store Connect: tip products and Paid Apps agreement; select `Centre.storekit` in the scheme for local testing.
- Turn on Precise Location for Shortcuts (Shortcut locations were ±100 m).
