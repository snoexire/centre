# Centre

**Your Wallet payments, recorded.** Centre is an iPhone expense tracker for students in Hong Kong, built first for CUHK. A few seconds after you pay with Apple Pay or Octopus in Wallet, Centre records the payment, works out where it was, and tracks it against your monthly budget. Split shares costs with friends through iCloud.

Free, no account, no ads. Your payments stay on your iPhone.

- **Status (8 Dec 2026):** Beta 2.0 (8) on TestFlight. Split phase 1 is committed (`80e48e8`) and not yet uploaded.
- **Bundle ID:** `com.nonauthors.centre`. Contact: centreinfo@nonauthors.com.
- **Plans live in Notion** (page "Centre"). This file gathers them in one place. The engineering handoff is [`handoff.md`](../handoff.md).

---

## Contents

1. [How Centre works](#how-centre-works)
2. [What's built today](#whats-built-today)
3. [Split with friends](#split-with-friends)
4. [Places: learning what you bought, and helping everyone](#places-learning-what-you-bought-and-helping-everyone)
5. [Release plan to 1.0](#release-plan-to-10)
6. [Planned features](#planned-features)
7. [After 1.0](#after-10)
8. [Privacy model](#privacy-model)
9. [Money: Support Centre](#money-support-centre)
10. [Design](#design)
11. [Decisions](#decisions)
12. [Notion pages](#notion-pages)

---

## How Centre works

1. You pay with Apple Pay or Octopus in Wallet.
2. A Shortcuts automation ("When I tap any card") runs the **Record Payment in Centre** shortcut. It passes the payment notification text, the time and (optionally) your location to Centre's App Intent.
3. Centre reads the amount and merchant, guesses the place (on campus from its list of 49 CUHK places; off campus from Apple Maps, shown as "Near Mong Kok"), and saves it on the iPhone.
4. A notification appears a few seconds later: "Recorded HK$38.00 · New Asia Canteen", with how much of your budget is used.

**Works:** Apple Pay, Octopus in Wallet. **With Back Tap or the Action Button:** AlipayHK, WeChat Pay HK and bank transfers (FPS), from the app's success screen (see below). **Not recorded automatically:** a physical Octopus card, cash (add these by hand).

### Screen payments with Back Tap (Release 1)

Moved into Release 1 on 15 Dec 2026. Wallet automations only fire for Apple Pay, iOS doesn't let apps read other apps' notifications, and AlipayHK sends no payment notification. So:

1. Pay in AlipayHK, WeChat Pay HK or a bank app; the "successful" screen is showing.
2. Double-tap the back of the iPhone (Back Tap) or press the Action Button (iPhone 15 Pro or later). A second shortcut takes a screenshot, reads its text on the iPhone, and passes the text to Centre's **Record Payment from Screen**.
3. Centre picks out the amount, who you paid, the app and the screen's own date, and records it like an Apple Pay payment.

- The setup guide is in Payment Setup. Running it from Control Center doesn't work, because Control Center covers the screen.
- The screenshot never goes into Photos and never reaches Centre; Centre never asks for Photos access.
- Needs a success word plus an HK$ amount. On any other screen it does nothing, silently.
- A bank transfer with FPS is recorded as FPS. The success screen and the same payment opened from history are saved once.
- Screen payments never save a location: the screen may be read later or somewhere else.
- Mark a payment to your own account as Top-up once, and later payments to that name become Top-ups.
- Tested on a real iPhone with AlipayHK and HSBC screens.

### Setup (6 steps)

Welcome → Before you start (privacy and terms) → Allow Centre (notifications, location) → Add the shortcut → Turn on the automation → **About you** (name, photo, "Are you a CUHK student?", college or hall) → You're all set.

About you decides two things: your name in Split groups, and where laundry and air-con are offered (they're in your college or hall).

---

## What's built today

| Area | What's there |
| --- | --- |
| **Recording** | Shortcut + App Intent; screen payments with Back Tap or the Action Button; one recording path (`PaymentImportService`); untrusted input checks; notification text is not stored |
| **Places** | 49 CUHK places with student names ("Morningside Canteen", "Ebeneezer's"); campus merchant aliases (FOTD, Social Corner, IVM, Keeta); college laundry and air-con; off-campus areas from Apple Maps ("Near Mong Kok"); payments named by place ("Morningside College · Laundry") |
| **Learning** | Learned merchants and vending machines, sent to Centre's public iCloud database when "Help improve places" is on |
| **Spending** | Monthly budget ring, breakdown by category, recent payments, edit and add by hand |
| **Bundles tab** | Tab exists; full Bundles feature is planned (see below) |
| **Split** | Groups, people (one-to-one splits), expenses in any currency with an estimate in the group currency, balances, settle up, iCloud sharing, join codes, friends, merging guests, renaming, profile photos, partial "Mark paid", re-hosting (see next section) |
| **Control panel** | My college, Split profile (name, photo, FPS), Cards to record, Payment Setup, Help improve places, Support Centre |
| **Support Centre** | Three one-off tips (StoreKit 2): HK$15, HK$38, HK$78 |
| **Debug only** | Capture Log and Admin Tools (Payment Simulator, sample data); never in TestFlight or App Store builds |

Tests: 163 passing (Swift Testing).

---

## Split with friends

Split works on iPhone through CloudKit sharing. There is no Centre server and no account.

### How it works

- A group stays on your iPhone until someone invites people. Then it moves to the host's iCloud as a shared zone, and each change (expense, payment, rename) is one record.
- **Invite** by link or a short code (`K7Q-2MX`), typed in Split → Join with code. Anyone in the group can share the invite.
- **Joining** always adds you as yourself, with your setup name, college and photo. There's no "Which one is you?" question.
- **Friends:** everyone you share a group with is a friend, known by a hidden iCloud ID that is never shown. When you add a friend who's on Centre to a new group, it appears in their Centre automatically within about 20 seconds, with no code.
- **Guests:** people not on Centre are added by name. If a guest later joins as themselves, merge them from the guest's ⋯ menu ("Leo joined as… → Jay → Yes, merge them"). Everything the guest paid or owed moves to that person, for everyone in the group.
- **Adding people** is one search box everywhere: it shows matching friends, and someone new is a separate "Add “Leo”" row ("Add a different “Leo”" if the name exists), so duplicates only happen on purpose.
- **Rename** anyone in a group (two Leos, typos). **Mark paid** for all or part of what's owed.
- **Re-hosting:** if the host deletes their iCloud data or runs out of space, the next member (in join order) silently takes over from their own copy. Others follow automatically. No alerts, except "Oops, looks like you don't have enough iCloud storage to create a group."
- **Leave group** (only when you're settled up) replaces archive. No admins and no delete-for-everyone.
- **Currencies:** each expense keeps its own currency with an estimate in the group currency at that day's rate, saved with the expense so everyone sees the same number.

Demo video of joining and merging: [`Design/split-joining-demo.mp4`](../Design/split-joining-demo.mp4) (not committed).

**Not doing:** phone, email or contacts lookup, tags, QR codes, Nearby, group admins.

---

## Places: learning what you bought, and helping everyone

Card payments often show a cryptic merchant ("KPAY* NOODLE HSE"), and Octopus payments show no shop at all. Centre learns what each payment was, first on your iPhone, then from everyone who helps. Phase 2 of the release plan builds screens 1 to 4; screen 5 is for after 1.0.

| | |
| --- | --- |
| ![What was it for?](images/places-1-what-was-it-for.png) | **1 · Card payment: what was it for?** Centre knows where you paid (New Asia College) but not what the shop is. You pick Canteen, Café, Restaurant or Vending machine, and it will be saved as "Noodle House · New Asia Canteen". |
| ![Saved and learned](images/places-2-saved-and-learned.png) | **2 · Saved and learned.** On this iPhone, the next card payment that says NOODLE HSE goes straight to New Asia Canteen. With Help improve places on, Centre is told "NOODLE HSE is New Asia Canteen" (never the amount, date or card). Once a few people agree, everyone's Centre knows it. |
| ![Filled in next time](images/places-3-filled-in-next-time.png) | **3 · Same spot again: filled in.** Pick the same answer at a spot 3 times and Centre stops asking: "You picked Canteen here the last 3 times." Works for every type. Changing an answer starts that spot over. Stays on this iPhone. |
| ![Help improve places](images/places-4-help-improve-places.png) | **4 · Help improve places** (Control panel). Sends shop names from card payments and what a spot is (its exact spot). When several people agree, the place is trusted, and everyone's Centre gets it without an app update. |
| ![Busy streets, later](images/places-5-busy-streets-later.png) | **5 · Later: busy streets in Hong Kong.** Off campus, 12 shops can be within 20 m. Centre shows only the 3 most likely: where you've been before, then what most people picked there, then time and amount. Shops come from Apple Maps. Card payments name the shop, so they skip this list. |

Live mockup: the "Centre places learning demo" canvas in Claude.

---

## Release plan to 1.0

Each phase ends with a TestFlight build so testers try it before the next starts.

**Timeline (changed 15 Dec):** TestFlight for CUHK friends 22 Dec with what's built now → build Phase 3b, 26 Dec to 23 Jan → final TestFlight and fixes, 24–31 Jan → submit early Feb → **App Store launch target 9 Feb 2027** (manual release).

### Phase 1: Split, finished ✅ (code done 8 Dec)

- [x] Re-hosting when the host leaves or runs out of iCloud space
- [x] Rename people
- [x] Profile picture on About you and Split profile, shown in your groups
- [x] Friends screen: friends, who's on Centre, groups you share
- [x] Mark paid for part of the amount
- [x] A message when a group can't be loaded
- [ ] Two-phone test of every flow → TestFlight (joining, merging and auto-invite tested on simulators; re-hosting and photos still need real phones)

### Phase 2: Spending, finished

- [ ] "Split this" from a payment: swipe to split, and a prompt for payments over HK$300
- [ ] Budget counts only your share of a split payment and shows what's owed back
- [ ] Places learning: same answer 3 times → filled in (screens 1–3 above)
- [ ] Help improve places: send spot + type for every type, exact coordinates (screen 4)
- [ ] Bundles: gather payments, link a bundle to a Split group
- [ ] Recurring payments (moved to 1.1)
- [ ] Real-iPhone test: Apple Pay, Octopus, laundry in your college, off campus → TestFlight

### Phase 3: The Centre Board look everywhere

Shared pieces first, then screen by screen, with a screenshot after each.

- [ ] Design system: colours, type, cards, pills, chips, tiles
- [ ] Add expense and Edit expense (number pad, category grid, "Paid with" chips, place card, "What was it?" chips)
- [ ] Spending, Breakdown, Budget editor
- [ ] Bundles
- [ ] Split home, group page, Split chooser, Add people
- [ ] Control panel, My college, Payment Setup, Cards to record, Card detail
- [ ] Dark mode on every screen → TestFlight

### Phase 3b: Places all over Hong Kong, and abroad (added 15 Dec; launch moved to February for it)

- [ ] Learn off-campus places: your own corrections teach shops and spots anywhere, not only at CUHK
- [ ] Name the nearby business with Apple Maps (`MKLocalSearch`) from the payment's coordinates, e.g. "Starbucks · Festival Walk"
- [ ] Public places database sorted by area, so it works city-wide; agreement from several people before a place is trusted
- [ ] College step optional in setup (non-students skip it); wording for all of Hong Kong, not only CUHK
- [ ] Travel (added 15 Dec): works worldwide. "Paid in Japan" from the payment's country (Apple, free), amount converted with the existing currency feature, looser name matching abroad (katakana, romaji, abbreviations), and the shop lookup waits until the phone is online (hotel Wi-Fi) and fills in later
- [ ] Trip bundle: several payments in a row abroad → suggest a "Japan trip" bundle
- [ ] Fix known currency gaps first: Cards to record may show a foreign amount as HK$; foreign payment through the Shortcut and the offline rate error not tried on a phone
- [ ] Real-iPhone test off campus in several districts → TestFlight

### Phase 4: Ready for the App Store

- [ ] Remove "beta" wording (setup, Privacy page, Terms)
- [ ] Privacy Policy and Terms of Use updated and published
- [ ] App Store privacy label
- [ ] CloudKit schema deployed to Production (`FriendInvite`, `GroupRehost`, and any new record types)
- [ ] Tips: Paid Apps agreement and products (or remove Support Centre)
- [ ] Version 1.0, App Store link in invites
- [ ] Store listing: screenshots (6.9" and 6.5"), name, subtitle, description, keywords, category, age rating, support page
- [ ] Notes for App Review: how recording works and how to see it without the Shortcut
- [ ] Tests for place reporting, learned places, permission warnings; split up the biggest files
- [ ] Final TestFlight round, fix what testers find → submit

**Who does what.** Claude: code, tests, TestFlight uploads, text for the policy, terms, privacy label, listing and review notes. Anvay: CloudKit Console deploys, App Store Connect, testing with real payments, and any decision that changes how Centre works.

---

## Planned features

### Bundles

Group your own payments into one thing: a day out, a Japan trip, hall move-in.

- Name and icon; shows the total, spending by category and day, and the payments. A payment is in one bundle only. Local only.
- **Adding:** swipe a payment for **Bundle** and **Split**; **hold and gather** (hold one payment, tap others with another finger, and they fly into a stack with a running total "4 · HK$612"); a **Select** button as a one-handed fallback.
- On release: New Bundle, recent bundles, or Split with…. Reduce Motion skips the flying; VoiceOver uses Select.
- **Linked to a Split group:** only payments you send to Split go into the group. The bundle shows cost to you · your share · to get back. Only your share counts toward your budget.
- **"Split this?"** for payments over HK$300 (adjustable or off): asks once, fills in amount, you as payer and an equal split.

Build order: Split from a payment → Bundles model and page → hold-and-gather → linking to Split.

### Recurring payments (1.1)

Moved out of Launch 1 on 14 Dec 2026; planned for 1.1.

Track anything that repeats. Everything stays on the iPhone with local reminders.

| Kind | Example | Each cycle |
| --- | --- | --- |
| Subscription or bill | Spotify HK$68/month, phone plan, MTR Monthly Pass | Reminds you before it's due, matches the real payment or asks if it went through |
| A friend pays for you | Sam pays Netflix; your share is HK$40/month | Adds to what you owe Sam, counts in your spending, reminds you to pay back |
| You pay for a friend | You pay the phone plan; Alex owes HK$90/month | Adds to what Alex owes, reminder with a ready message and FPS details |

- Free-trial end reminders, price-change prompts, pause, end or skip a cycle.
- Budget shows "Coming up this month: HK$214.00".
- Suggests subscriptions from repeated past payments.
- Month-end rule (due on the 31st → last day of shorter months), catch-up after missed days.
- Later: a recurring IOU becomes a repeating Split expense.
- Open decision: free for everyone, or a Supporter perk.

### Spending redesign (Phase 3)

- Big number = amount spent: "Spent in December, HK$2,180.00 of your HK$3,000 budget", next to the ring.
- Three tiles: Left (red "Over HK$X" when over), Per day, Days left. Percentage moves to View breakdown.

### Add and Edit expense redesign (Phase 3)

Big amount with a number pad, category grid, "Paid with" chips, place card, "What was it?" chips (replaces the "Change service" list). Mockups: `Design/CentreBoard/ExpenseAdd.html`, `ExpenseEdit.html`.

### Control panel redesign (Phase 3)

- Plain SF Symbols, no coloured squares; no pop-up menu pickers.
- My college as a checkmark list (nine colleges, then Halls: I-House, Postgraduate Halls, Not in a college or hall).
- Cards to record as a Wallet-style stack with a bar showing where each card's money went this month.
- Run Setup Again moves to Admin Tools; Capture Log only in beta.

### Widgets and notifications (Release 2 ideas)

- Small and medium Home Screen widgets with the arched gauge; Lock Screen round gauge and one-line version.
- Green under 80%, orange from 80%, red when over; the words change too, so colour is never the only signal.
- Payment notifications include the budget; milestone alerts at 50%, 80% and 100%.

---

## After 1.0

### Quick Log

A **Quick Log** button (Control Center, Lock Screen, Action Button) for everything else: a number pad with the method and location filled in.

### Receipt scanning (on device)

Scan a grocery or restaurant receipt and get the items. The photo is never sent anywhere.

1. VisionKit scanner finds and flattens the receipt.
2. Vision `RecognizeDocumentsRequest` keeps rows, so "item … 12.90" stays one line (English and Traditional Chinese).
3. Keep lines ending in a price; check they add up to the total.
4. On iPhones with Apple Intelligence, the on-device model sorts out discounts, "2 @ 8.50" and items over two lines.

Where it shows up: "Scan your receipt" on grocery payments (Wellcome, ParknShop, 7-Eleven), **split by item** in Split (tap who had each item), and splitting one payment across categories. Limit: supermarket item names are short codes ("VITA LMN TEA 6X250").

### Crowd-learned places and all of Hong Kong

Places screen 5 above: busy streets with many shops, ranked by your history, what most people picked, then time and amount.

---

## Privacy model

- Payments, budgets and learned places stay on the iPhone (SwiftData, never synced).
- **Split** groups are shared through the members' own iCloud. Group members see your name, college and photo. Join codes are kept in Centre's public iCloud database.
- **Help improve places** (on by default, switch in Control panel) sends shop names and spot types to Centre's public iCloud database. Never amounts, dates, cards or payments. Spots are sent as exact coordinates (decided 15 Dec: nearby vending machines stay apart; it's the machine's spot, not where you live).
- Off-campus areas are looked up with Apple Maps.
- Capture Log (notification text, precise locations) exists only in debug builds.
- Copy rules: one timing claim everywhere ("a few seconds after you pay"); never "one tap" or "automatic for everything"; "Your payments stay on this iPhone."

---

## Money: Support Centre

Centre stays free. No ads, no subscription.

- One-off tips: HK$15 "A milk tea", HK$38 "A lunch set", HK$78 "Dinner out". All unlock the same perks; Restore Purchases.
- Called "Support Centre", not "Donate" (a tip that unlocks perks is a purchase under Apple's rules). Apply for the App Store Small Business Program.
- **Always free:** automatic recording, adding by hand, one budget, the basic and Lock Screen widgets, notifications and alerts, export, Split.
- **Possible perks:** alternate app icons, themes and ring colours, extra widget styles, monthly recap, spending map; later multiple budgets, notes and receipt photos, savings goals, Siri, Apple Watch, Live Activity.
- Thank-you screen: ring-to-heart animation (about 3 s, haptic, Reduce Motion skips to the heart).

---

## Design

- **The Centre Board** (`Design/CentreBoard/`, live canvas in Claude): colours, type, components and every screen, each with a Dark switch. `README.md` there is the build spec.
- Grey grouped background, white rounded cards, bold left-aligned titles, pill buttons, round tinted icons.
- **Colour roles:** black (white in dark mode) for primary buttons, tab bar and selected states; blue only for tappable text in settings-style lists; green for money owed to you, the logo and small links; red for money you owe and delete.
- Money uses fixed-width digits and words ("owes you", "you owe"), never colour alone.
- Empty states: one icon, one line, one button. Animations respect Reduce Motion.
- Tabs: **Spending | Bundles | Split**.
- App icon: an even green ring shading darker toward the bottom, a white dial knob, mint background; the gap on the right reads as a "C".

---

## Decisions

**Made**

- Split is free, in its own tab, on CloudKit with no server; Android waits (Octopus on Android sends no notification).
- Joining never asks "Which one is you?"; guests are merged by hand.
- Archive → Leave group (only when settled).
- Currencies: original amount + estimate in the group currency at that day's saved rate (rates from a free daily source; only currency codes are sent).
- Learned places are sent automatically, with an off switch.
- Back Tap screen payments are in Release 1 (moved in 15 Dec).

**Decided against**

| Idea | Why not |
| --- | --- |
| App icon that changes with budget used | iOS shows an alert on every change; widgets instead |
| Locking widgets behind Supporter | The basic widget is the main nudge |
| Ads or a subscription | Ads track people; a local-only app has no server costs |
| Own server for Split now | Costs, accounts, and breaks "stays on this iPhone" |

**Still open**

- Location permission level Centre needs when the shortcut wakes it
- Final Supporter prices and names
- Recurring payments and Quick Log: free for everyone or Supporter perks
- Whether upcoming recurring items reduce "left to spend" by default

---

## Notion pages

All under **Centre** in Notion:

- Release plan: Centre 1.0
- What's left (6 Dec 2026)
- UI overhaul plan
- Centre Split (task board) and Split: adding friends (plan)
- Bundles · Recurring payments · Quick logging: WeChat Pay, Alipay and other apps
- Centre Privacy Policy · Centre Terms of Use
- Dev Diary · 4 Dec 2026 · Dev Diary · 5–6 Dec 2026
- Release 1 (task database)
