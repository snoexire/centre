# The Centre Board: build spec

The approved UI for Centre (5 Dec 2026). Live board: https://claude.ai/artifact/Q9hG66XtAnkSfPjmqx3QUk
Each `.html` here is one screen from the board. Open it in a browser to see it, or read the markup for exact text, sizes and colours. Plan and decisions: Notion → Centre → "UI overhaul plan".

**Build with Apple's own SwiftUI components.** The HTML only shows what to build; don't port it. Use `List`/`Form` (inset grouped), `.sheet`, `Picker(.segmented)`, `Toggle`, `TabView` with `Tab`, SF Symbols and the system text styles (`.largeTitle`, `.title2`, `.headline`, `.body`, `.subheadline`, `.footnote`). Sizes on the board are Apple's defaults: 34 / 22 / 17 / 17 / 15 / 13 pt.

## App-wide rules
- **Colours.**
  - Ink: `Color.primary`. Use it for main buttons (capsule), the tab bar and anything selected.
  - Blue (`AccentColor`): only tappable text in settings-style lists (Control panel, My college, back buttons there).
  - Green `Color.centreGreen`: money you're owed, the logo, small links ("View breakdown", "See all").
  - Red: money you owe, and delete.
  - Secondary text: `.secondary`.
  - No gradients anywhere except the Centre logo itself.
- **Settings rows:** a plain SF Symbol in the text colour, with no coloured squares.
- **No pop-up menu pickers.** Use a segmented control for 2–4 options, otherwise a pushed list with a checkmark.
- **One add button:** the black + at top right. No extra "Add…" rows.
- **Money:** `.monospacedDigit()`, and always words plus colour ("owes you" / "you owe").
- **Dark mode:** every screen. The board has a Dark switch per screen.

## Tabs (`RootTabView`)
`Spending` (image `CentreGlyph`) · `Bundles` (`systemImage: "shippingbox"`) · `Split` (image `SplitGlyph`, the new torn note with half a coin on each side, already in Assets). The tab bar is tinted `.primary`.

