# Centre handoff (19 Dec 2026)

Read this first. It replaces the 15 Dec handoff (in git history).

- **What Centre is, every feature, and the full roadmap:** [`Docs/Centre.md`](Docs/Centre.md) (with the Places screens in `Docs/images/`).
- **Plans and task lists:** Notion → Centre. "Release plan: Centre 1.0" was ticked against the code on 15 Dec. "Supporter plan" (new, 15 Dec) has the free vs supporter split.
- **Last commits on `main` (4 ahead of GitHub, not pushed):** `22ee4ea` past picks first in shop picker, `e1b2148` Google paying places only, `619a821` non-shops out of Apple Maps, `f91a8f6` type an unlisted shop. Pushed before that: `4978efc` accent-insensitive shop merge.
- **Uncommitted, to commit when asked:** greyscale card colours (`WalletCard`, `CardSetupView`, `PaymentSourcesView`, `SpendingScreenTests`), the `OverturePlacesTests` fix, and the earlier places work (`SharedShops`, `NearbyShops`, proxy, docs).
- **Uncommitted on purpose:** `Centre.storekit` (Xcode keeps touching it), `Design/demo/`, `Design/split-joining-demo.mp4`, `tasks/` (`next.md` = brief 2c + Codex report; `places-2b-brief.md`).
- Old branches, all merged or superseded, safe to delete: `codex/back-tap`, `codex/overture-places` (+ its worktree `~/.codex/worktrees/overture-places`), `codex/places-app`, `codex/places-proxy`.

## Where things stand

**Done 19 Dec:**
- **Centre stays free (decided 19 Dec):** the user is on an HK student visa, which likely bars running a paid business. No purchases, tips or subscriptions until that changes (e.g. after graduation on IANG). Tip code stays in, off (`SupportCentreView.isAvailable = false`); don't create the IAPs in App Store Connect.
- **Card colours free for everyone:** 6 greys (black, charcoal, slate, grey, silver, white), dark text on the 3 light ones. Old colours re-saved once as nearest grey (graphite→black, navy/forest/plum→charcoal). Auto colours: black, slate, silver. Not looked at in the simulator yet.
- **Flaky test fixed:** `OverturePlacesTests` ordering failed ~1 in 3 full runs because CLLocation distances differ by ~1e-5 m between parallel calls; it now compares ids.
- Tests: 362 passing.

