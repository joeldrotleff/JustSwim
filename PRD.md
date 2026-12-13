# JustSwim — Product Requirements

## Problem
Apple Watch's Pool Swim workout detects set start and end late, so set times and pace are off by seconds. JustSwim is a personal watchOS pool swim app that looks like Apple's, fixes the set timing, and saves the corrected sets to Apple Health and Fitness.

## Platforms & Structure
- **watchOS app** (`JustSwimWatch`, watchOS 26+): records the workout.
- **iOS companion** (`JustSwim`, iOS 27+): workout inspector, settings, and Virtual Swimmer controller.
- **`Packages/SwimCore`**: shared, platform-independent logic with Swift Testing unit tests.
- Xcode JSON project format (`JustSwim.xcodeproj/project.xcproj`) with folder-synchronized groups. One build configuration; no `#if DEBUG`.

## Set Timing
- **Start:** snap the set start to the nearest `:00/:15/:30/:45` of the workout clock. The anchor is an accelerometer push-off spike within 12 s before Apple's start, or Apple's start if there is none.
- **Push-off cue:** a traffic-light countdown (red → yellow → green "Go!") is shown in the 4 s before each 15-second mark.
- **Start, Action button (Apple Watch Ultra):** pressing the Action button shows a full-screen 3-2-1 traffic light (red at 3 and 2, yellow at 1, green "GO") with a haptic each second. The GO time is the exact set start, with no 15-second snap, when Apple's set start comes within 30 s after it. If no workout is running, the press starts one first. Requires Settings > Action Button > Workout > JustSwim.
- **End, hands-free:** the swimmer taps the wall with the watch hand. An accepted accelerometer tap within 20 s before or 2 s after Apple's set end becomes the set end time.
- **End, side buttons:** pressing Digital Crown + Side Button marks the set end explicitly. The nearest wall tap within 8 s is used, or the button time if there is none. A press up to 6 s after Apple has already closed the set still corrects that set.
- **Fallback:** with no tap, Apple's end time is used and the watch shows "Tap not detected".
- After a tap or button press, the watch shows "Calculating..." until Apple closes the set (15 s timeout).
- Corrected lap and segment events are written to the HealthKit workout. Apple's own event collection is turned off (`shouldCollectWorkoutEvents = false`).

## Watch UI
- **Start screen:** pool length and unit (default 25 yd; presets 25 yd, 25 m, 50 m, or a custom length), then Start.
- **Live metrics:** elapsed clock, set distance, total laps, heart rate, paused state.
- **Rest view:** last set's pace per 100 (yd/m), best pace of the workout, set distance and time, and how far the corrected time differs from Apple's (e.g. `+0.3s`).
- **Heart Rate Zones page:** 5 zones with time in each. Zones come from watchOS 27's preferred workout zones when available; otherwise they use heart-rate reserve from resting HR and estimated max HR (settings overrides take priority).
- **Controls page:** End, Pause/Resume, Water Lock. Water Lock turns on automatically at start and resume.
- **Summary:** total time, distance, best pace, sets, average heart rate.
- Always-on display: the screen dims and the countdown is hidden.
- Recovers an active workout session after the app relaunches.

## Sensor Logging
- Accelerometer at 50 Hz, written to a CSV file on the watch for each workout.
- Every push-off and wall-tap spike is logged, including near misses below the threshold.
- Every raw Apple workout event is logged.
- The CSV and a JSON workout record are sent to the iPhone with `WCSession.transferFile`.

## iOS Companion
- **Workouts list:** all synced workouts; Debug Mode workouts are tagged "SIMULATED".
- **Workout detail:** summary; Apple raw vs. corrected time for each set, with how the start and end were chosen; push-off and wall-tap candidates; raw HealthKit events; Share Sheet export of the CSV and JSON.
- **Settings** (synced to the watch): default pool, wall-tap threshold (1.5–6.0 g, default 3.2), push-off threshold (1.3–4.0 g, default 2.0), tap cooldown (0.5–4.0 s, default 1.5). The settings model also has resting/max HR overrides, but they have no UI yet.

## Debug Mode & Virtual Swimmer
- A runtime toggle in the iOS app, synced to the watch over WatchConnectivity. It cannot be changed during a workout. Works in Simulator and on real hardware.
- In Debug Mode the watch runs a simulated engine. Nothing is written to HealthKit, and Water Lock is skipped.
- The iOS controller can send these commands:
  - start, pause/resume, and end the workout
  - push off, complete a lap (choose the stroke), tap the wall (adjustable g)
  - side buttons end set, Apple ends set
  - set heart rate, jump the clock
  - run scripted scenarios: tap + side buttons, long underwater glide, 4 × 25 hands-free, missed tap
- Simulated taps and push-offs go through the same detectors as real sensor data.

## Open Work
- Record real pool workouts on a physical Apple Watch and sync the logs.
- Check which raw `HKWorkoutEvent` types and timing Apple actually emits, and how Fitness shows the corrected sets.
- Tune the wall-tap and push-off thresholds and filtering from the real accelerometer logs.
- Add UI for the resting/max heart rate overrides.
