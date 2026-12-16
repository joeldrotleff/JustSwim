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
- **Start:** Apple's set start, snapped to the nearest `:00/:15/:30/:45` of the workout clock.
- **Push-off cue:** between sets, a traffic-light countdown is shown before each 15-second mark: red, yellow and green one second each in the 3 s before the mark, then "Go!" at the mark. It shows from the moment the set end is detected and hides once the next set starts (Action button GO or Apple's first lap).
- **Start, Action button (Apple Watch Ultra):** pressing the Action button shows a full-screen 3-2-1 traffic light (red at 3, yellow at 2, green at 1, then "GO") with a haptic each second. The GO time is the exact set start, with no 15-second snap, when Apple's set start comes within 30 s after it. During a JustSwim workout this works with no Action button setup: on watchOS 27.3 it worked with Settings > Action Button > Workout set to Apple's Workout app. Apple doesn't document this; its docs still say the app must be chosen there. Starting a JustSwim workout with the press when none is running still needs Settings > Action Button > Workout > JustSwim.
- **Apple's set end is too late to use:** on watchOS 27.3 Apple reported each set's end 25–94 s after the set, together with the first lap of the next set. Apple's lap reports arrive 5–9 s after each lap. So JustSwim ends a set on the swimmer's own signal and works out the set from Apple's laps.
- **End, hands-free (wall finish):** the swimmer touches the wall and stays still. A wall finish is an accelerometer spike of at least 2.5 g followed by 4 s of stillness (standard deviation of the acceleration magnitude below 0.13). The set ends at the spike, the strongest one in the 3 s before the stillness began. Turns are not followed by stillness, so they are not mistaken for finishes. A finish within 10 s of the set's start is ignored.
- **End, side buttons:** pressing Digital Crown + Side Button ends the set at the press. A wall finish within 8 s of the press moves the end to the wall touch. A press up to 6 s after the set has closed still corrects it.
- **Waiting for the last lap:** after a wall finish or side-button press, the rest view shows right away with a spinner in place of the set's pace. When Apple reports a lap that ends within 8 s of the set end, the set is finished with that lap. After 20 s without it, the set is finished with the laps reported so far. A lap ending more than 8 s after the set end starts the next set.
- **Fallback:** with no wall finish and no side-button press, Apple's late set end closes the set with Apple's end time, and the watch shows "Tap not detected". A wall finish up to 6 s after Apple's end time still corrects it. When Apple's late set end arrives for a set that is already finished, it is ignored.
- Corrected events are written to HealthKit 6 s after each set closes, so a late wall finish or side-button press can still change them.
- Corrected lap and segment events are written to the HealthKit workout. Apple's own event collection is turned off (`shouldCollectWorkoutEvents = false`).

## Watch UI
- **Start screen:** the duck mascot bobs on a full-width animated wave, with Start in the water. Pool length and unit sit under the title (default 25 yd; presets 25 yd, 25 m, 50 m, or a custom length; tap the pool length to change it).
- **Duck badge:** the top-left badge on the workout pages is a small duck bobbing on a wave. Animation stops on the always-on display and with Reduce Motion.
- **Live metrics:** elapsed clock (read from the HealthKit workout clock each frame; hundredths of a second with the wrist raised, whole seconds on the dimmed screen), total laps, heart rate, paused state.
- **Rest view:** last set's pace per 100 (yd/m), best pace of the workout, set distance and time, and the correction: corrected time minus Apple's time (e.g. `+0.3s` when Apple undercounted).
- **Heart Rate Zones page:** 5 zones with time in each. Zones come from watchOS 27's preferred workout zones when available; otherwise they use heart-rate reserve from resting HR and estimated max HR (settings overrides take priority).
- **Controls page:** End, Pause/Resume, Water Lock. Water Lock turns on automatically at start and resume.
- **Summary:** total time, distance, best pace, sets, average heart rate.
- Always-on display: the screen dims and the countdown is hidden.
- Recovers an active workout session after the app relaunches.

## Sensor Logging
- Accelerometer at 50 Hz, written to a CSV file on the watch for each workout.
- Every accelerometer spike of at least 2.5 g is logged (at most one per second).
- Every wall finish detection is logged with its spike time and strength, when the stillness began, when it was detected, the stillness motion and the thresholds used.
- Every raw Apple workout event is logged with the time it was reported.
- The CSV and a JSON workout record are saved in the watch app's `Application Support/JustSwim/Recordings` folder. Download them with `xcrun devicectl device copy from --domain-type appDataContainer --domain-identifier com.joeldrotleff.JustSwim.watchkitapp`.
- Recorded swims in `Packages/SwimCore/Tests/SwimCoreTests/Recordings` are replayed through the detector and set timing by the unit tests, so threshold changes are checked against real swims.

## Mac Simulator
- One window: the virtual watch on the left, swim controls on the right. The watch screen is interactive (Start, pool picker, End, Pause, Done), with a page picker for Controls, Metrics and Heart Rate, and an Always-on display toggle.
- "Watch output" lists haptics, Water Lock and HealthKit saves as they happen.
- Controls, each with a one-key shortcut:
  - **Swim:** Action button (3-2-1); Push off (Apple's set starts at that moment, so the only start correction is the snap to the 15-second clock); Swim a lap (moves the clock forward by the lap time, then Apple counts the lap)
  - **End set:** one button. The swimmer taps the wall, and a setting controls how early or late Apple detects the end (−5 s to +5 s). Late: the tap comes first and Apple follows after that many seconds. Early: Apple closes the set first. Side-button and missed-tap endings are covered by the scripted sets.
  - **Clock and heart rate:** Skip to next countdown, heart rate slider
  - **Scripted sets:** wall tap then side buttons, 4 laps hands-free, tap not detected
- Simulated taps go through the same detector as real sensor data, and simulated Apple events go through the same path as HealthKit events. Nothing is written to HealthKit.

## Open Work
- Record real pool workouts on a physical Apple Watch and pull the logs from the app container.
- Check which raw `HKWorkoutEvent` types and timing Apple actually emits, and how Fitness shows the corrected sets.
- Tune the wall finish detection (spike threshold, stillness window and limit) with more recorded swims. It is tuned on one swim so far. Kickboard sets keep the watch arm still while kicking, so a wall touch on a kick turn may be mistaken for a finish.
- Add UI for the resting/max heart rate overrides (the iPhone settings screen was removed; the defaults apply).
