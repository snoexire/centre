# Places: how Centre knows where a payment was

Read this before changing anything about places. Each file has one job; if two files seem to do the same thing, one of them should use the other.

## The flow in one picture

1. **A payment arrives** (`Payments/Import/PaymentImportService.swift`). Centre tries, in order:
   - a built-in card alias such as FOTD → `CampusMerchantAliases`
   - a card name the user confirmed 3 times → `LearnedPlaces` (by name)
   - a known brand on a card payment → `BrandMerchants`
   - a spot where the user's answer is filled in (10 answers, 80%) → `LearnedPlaces` (by spot)
   - an exact grocery alias on a card payment → `GroceryMerchantCategory`
   - otherwise it is saved as "Needs details".
2. **"What was it for?"** (`Features/Transactions/ExpenseDetailView.swift`) suggests a college from nearby pins (`CentrePlaceMatcher`), lists the usual answer at this spot first, and saves the answer as text in the payment (`ExpensePlaceAnnotation`).
3. **The answer teaches Centre** (`LearnedPlaces.learn`): the card name (not Octopus) and the spot.
4. **Confirmed answers are sent once** to the public iCloud database (`PlaceReporter`) for later crowd agreement. Users can switch this off.

## Files (Centre/Location/)

| File | Its one job |
|---|---|
| `CentrePlaceCatalog.swift` | The built-in CUHK places, the place types (`CentrePlaceService`), colleges (`CentrePlaceGroup`), one answer (`CentrePlaceChoice`), the home college. `places` = what can be suggested; `allPlaces` = everything, for looking up saved choices. |
| `CampusMerchantAliases.swift` | Built-in card names: campus aliases (FOTD), online shops (no place), refundable deposits. |
| `BrandMerchants.swift` | Hong Kong brands, their card keywords, categories and location rules. |
| `LearnedPlaces.swift` | Everything learned from the user's answers, on this iPhone: by card name and by spot. Holds the rules (3, 2/3, 10, 80%, 25 m, 50 m) and moves data from older versions. |
| `CentrePlaceMatcher.swift` | The one "is this payment near a place?" rule, and "is this location accurate enough?" (100 m). |
| `ExpensePlaceAnnotation.swift` | How a place is stored in a payment's merchant text (`"Noodle House · Place: NA — Canteen"`) and shown ("New Asia Canteen"). The only reader of "Group — Service". |
| `ExpensePlaceSelection.swift` | What the place picker in Edit expense has selected. |
| `PlaceReporter.swift` | Sends confirmed answers to iCloud (record types `LearnedMerchant`, `VendingMachine`). |
| `AreaLookup.swift` | Off-campus hints ("Near Mong Kok") and MTR stations, using Apple Maps. Not learned. |
| `NearbyBusinessLookup.swift` | The nearest shop name from Apple Maps, for Add expense. |
| `CurrentLocationProvider.swift` | Gets the phone's location once. |

Other files that use places: `Features/Transactions/ExpenseEditor.swift` (teaches the card name when the user changes the place), `Diagnostics/CapturePlaceDecision.swift` (DEBUG Capture Log; uses the matcher's rule), `Notifications/PaymentNotifications.swift`.

## What to change for…

- **Add, move or rename a CUHK place** → `CentrePlaceCatalog.bundledPlaces`. Keep IDs unchanged once added.
- **A new place type** (e.g. Electricity) → `CentrePlaceService` in `CentrePlaceCatalog.swift`, including its `category`.
- **A new built-in card name** (e.g. LWSCC → Lee Woo Sing Canteen) → `CampusMerchantAliases.rules`.
- **How many answers it takes to learn, the spot size, GPS limits** → the "Rules" section at the top of `LearnedPlaces.swift`, then its tests.
- **How a place name is shown** → `ExpensePlaceAnnotation.displayText` / `catalogName`.
- **How close counts as "near a place"** → `CentrePlaceMatcher` (and each place's `matchingRadius`).
- **What is sent to iCloud** → `PlaceReporter`. New record types must be deployed to Production in the CloudKit Console.
- **The "What was it for?" screen** → `ExpenseDetailView` (`servicesSection`, `visibleServices`, `classify`).

## Brands

`CampusMerchantAliases.autoClassification` checks campus rules first, then confirmed card names, then the list in `Centre/Location/BrandMerchants.swift`. The longest whole keyword wins within the brand list. Matching happens on the phone. A match adds no campus place and sends nothing to `PlaceReporter`.

Add a `Brand` with a display name, a category from `CentreOptions.categories` and either `.shop` (keep the payment location) or `.online` (discard it). Choose distinctive variants like `APPLE STORE`. Avoid bare common words and MTR fares. If a keyword has at most three letters or digits, explain why it's safe in `allowedShortKeywords`. Add a positive example and a near miss in `BrandMerchantsTests.swift`, which also checks for duplicate keywords after normalisation.

## How learning works (LearnedPlaces)

- **By name** (cards only; Octopus has no name): "KPay*LWSCC, Sha Tin" is reduced to "LWSCC". Each answer adds a vote and takes one from the other answers for that name. Confirmed at 3 votes → filled in automatically. Built-in aliases always win.
- **By spot** (any payment with a location accurate to 50 m): answers within 25 m share a spot. The pin is the median of the last 20 taps, so it moves toward where people really pay and one stray tap barely moves it. Same voting. Confirmed with 2/3 of the votes → listed first. 10 votes and 80% → filled in when the payment arrives; the user can still change it.
- A spot becomes a place in the lists (e.g. "New Asia Vending Machine") once an answer there is confirmed, offering its confirmed services that a built-in pin doesn't already offer within 25 m. One wrong tap never adds a pin.
- Stored as one JSON value in UserDefaults, key `centre.learnedPlaces`. The old keys `centre.learnedMerchants` and `centre.learnedVendingMachines` are moved in once and removed.
- Edit expense teaches only the card name (it has no location), and only when the place changed.

## Not built yet

- Using other people's answers (crowd agreement): later. The uploads are there for it.
- Learning off-campus places.
