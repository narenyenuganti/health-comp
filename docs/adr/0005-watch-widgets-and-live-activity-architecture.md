# ADR-0005: Watch, WidgetKit, and Live Activity Delivery and Layout Contracts

- **Status:** Accepted
- **Date:** 2026-11-21
- **Scope:** `HealthCompWatch/`, `HealthCompWatchWidgets/`, `HealthCompWatchUITests/`, `HealthCompWidgets/`

## Context

The Apple Watch app, watchOS complications, iOS Home/Lock Screen widgets, and Dynamic Island Live Activity all operate under strict background-wake, App Group isolation, privacy-redaction, and small-screen layout constraints.

## Decisions

### 1. Snapshot-Only Extension Boundaries and Per-Device App Group Storage
- `HealthCompWidgets/HealthCompWidgets.swift`: The iOS widget extension only reads the app's snapshot file and the pictures in `Faces/`—never network or HealthKit.
- `HealthCompWidgets/MatchLiveActivityWidget.swift`: The final-day Live Activity receives all scores via `ContentState`—no network or HealthKit. The only file it reads is the picture named by `MatchActivityAttributes.opponentPhotoID`, which is optional so an activity started by an older build still decodes. `MatchActivityFamilyView` stays in the widget target because `MatchActivityViews.swift` has no WidgetKit `activityFamily` context.
- `HealthCompWatch/WatchStore.swift`: The Watch app stores the latest iPhone snapshot inside the Watch's own App Group container (per-device, not shared with the iPhone) so complications can read it. `HealthCompWatchApp.init()` initializes `WatchSnapshotModel.shared` eagerly because a background wake may never instantiate the SwiftUI scene.

- `HealthComp/Features/Widgets/CompetitionFace.swift`: The app writes a 240-pixel copy of your picture and of each picture the snapshot uses to `Faces/` in the App Group (`CompetitionFaceWriter`). It writes nothing until both the matches and the photos are known, and it deletes a copy only when no match uses it or when the server says that the person has no photo (`ProfilePhotoImages.withoutPhoto`), so a slow launch never blanks a widget. File names are a hash of the profile ID. Extensions decode a thumbnail at the exact pixel size of the view, because an image larger than its Live Activity region renders as a grey block. Without a file the first letter stands in.

### 2. WatchConnectivity Delivery and Notification Delegate Ordering
- `HealthCompWatch/WatchStore.swift`:
  - `UNUserNotificationCenter.current().delegate = self` is set at launch in `init()` so a notification tap that launches the app is never missed. `willPresent` is intentionally omitted so mirrored alerts stay silent while the Watch app is foregrounded.
  - `refresh()` re-checks `WCSession.default.receivedApplicationContext` on active view because delivery to a suspended Watch app stalled during watchOS spikes.
  - `finishDelivery()` polls `hasContentPending` and calls `refresh()` directly before the system re-suspends, because `hasContentPending` flipping false does not guarantee the delegate's actor hop has executed yet.
  - `seen.sentAt` advances only after `write(data)` succeeds atomically so a failed write retries on the next delivery.

- `HealthComp/Services/CompetitionWatchSync.swift`: The watch mirrors `Faces/`. Pictures go to it with `transferFile`, and every payload lists the current file names so the watch can delete the rest, your own picture included. A picture counts as sent only when its transfer finishes. That record lives in `watchDirectoryURL`, which the system deletes with the watch app, so a reinstalled watch app receives every picture again. Sign-out cancels the transfers that are still queued. The watch accepts only plain `<name>.jpg` names.

