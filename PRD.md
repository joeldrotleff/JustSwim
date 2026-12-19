# JustSwim — Product Requirements

## Problem
Apple Watch's Pool Swim workout detects set start and end late, so set times and pace are off by seconds. JustSwim is a personal watchOS pool swim app that looks like Apple's, fixes the set timing, and saves the corrected sets to Apple Health and Fitness.

## Platforms & Structure
- **watchOS app** (`JustSwimWatch`, watchOS 26+): a standalone, watch-only app that records the workout. There is no iPhone app.
- **macOS simulator** (`JustSwimSimulator`, macOS 26+): a testing tool that runs the real watch screens on a virtual watch next to buttons that simulate a swim.
- **`Shared/`**: the workout store and watch screens, compiled into both apps. Hardware (HealthKit, accelerometer, haptics, Water Lock) sits behind the `WorkoutDevice` protocol: `WatchDevice` on the watch, `SimulatedWatch` on the Mac.
- **`Packages/SwimCore`**: shared, platform-independent logic with Swift Testing unit tests.
- Xcode JSON project format (`JustSwim.xcodeproj/project.xcproj`) with folder-synchronized groups. One build configuration; no `#if DEBUG`.

## Set Timing
- **Two modes:** during a workout the watch is either swimming or resting, and the mode shows in the top-right corner of every workout page. A workout starts resting. Pressing Digital Crown + Side Button always switches mode: while resting it starts the next set, while swimming it ends the set. The Action button does not start sets. While the workout is paused, the side buttons do nothing, and pausing cancels a 3-2-1 in progress.
- **Start, side buttons:** the press shows a full-screen 3-2-1 traffic light (red at 3, yellow at 2, green at 1, then "GO") with a click haptic each second and a start haptic at GO. At GO the watch switches to swimming, and GO is the exact set start, with no 15-second snap, when Apple's first lap of the set starts within 30 s after it. A press during the 3-2-1 cancels it.
- **Start, no press:** when Apple reports a lap while resting, the watch switches to swimming, and the set starts at Apple's first lap start snapped to the nearest `:00/:15/:30/:45` of the workout clock. Apple's set start is not used when there is a lap, because it can begin long before the first lap (on Dec 18 it began 35 s early, at the start of the workout).
- **Apple's set end is too late to use:** on watchOS 27.3 Apple reported each set's end 25–94 s after the set, together with the first lap of the next set. Apple's lap reports arrive 5–9 s after each lap. So JustSwim ends a set when the swimmer presses the side buttons and works out the set from Apple's laps.
- **End, side buttons:** the swimmer touches the wall, then presses the side buttons. The set ends at the strongest accelerometer reading of at least 2.5 g in the 3 s before the press (the wall touch). If there is none, the set ends 1 s before the press, or at the end of Apple's last lap if that lap ended earlier (the swimmer pressed late).
- **Haptics at the end of a set:** a click when the press is waiting for Apple's last lap; when the set is finished, a success haptic if it ended at a wall touch, otherwise a notification haptic.
- **Estimate while waiting for the last lap:** the press switches to resting right away and shows an estimated pace, dimmed with a small spinner. The estimate counts the laps Apple has reported plus the last lap. When Apple reports a lap that ends within 8 s of the set end, the set is finished with Apple's laps. After 20 s without it: with a wall touch, the estimate becomes the set; without one, the swimmer was not swimming at the press, so the set ends at Apple's last reported lap, or is dropped if Apple reported no laps. The next set can start while the last one waits; a lap ending more than 8 s after the set end belongs to the next set.
- **End, no press:** Apple's late set end closes the set with Apple's end time and switches to resting, unless Apple has already reported laps of the next set. Apple's set end is ignored when it overlaps a set that is already finished, which also keeps it from finishing a later set that is waiting for its last lap, and when Apple has reported no laps for it.
- **Ending the workout:** a set waiting for its last lap is finished as if the 20 s wait were over, and a set still being swum ends at the end of the workout.
- Corrected lap and segment events are written to the HealthKit workout as soon as each set is finished. Apple's own event collection is turned off (`shouldCollectWorkoutEvents = false`). Fitness uses these as the workout's Auto Sets (confirmed Dec 18).
- **Average speed:** Fitness's average pace for the workout is the whole workout time divided by distance, rest included (Dec 18: 26:21 for 700 yd showed 3:45/100y). Fitness's total distance comes from Apple's lap count, not from JustSwim's sets. When a workout ends, JustSwim saves the total distance of its sets divided by their total corrected time as the workout's `HKMetadataKeyAverageSpeed`. Apple doesn't say whether Fitness shows this for swims.