**Done 16–18 Dec (version 3.0 (11), ready for friends' TestFlight):**
- **Places proxy live:** https://centre-places-proxy.nonauthors.workers.dev (Cloudflare Worker, `Server/places-proxy`). Google Places (New) `searchNearby`, up to 20 places. Limits 5,000/month, 170/day, 20/device, 60/IP (Durable Object `Limits`). Secrets `GOOGLE_PLACES_KEY`, `HASH_SALT` set by the user. Uses `redirect: "manual"` (the `"error"` value needs a compat flag that breaks local tests). URL is the `CENTRE_PLACES_PROXY_URL` build setting → Info.plist. Deploy needs `export PATH=/opt/homebrew/opt/node@24/bin:$PATH`.
- **Shop names (decided):** Google picks which shops show; each takes a **kept name** from a matching Apple Maps or Overture shop (≤80 m + `MerchantNameMatcher.sameShop`) or a brand name, which may be saved and shared. A Google-only name stays on the phone (only `googlePlaceID` saved). Extra Apple/Overture shops added only if Google gave ≥15 or is down. Non-shops dropped (`ShopCategory.isShop`), shops with a category first. Code: `NearbyShops`, `NearbyShop`, `PlaceFill`, `ShopCategory`.
- **Overture shop list (Codex):** `Centre/Resources/HKPlaces.sqlite` (57,727 HK shops, CDLA-Permissive-2.0, credited in Terms), read by `OverturePlaces`.
- **New shop picker:** 3 nearest rows (placeholders while loading), "See all N nearby" searchable sheet with category chips (`NearbyShopsSheet`), "Google Maps" credit.
- **Screen payment setup:** separate flow for AlipayHK, WeChat Pay, bank transfers (`Features/PaymentSetup/ScreenPaymentSetup*`), 4 pages, one-tap shortcut install (`CentreShortcut.screenInstallURL`), live "try it" check. Also an `otherPayments` step in onboarding.
- Tests: 340 passing.

**Launch moved to February (decided 15 Dec)** so 1.0 works all over Hong Kong, not only CUHK. Plan: **TestFlight for CUHK friends 22 Dec** with what's built now (phone-test first) → build **places all over HK** 26 Dec to 23 Jan → final TestFlight + fixes 24–31 Jan → submit early Feb → **App Store target 9 Feb 2027** (manual release). App Store prep (beta wording, privacy label, listing) moves to late Jan. The 2 Jan date is gone.

**Supporter (decided 15 Dec, not in 1.0; on hold while Centre stays free, see 19 Dec; card colours are now free):** recording, totals, history, export and Split stay free; supporters get fun/customization/power tools (Watch-style bubbles, MTR lines, icons, all widgets, recurring alerts + cancel helper, "Early access" not "beta"). Must be non-consumable or subscription (tips can't unlock features). Recurring detection suggested free. Details in Notion "Supporter plan".

**Launch 1 scope (decided 14 Dec; HK-wide places added 15 Dec):** automatic recording (Apple Pay, Octopus), manual add, multi-currency, budget, Bundles, Split, the CUHK college tier, Top-ups, **Back Tap screen payments (moved in 15 Dec)**, Centre Board look everywhere. **Out:** Recurring payments (1.1), Support Centre tips and any profile-photo perk (hidden; payments on hold for legal reasons), widgets (Launch 2), Quick Log, receipt scanning, the HK$300 "Split this?" prompt, crowd agreement on places.

**Done 15 Dec (later session, Claude via Opus subagents):**
- Centre Board look on Breakdown (bubbles only bob now; split into `MonthlyBreakdownView+Bubbles`), Bundles (left-aligned bundle header, inset lists), Split chooser (split into `SplitPaymentSheet+Chooser`; some `private` dropped), Add people (left-aligned invite card, green "Added"). Control panel, My college already matched.
- Dark mode checked in the simulator on 16 screens; only New Bundle editor needed a fix. Not checked: a bundle's page, the card list (no data).
- **Freeze fixed:** empty Cards to record → "Payment Setup" froze (render loop at 100% CPU when Cards to record is pushed from a list). Now a Button + `.navigationDestination` pushing a property-less `PaymentSetupDestination`; from Payment Setup it `dismiss()`es instead (`returnsToPaymentSetup`). Relies on SwiftUI internals; value-based navigation at the stack root would be sturdier (after launch).
- Payment Setup Shortcut buttons no longer cut off (`.fixedSize` on the top row, padding for large text).

**Done 14–15 Dec:**
- **Add expense redesign** (`ExpenseCategoryTiles`, `ExpenseEditor`): round tinted category icons, 4 per row, 7 common + More (a hidden selected category shows in the More spot). Paid with = Octopus, Credit card, Cash + More…. Edit expense uses the same screen. User wanted colour, not monochrome.
- **Top-up category (on `main`):** money moved into your own wallet. `countedCents` = 0, left out of totals, breakdown, place ranking and budget average; cyan plus, under More. Card payment whose merchant is exactly "Octopus", contains "Octopus Card…", or 八達通 → Top-up, no location, no place/brand learning (`TopUpMerchants`). Octopus's own fares/purchases still count. A real card top-up shows merchant "Octopus", Credit card.
- **CloudKit schema deployed to Production** (14 Dec).
- **Tidy-up (15 Dec, Codex, pure moves):** `CentreTests.swift` split into one file per suite plus `TestFixtures.swift`. `BundleViews.swift` split into one file per type; `ExpenseEditor`, `ContentView`, `GroupDetailView` split into `Type+Topic.swift` extensions (`private` dropped where needed). All under 300 lines; checked in the simulator.
- **Back Tap (on `main`, Release 1):** Shortcut = Take Screenshot → Extract Text from Image → **Record Payment from Screen** (Centre), run by **Action Button** (15 Pro+) or **Back Tap**. Control Center doesn't work (it covers the screen). Setup guide in Payment setup.
  - `ScreenPaymentParser` is general, not per app: needs a success word; HK$ amount before or after the number ("HKD 1.00", "10.00 HKD"), skipping balance/fee/discount lines; payee from Payee/To/Merchant/"Sent to", masked "(TSUI, C** T***)" and trailing "(…)" dropped, labels read as a column handled; app = first one named on screen (AlipayHK also by its own wording, since its success screen doesn't say "AlipayHK"); bank + FPS → FPS; the screen's own date ("14/12/26 17:46:24", "14 Dec 2026 / 19:55 HKT") and transaction number.
  - `PaymentImportService+Screen`: success screen + same payment from history saved once (amount + app + name within 10 min, or same transaction number). **Screen payments never save a location** (may be read later/elsewhere). Taps on non-payment screens do nothing, silently.
  - **Learn-once top-ups** (`TopUpPayees`): setting a payment to Top-up in Edit expense remembers the payee (any order/case); later screen payments to that name → Top-up. Name matching on the setup name was rejected (nicknames vs legal names).
  - Older payments say their date in the "Recorded" notification ("· 12 Nov"). A November transfer captured from history correctly lands in November.
  - Tested on Anvay's iPhone with real AlipayHK (both screens) and HSBC confirmation screens; all three triggers checked except Control Center.
- Tests: 280 on `main`, all passing.

## Known gaps
- **HSBC sends a notification for outgoing FPS** ("Your FPS transfer is completed… We've debited HKD10.00 … to payee account … 'KEMKAR, A****…'"), so HSBC could record automatically like Octopus. Not built; capture the full text with the Capture Log first. If built, de-duplicate against screen payments.
- AlipayHK sends no payment notification, so Back Tap/Action Button is the only way. Screenshot-scanning (read new screenshots when Centre opens; needs Photos access) was proposed, not built.
- Back Tap "Remarks" (e.g. "Centre test") isn't saved (no note field on `CentreExpense`).
- "HKD balance" counts as AlipayHK wording; a WeChat Pay or bank screen using it would be misnamed. Only made-up WeChat/PayMe/Chinese screens are tested.
- Suica notification format is a guess; capture a real one with the Capture Log.
- Cards to record screen may still show a foreign payment's amount as HK$. Offline rate error and foreign payment via the Shortcut not tried on a phone.
- "What was it?" chips on Edit expense and the detail screen's category list (`ExpenseDetailView.swift:54`) are hard-coded; no Top-up there.
- Off-campus places aren't learned; Edit expense can't teach a spot.
- **Privacy:** `PlaceReporter` sends exact coordinates on purpose (decided 15 Dec; docs updated). App Store privacy label must list Precise Location if the public place report counts as collected data.
- Bundles hold-and-gather animation never built. Add people doesn't show the join code inline (board does). New-card sheet has no Done button.
- None of the 15 Dec UI changes tried on the real iPhone yet.
- **Not checked anywhere:** the onboarding `otherPayments` step (existing users skip onboarding; second simulator won't boot, Mac low on memory). One-tap shortcut install and the real double-tap only on a phone.
- Still say supporters pick card colours: comment in `SupportCentreView.swift:8`, `Design/CentreBoard/README.md:39`. Green "Recording" dot is low-contrast on light grey cards.
- Off campus, Apple/Overture match only ~50% of Google shops, so many picks stay Google-only (phone-only names).

## The person you're working with

- Anvay. Builds in Xcode and also uses Claude in Xcode on the same files; Xcode can overwrite your edits with an older buffer, so re-read a file if an edit seems to have vanished.
- Writes fast with typos; wants plain, short answers. Tests on a real iPhone 16 Pro (UDID `00008140-001E78112684801C`; `devicectl` often can't reach it, so they run from Xcode) and in two simulators.
- Wants things to "just happen": no extra taps, no visible AI.
- **UI changes go to a subagent on Opus, medium effort** (after task-router and the Claude/Codex choice). Likes visual summaries.
- **Commit only when asked**, with `git -c user.name=vay -c user.email=anvaykemkar123@gmail.com commit …`, ending the message with the Co-Authored-By trailer. **Push only when asked.**
- Never type passwords; they sign in to iCloud on simulators themselves.
- Contact: centreinfo@nonauthors.com. Team 8H6N82M36C, bundle `com.nonauthors.centre`, container `iCloud.com.nonauthors.centre`.

## Project setup

- Xcode project with folder-synchronised groups: new files in `Centre/` are picked up automatically. Nothing outside `Centre/` (e.g. `Docs/`, `Design/`, `Config/`) is in the app.
- iOS 27, Swift 5 mode, **default MainActor isolation**, member import visibility (import every module you use). Pure data types are `nonisolated`.
- Asset catalog generates colour symbols (`Color.centreGreen`); don't redeclare them.
- Tests: Swift Testing, one file per feature in `CentreTests/` (shared fixtures in `TestFixtures.swift`). 362 passing (xcodebuild's "Executed 0 tests" is XCTest; read the "Test run with N tests" line). SwiftData tests use `ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)`. `HomeCollege.defaults` is injectable so tests don't touch the app's saved college.
- **Payments database must stay local:** `ModelConfiguration(cloudKitDatabase: .none)`, or SwiftData tries to sync and crashes.
- Build and test:

```bash
xcodebuild -project Centre.xcodeproj -scheme Centre -destination 'platform=iOS Simulator,id=BBDA4165-368E-4ECB-BCF5-57CEF64AF6CF' test
```

Use the simulator ID: two simulators are named "iPhone 18 Pro Max", so the name no longer matches.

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

**Next session: bring the code to corporate level, in this order** (scorecard 15 Dec: structure 9, tests 8, view split 7, DI 4, tooling 3, localisation 2):
- **A. Automatic checks:** add SwiftLint, and make Xcode Cloud run the tests on every PR.
- **B. Swappable parts:** inject instead of `.shared` for `SplitSync`, `ExchangeRates`, `CaptureLogStore`, `CentreNotificationRouter` (protocols, so tests and previews can use fakes).
- **C. Localisation:** move UI text into a String Catalog (`.xcstrings`); also fix the hard-coded `"HKD"` in `ForeignRates.swift:18`.

A–C can now fit before the February launch (good time: during or after the HK-wide work). For launch, in order:
1. **Phone test 3.0 (11):** fresh install → onboarding `otherPayments` step, one-tap shortcut install + double-tap, shop picker with real payments, plus the 15 Dec UI changes.
2. **Check Top-up on the phone:** card top-up to Octopus shows as Top-up, totals unchanged; pick Top-up by hand.
3. **Centre Board leftovers:** dark-check a bundle's page and the card list with data; decide on the Budget button and indigo Split colour.
4. **App Store:** privacy policy and terms (the user does these last), privacy label, listing, review notes, and **remove "beta" text at the same time** (Beta Terms screen in `TermsAndPrivacyView.swift`, "Contact the beta owner" in `PaymentSetupView.swift`, "Early beta features" in `SupportCentreView.swift`). Apple rejects apps calling themselves beta.
5. **Back Tap follow-up:** update `Docs/Centre.md` (still says Back Tap is out); test learn-once top-ups on the phone; HSBC notification recording.
6. Tidy: remaining big files (`OnboardingView`, `ExpenseDetailView`, `PaymentImportService`, `SplitSync`, `CentrePlaceCatalog`, `LearnedPlaces`, Split sheets).
7. **Recurring payments: 1.1** (nothing built). Suggest v1 = manual subscriptions with reminders.
8. **Places all over Hong Kong:** briefs 1, 2 and the Overture list are done (see top). Left: Centre places by area (public CloudKit), travel ("Paid in Japan", looser matching abroad), HK/worldwide wording, privacy label for Google. Google terms: never store Google names; place IDs forever, coordinates 30 days.

## For the user to do

- **Google Cloud:** Billing → Activate full account (free), daily SearchNearby quota 170, US$5 budget alert.

- **CloudKit Console:** schema deployed to Production on 14 Dec (SplitChange, JoinCode, FriendInvite, GroupRehost, LearnedMerchant, VendingMachine). Redeploy after any new type or field; Production fields can never be deleted.
- Screenshot an Octopus card top-up notification and the full HSBC FPS notification (Capture Log).
- Capture MTR ride notifications (Capture Log): do they name stations / include the Octopus balance? Decides the MTR-lines perk and low-balance warning.
- Capture a real Suica notification (Capture Log) for the parser.
- Test re-hosting on two real iPhones.
- Turn on Precise Location for Shortcuts.
- Rename and delete shops in the places list at the end.