## Screens → files
| Board file | Swift | Notes |
|---|---|---|
| Spending.html + **SpendingStates.html** | `Features/Overview/ContentView.swift` | **Top bar:** Control panel button (left), month pill "‹ December 2026 ›" (centre), black + (right). **Title "Centre"** under it. **Budget card, uncluttered:** ring on the left; on the right only the amount spent (whole dollars, big) and one line, "HK$820 left" (green) or "HK$1,078 over" (red), nothing else. The whole card is tappable and opens the breakdown (chevron at top right). No "Spent in…", budget line, payment count or "View breakdown" link by default. **Over budget:** the whole ring turns dark red (#A4161A), and the overspend fills in again clockwise from the top in flat light red (#FF5A4F), no gradient, with the dot at its end. Animate the fill (see RingCompare.html, option A). **Press and hold the dot** (or the ring): soft haptic, the dot grows with a halo, and the right side cross-fades to "Spent in December / HK$5,078.60 / of your HK$4,000 budget / 32 payments". Let go and it returns. Reduce Motion: no grow. Then the Recent list with "See all". |
| Breakdown.html + BreakdownPlaces.html | `Features/Overview/MonthlyBreakdownView.swift` | Opened by tapping the budget card. Back "‹ Centre", **Budget** button (pencil) top right → budget editor. Title = month, "HK$2,180 spent · 73% of your HK$3,000 budget". Segmented **Categories · Places**. *Categories:* an Apple Swift Charts horizontal bar chart (`BarMark`, rounded bars in category colours, light vertical gridlines, x-axis labels at the bottom, amount label after each bar), sorted biggest first. *Places:* a card "Where you spent" (map-pin icon, subtitle "Your top places in December"), then packed bubbles like the reference: each place gets its own colour from an 8-colour pastel set, in this order: orange, blue, green, pink, teal, purple, yellow, indigo (fill ~16% opacity; exact values in BreakdownPlaces.html, light and dark). With more places the colours repeat in the same order, and no two touching bubbles share a colour. **To avoid crowding, show at most 8 bubbles:** the top 7 places plus one grey "Other" bubble for the rest; the ranked list below shows every place with its name and amount in a deeper shade of that colour, all the same weight (semibold); size = amount spent, text size follows the bubble but is capped so big bubbles don't shout. Name and amount inside each bubble, with at least 12 pt clear of the edge (text scales with the bubble). **Motion:** bubbles stay in place (packed, never overlapping) and only bob gently, about 3 pt up and down, each on its own slow timing (4–6 s). No drifting or bouncing. Off with Reduce Motion. Then a ranked list ("14 visits · about HK$37 each"). Use the short place names from `ExpensePlaceAnnotation`. Tap a slice, bubble or row to see its payments. |
| BudgetEditor.html | `Features/Budget/MonthlyBudgetEditor.swift` | Sheet "Monthly budget": Cancel / Save. Big editable amount, a hint from recent months, quick chips (2,500 / 3,000 / 3,500 / 4,000), "Same every month" toggle. |
| Bundles.html | `Features/Bundles/*` | Large title, black +. Hint "hold a payment and tap others". Bundle cards: name, dates · count, a thin category bar, and for a split-linked bundle "Cost you · Your share · To get back". |
| SplitHome.html | `Features/Split/SplitHomeView.swift` | "Join with code" + black +. Summary card "Overall, you're owed" (green) with Owed to you / You owe tiles. Groups: avatar stack, name, "N people · currencies", right side "you're owed" green / "you owe" red / "Settled up". |
| GroupDetail.html | `Features/Split/GroupDetailView.swift` | Avatars, name, "4 people · HKD · Created 4 Dec". Net card. Balances (green/red with words). Settle up rows with Remind + Mark paid. Expenses grouped by day ("you lent" / "you borrowed" / "not involved"; settle-ups shown). Invite card with code + Copy code / Share link. The ⋯ menu: Add friend, Rename group, Leave group (no Archive). |
| AddExpense.html | `Features/Split/AddSplitExpenseView.swift` | Sheet. Currency chip + big amount, "≈ HK$170.00 at today's rate". For / Date. "Paid by" avatar chips. Segmented Equally · Amounts · % · Shares. People rows with tick circles and each share. Summary line. |
| AddFriend.html | new `AddPeopleView` | Sheet "Add people": code card (Copy code / Share link), Your friends (from other groups, + to add), Add guest by name, note about "That's me". |
| ControlPanel.html | `Features/Overview/ControlPanelView.swift` | "Done" (blue). In-app banner "Location is off" (`location.slash.fill`, red, Turn On); shows only while off. Rows: Cards to record (`creditcard.fill`, count), Payment Setup (`wand.and.stars`), **Monthly budget** (`chart.pie.fill`, value, opens the budget editor). You: My college (`graduationcap.fill`, value), Split profile (`person.crop.circle.fill`). Help improve places (`mappin.and.ellipse`) toggle + footer. Support Centre (`heart.fill`). About: Privacy, Terms, Contact (blue email), Version, OSM footer. "Debug builds only": Admin Tools (`wrench.and.screwdriver.fill`), which now also holds Run Setup Again and Capture Log. Removed: Payments header, Forget learned places, Capture Log in release. |
| MyCollege.html | new `MyCollegeView` (push) | List with a checkmark: 9 colleges, then a **Halls** section with International House (I-House) and Postgraduate Halls, then "Not in a college or hall". I-House and PGH need adding to `CentrePlaceCatalog` / `HomeCollege`. |
| CardsToRecord.html | `Features/PaymentSetup/PaymentSourcesView.swift` | Wallet-style stack, 16 pt corners, back cards show only their top strip. Each card is one **flat** colour (graphite, slate, light grey; no gradients). Wallet label top-left, Credit/Debit pill top-right, Centre logo (`CentreGlyph`) bottom-right, "Recording · HK$X this month" plus a thin solid category bar. A new card is a dashed row with an orange "Set up" badge. Category key under the stack. |
| CardDetail.html | same (detail sheet) | Card lifts into a sheet. "What kind of card is it?": two big tiles, Credit / Debit (no Prepaid). Record payments toggle, Card colours (value; Supporters pick), Latest payment, footnote, Remove card (red). |
| Main.html | — | The rules, colours and components overview. |

Every screen uses made-up example data (names, amounts, groups).