### 3. Watch Crown-Paged Architecture, Reveal Choreography, and Layout
- `HealthCompWatch/WatchBoardView.swift` & `HealthComp/Features/Widgets/CompetitionWidgetSnapshot.swift`:
  - `CompetitionWidgetSnapshot.Match` carries optional, backward-compatible `todayRings`, `chase.suggestion`, and `rivalry` fields populated on iPhone (`CompetitionWidgetSnapshotClient`) so Watch stays strictly read-only with zero HealthKit or network dependencies.
  - `WatchRootView` launches directly onto the featured match (or notification-routed match) instead of forcing multi-match users through a flat list; when multiple matches exist, a `.topBarLeading` toolbar button toggles the tonal card-based `WatchMatchesListView` switcher.
  - Each active match renders inside a vertical Digital Crown `TabView(.verticalPage(transitionStyle: .blur))` on black with one spotlight behind the leader: Page 1 (both pictures, the score, the lead or what it takes, and the seven-day strip), Page 2 (today's points and one comparison row per ring), Page 3 (one comparison row per day, for 1v1 and group matches), and Page 4 (the series, the belt, and the strongest ring). The watch draws no Activity rings, because it has no HealthKit access and a drawn copy would imitate Apple's.
  - `drawn` trails `model.snapshot` so a background delivery while the wrist is down does not mutate the visible screen until the user raises their wrist.
  - First-result reveal (`WatchOverviewPage.reveal()`) plays once per match per device: `stage == .done` guards duplicate trigger flips before `markSeen` runs (guaranteeing one clock and one haptic), and `markSeen` runs at the start so dropping the wrist never replays the reveal. `numberAnimation` is `nil` when entering rest state so a live match turning final does not flash the final number early.
  - `WatchBeltCard` holds for `(reduceMotion ? 0.2 : 0.75) + 1.2` seconds—sanctioned timing outside `Motion.swift`—and VoiceOver skips the overlay card while appending its copy (`spokenCard`) to the Overview's accessibility label.
  - Every vertical page adds right-edge clearance (`10 pt`) so watchOS vertical page dots never overlap scores, wraps taller infographic pages in `.scrollIndicators(.hidden)` `ScrollView`s so 40 mm cases and large Dynamic Type stay clear of the status bar and toolbar.
- `HealthCompWatchWidgets/HealthCompWatchWidgets.swift`:
  - Rectangular Smart Stack widgets pair the stage and its spotlight (behind the leader, off when the score is stale) with HealthComp's 12° slanted score divider and inline `"<N> to lead"` status when trailing.

### 4. WidgetKit Timelines, Staleness, and Person Picker Stability
- `HealthCompWatchWidgets/HealthCompWatchWidgets.swift` & `HealthCompWidgets/HealthCompWidgets.swift`:
  - Timelines emit `now` plus every upcoming day start, day end, result expiry and staleness boundary, avoiding `.atEnd` reload loops on a single `[now]` entry while letting widgets advance at the match calendar's midnight without waking the app.
  - On Watch complications, stale scores (older than one hour without the phone) switch margin styling to unaccented grey and replace `"Lead"`/status with the `"Updated ..."` timestamp (included in circular complication VoiceOver labels as well).
  - `CompetitionPersonEntity`: Queries read exclusively from the snapshot (no directory/network). `"Ending soonest"` (`soonestID`) is listed first so a user can undo a selection. `entities(for:)` synthesizes an entity for every requested ID so WidgetKit never drops a stored person and silently reverts to the default match.

### 5. Privacy Redaction, Tinted Surfaces, and Dynamic Type Degradation
- `HealthCompWidgets/CompetitionMatchWidgetViews.swift` & `HealthCompWidgets/MatchLiveActivityWidget.swift`:
  - Names, scores, and name-bearing statuses (`state == .final(.loss)`, e.g. `"Sam won"`) carry `.privacySensitive()` so Lock Screen redaction hides personal data.
  - Dynamic Island and small Live Activity surfaces stay dark across every region so amber (`Theme.youFill`) remains legible as "you" on black. Won days carry `.widgetAccentable(outcome == .won)` on tinted Home Screens; Lock Screen accessory views place `AccessoryWidgetBackground()` explicitly in their body because the system drops container backgrounds.
  - `ViewThatFits` degradation order is intentional: Small drops the status, then the week strip; Medium shrinks the pictures, then drops the week strip; a group Medium drops rows that are not next to yours, while VoiceOver retains every seat.
  - `RectangularView` keys `ViewThatFits` choices by `.offset` (not text) so score updates animate in place instead of recreating views. `.scoreRoll` is keyed by `"\(match.id)/\(match.state(at: date) == .scheduled)"` so switching matches never rolls and the first margin fades in cleanly. `EmptyStateView` applies `.fixedSize(horizontal: false, vertical: true)` to prevent single-line truncation.

### 6. Watch UI Test Execution Notes
- `HealthCompWatchUITests/HealthCompWatchUITests.swift`: Runs on the dedicated Mac mini (not GitHub iOS CI) using `--watch-scenario` / `--watch-alert` / `--watch-redacted` launch arguments without WatchConnectivity. `testComplicationOnTheFace` presses `.home` once (pressing twice toggles between watch face and app grid) and verifies the default face's bottom slot; other complication families require manually configured faces. Fresh element queries are used after popping navigation stacks because pre-push queries can miss the revealed Board.
