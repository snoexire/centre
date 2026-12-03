# Centre Beta 1: Capture Log handoff (1 December 2026)

## Scope
I added a local-only "Capture Log" diagnostics screen. It does not use Firebase, network upload, analytics or crash reporting. It does not change the SwiftData schema, migrate data or delete data. The log is a separate JSON file. The original Shortcut was not modified (SHA256 `c3336c8c…169a`, same as before). No commit, archive or upload was made.

## Files
New:
- `Centre/Diagnostics/CaptureLogFeature.swift`: the visibility flag (`CENTRE_PUBLIC_RELEASE`).
- `Centre/Diagnostics/CaptureLogEntry.swift`: the entry model and the plain-text "Copy details" output.
- `Centre/Diagnostics/CapturePlaceDecision.swift`: candidates, chosen place and reason.
- `Centre/Diagnostics/CaptureLogStore.swift`: the JSON store with a 200-entry cap, stored at `Application Support/Diagnostics/CaptureLog.json`.
- `Centre/Diagnostics/CaptureLogRecorder.swift`: builds entries for payments, location samples and manual expenses.
- `Centre/Features/Diagnostics/CaptureLogView.swift`: the list, detail screen, map, Copy, Clear and Test capture.
- `CentreTests/CaptureLogTests.swift`

Modified:
- `Payments/RecordPaymentIntent.swift`: logs every call. Adds an optional **Capture Source** parameter (Wallet Transaction / Shortcut input). The default is Shortcut input.
- `Payments/Import/PaymentImportService.swift`: adds one line that marks when a card-discovery alert was handed to iOS.
- `Features/Transactions/ExpenseEditor.swift`: logs new manual expenses, whether they save or fail.
- `Features/Transactions/ExpensePlacePicker.swift`: logs one location sample each time "Nearby on campus" is tapped.
- `Features/Overview/ControlPanelView.swift`: adds a "Beta diagnostics → Capture Log" link.

## How to open
Open Centre, tap the slider button (top left) to open the Control panel, then **Beta diagnostics → Capture Log**. It shows in Debug and in the current Release (beta) build. To hide it and disable all logging for a public release, add `CENTRE_PUBLIC_RELEASE` to the Release Swift Active Compilation Conditions.

## Fields
- **Timestamp / Time zone**: when Centre wrote the entry, in ISO-8601 with the device time zone ID.
- **Kind**: Payment event, or Location sample (a location fix or place decision without a payment).
- **Source**: Shortcut input (App Intent default), Wallet Transaction (only if a Shortcut passes Capture Source), Manual (the + editor or the Nearby button in the picker), Test capture, Other. *Quick-add* exists as a label but nothing produces it yet, because Centre has no quick-add flow.
- **Raw input**: payment entries show the notification title (card label), subtitle, body and date exactly as received, plus the parser's merchant, amount, method and parser ID. Manual entries show the typed fields.
- **Location at capture**: latitude, longitude, horizontal accuracy (m), the time of the fix, and the fix age (capture time minus fix time, in seconds).
- **Origin**: *From the payment input* means the Shortcut's Location. *From the phone* means Centre's own location request. *Missing* comes with a note giving the reason.
- **Permission**: Centre's own location authorization (Always / While Using / Denied / Restricted / Not determined, and Reduced Accuracy). The Shortcut's location access is a separate iOS permission and is not shown here.
- **Place matching**: catalog places within 300 m, each with distance, radius and whether it falls within radius + accuracy (the existing matcher rule). Also shows the chosen place and the reason: Merchant alias, Closest within radius, No match, Accuracy too broad (>100 m), Location missing, or Chosen by user. This is the suggestion Centre would make at capture time. Expenses themselves still do not store a chosen place.
- **What Centre did**: Saved, Saved for review, Saved for review with notification requested, Skipped or Error, plus Centre's exact result message or error text.
- **Map**: the captured point, its accuracy circle (indigo), and nearby place circles (orange; the chosen place is green).

## Verification (all run on 1 December 2026)
- Xcode BuildProject (build-for-testing): **PASS**. The new code has no warnings after the isolation fixes.
- Xcode RunAllTests: **PASS**, 134/134, 0 failed or skipped. The new suite covers creation and persistence, the 200 cap, the disabled store, missing location, no match, merchant alias, broad accuracy and outcome mapping.
- `xcodebuild … -configuration Debug -destination 'generic/platform=iOS Simulator' build`: **PASS** (`/tmp/centre-capturelog-debug.log`)
- `xcodebuild … -configuration Release -destination 'generic/platform=iOS' build`: **PASS** (`/tmp/centre-capturelog-release.log`)
- Release with `CENTRE_PUBLIC_RELEASE` (throwaway DerivedData `/tmp/centre-public-flag-dd`): **compiles**. I did not check whether the screen is hidden at runtime.

## Not verified / open items
- I did not run the screen in the simulator or on a device. Layout, the map, Copy, Clear and Test capture are untested by hand.
- I did not test a real Shortcut or Wallet run. I don't know whether the Shortcut's `CLPlacemark` carries a real fix timestamp. If it doesn't, the fix age will be wrong.
- The original Shortcut targets bundle `com.anvaykemkarpersonalteam.Centre`, but the project is now `com.nonauthors.centre`. A Shortcut copy would need to point at the new app (and could set Capture Source). I did not create that copy.
- The Shortcut uses a **notification trigger**, not the Wallet Transaction trigger. Shortcuts reads that notification and passes the text in. Centre itself reads no notifications.
- The "notification requested" result means Centre asked iOS to post the alert. Whether iOS actually showed it is not known.
- There is no "online/delivery merchant" reason, because the app has no list of such merchants.
- The admin demo purchases (Debug admin tools) are not logged.
- The MapKit map loads Apple map tiles for the shown area. The Location Test and transaction detail screens already do this.
- New files show as staged ("A") in git. I did not stage them myself; the existing mixed index needs review before any commit.