## Watch UI
- **Start screen:** the duck mascot bobs on a full-width animated wave, with Start in the water. Pool length and unit sit under the title (default 25 yd; presets 25 yd, 25 m, 50 m, or a custom length; tap the pool length to change it).
- **Duck badge:** the top-left badge on the workout pages is a small duck bobbing on a wave. Animation stops on the always-on display and with Reduce Motion.
- **Mode label:** "SWIMMING", "RESTING" or "PAUSED" in the top-right corner of the Metrics, Sets and Heart Rate pages.
- **Live metrics (swimming):** elapsed clock (read from the HealthKit workout clock each frame; hundredths of a second with the wrist raised, whole seconds on the dimmed screen), total laps, heart rate.
- **Rest view:** last set's corrected pace per 100 (yd/m) (an estimate, dimmed with a spinner, until Apple reports the last lap), best corrected pace of the workout, and the set's distance and corrected time (e.g. "50 YD IN 48.1s"). "Wall touch not found" or "Apple's set time" shows when the set end did not come from a wall touch.
- **Sets page:** below Metrics and above Heart Rate. A table of every set so far: number, distance, corrected time and pace per 100. The best pace is green, times not ended at a wall touch are amber, and a set waiting for Apple's last lap is dimmed. It opens scrolled to the newest set.
- **Heart Rate Zones page:** 5 zones with time in each. Zones come from watchOS 27's preferred workout zones when available; otherwise they use heart-rate reserve from resting HR and estimated max HR (settings overrides take priority).
- **Action button (Apple Watch Ultra):** with Settings > Action Button > Workout > JustSwim, a press starts a JustSwim workout. JustSwim gives it no action during a workout.
- **Controls page:** End, Pause/Resume, Water Lock. Water Lock turns on automatically at start and resume.
- **Summary:** total time, distance, best pace, sets, average heart rate.
- Always-on display: the screen dims.
- Recovers an active workout session after the app relaunches.

## Sensor Logging
- Accelerometer at 50 Hz, written to a CSV file on the watch for each workout.
- Each accelerometer reading is timestamped with the workout clock plus the time since the clock's last update (at most 0.25 s), so readings are not bunched into 0.2 s steps.
- Every side-button press is logged with the wall touch it found (time and strength). Each set keeps its button press time, wall touch time and wall touch strength.
- Every raw Apple workout event is logged with the time it was reported.
- The CSV and a JSON workout record are saved in the watch app's `Application Support/JustSwim/Recordings` folder. Download them with `xcrun devicectl device copy from --domain-type appDataContainer --domain-identifier com.joeldrotleff.JustSwim.watchkitapp`.
- Recorded swims in `Packages/SwimCore/Tests/SwimCoreTests/Recordings` are replayed through the wall touch search and set timing by the unit tests, so changes are checked against real swims:
  - **Dec 16:** no button presses; the test simulates a press 1.5 s after each wall touch.
  - **Dec 18:** the swimmer's own Action button countdowns and side-button presses (the older version, where the Action button started sets). The replay checks lap counts, end times and how each set ended, including a press 19 s after finishing and a set ended with no wall touch.

## Mac Simulator
- One window: the virtual watch on the left, swim controls on the right. The watch screen is interactive (Start, pool picker, End, Pause, Done), with a page picker for Controls, Metrics, Sets and Heart Rate, and an Always-on display toggle.
- "Watch output" lists haptics, Water Lock and HealthKit saves as they happen.
- Controls, each with a one-key shortcut:
  - **Swim:** Side buttons (starts or ends a set, depending on the mode); Push off (Apple's set starts at that moment); Swim a lap (moves the clock forward by the lap time, then Apple counts the lap)
  - **End set:** one button, enabled while swimming. The swimmer touches the wall and presses the side buttons 1 s later, and a setting controls how early or late Apple detects the end (−5 s to +5 s). Late: the tap comes first and Apple follows after that many seconds. Early: Apple closes the set first.
  - **Heart rate:** slider
  - **Scripted sets:** side buttons, then wall touch and side buttons; side buttons, then side buttons with no wall touch; no button presses
- Simulated wall touches go through the same wall touch search as real sensor data. Simulated laps are reported instantly, so the estimate rarely shows in the simulator. Simulated Apple events go through the same path as HealthKit events. Nothing is written to HealthKit.

## Open Work
- Swim with the swimming/resting modes and the Sets page, and check them against the recorded logs.
- Check what the Action button does when pressed during a JustSwim workout now that JustSwim gives it no action (it may fall back to the Action button setting, Apple's Workout app).
- Check whether Fitness shows JustSwim's average speed as the workout's average pace. If it doesn't, the alternative is pausing the workout while resting, which would also drop rest time, and probably heart rate during rest, from the workout.
- Check with more recorded swims that the wall touch search finds the touch and not the jolt of pressing the buttons, and tune the 3 s window and 2.5 g minimum. On Dec 18 all 5 touches it found were 0.1–0.6 s before Apple's lap end and 1.4–2.6 s before the press, with strengths of 2.7–3.2 g.
- Add UI for the resting/max heart rate overrides (the iPhone settings screen was removed; the defaults apply).
