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
- **Push-off cue:** between sets, a traffic-light countdown is shown before each 15-second mark: red, yellow and green one second each in the 3 s before the mark, then "Go!" at the mark. It shows from the moment the set is ended and hides once the next set starts (Action button GO or Apple's first lap).
- **Start, Action button (Apple Watch Ultra):** pressing the Action button shows a full-screen 3-2-1 traffic light (red at 3, yellow at 2, green at 1, then "GO") with a haptic each second. The GO time is the exact set start, with no 15-second snap, when Apple's set start comes within 30 s after it. During a JustSwim workout this works with no Action button setup: on watchOS 27.3 it worked with Settings > Action Button > Workout set to Apple's Workout app. Apple doesn't document this; its docs still say the app must be chosen there. Starting a JustSwim workout with the press when none is running still needs Settings > Action Button > Workout > JustSwim.
- **Apple's set end is too late to use:** on watchOS 27.3 Apple reported each set's end 25–94 s after the set, together with the first lap of the next set. Apple's lap reports arrive 5–9 s after each lap. So JustSwim ends a set when the swimmer presses the side buttons and works out the set from Apple's laps.
- **End, side buttons:** the swimmer touches the wall, then presses Digital Crown + Side Button. The set ends at the strongest accelerometer reading of at least 2.5 g in the 3 s before the press (the wall touch). If there is none, the set ends 1 s before the press, since the press always comes a moment after the finish. A press up to 6 s after Apple has closed the set with its own time still corrects it. There is no hands-free ending.
- **Estimate while waiting for the last lap:** the press shows the rest view right away with an estimated pace, dimmed with a small spinner. The estimate counts the laps Apple has reported plus the last lap, which Apple reports 5–9 s after it ends. When Apple reports a lap that ends within 8 s of the set end, the set is finished with Apple's laps, and the pace and correction are final. After 20 s without it, the estimate becomes the set. A lap ending more than 8 s after the set end starts the next set.
- **Fallback:** with no button press, Apple's late set end closes the set with Apple's end time, and the watch shows "Apple's set time". With a press but no wall touch found, the watch shows "Wall touch not found". When Apple's late set end arrives for a set that is already finished, it is ignored.
- Corrected events are written to HealthKit 6 s after each set closes, so a late side-button press can still change them.
- Corrected lap and segment events are written to the HealthKit workout. Apple's own event collection is turned off (`shouldCollectWorkoutEvents = false`).

## Watch UI
- **Start screen:** the duck mascot bobs on a full-width animated wave, with Start in the water. Pool length and unit sit under the title (default 25 yd; presets 25 yd, 25 m, 50 m, or a custom length; tap the pool length to change it).
- **Duck badge:** the top-left badge on the workout pages is a small duck bobbing on a wave. Animation stops on the always-on display and with Reduce Motion.
- **Live metrics:** elapsed clock (read from the HealthKit workout clock each frame; hundredths of a second with the wrist raised, whole seconds on the dimmed screen), total laps, heart rate, paused state.
- **Rest view:** last set's pace per 100 (yd/m) (an estimate, dimmed with a spinner, until Apple reports the last lap), best pace of the workout, set distance and time, and the correction: corrected time minus Apple's time (e.g. `+0.3s` when Apple undercounted).
- **Heart Rate Zones page:** 5 zones with time in each. Zones come from watchOS 27's preferred workout zones when available; otherwise they use heart-rate reserve from resting HR and estimated max HR (settings overrides take priority).
- **Controls page:** End, Pause/Resume, Water Lock. Water Lock turns on automatically at start and resume.
- **Summary:** total time, distance, best pace, sets, average heart rate.
- Always-on display: the screen dims and the countdown is hidden.
- Recovers an active workout session after the app relaunches.

## Sensor Logging
- Accelerometer at 50 Hz, written to a CSV file on the watch for each workout.
- Each accelerometer reading is timestamped with the workout clock plus the time since the clock's last update (at most 0.25 s), so readings are not bunched into 0.2 s steps.
- Every side-button press is logged with the wall touch it found (time and strength). Each set keeps its button press time, wall touch time and wall touch strength.
- Every raw Apple workout event is logged with the time it was reported.
- The CSV and a JSON workout record are saved in the watch app's `Application Support/JustSwim/Recordings` folder. Download them with `xcrun devicectl device copy from --domain-type appDataContainer --domain-identifier com.joeldrotleff.JustSwim.watchkitapp`.
- Recorded swims in `Packages/SwimCore/Tests/SwimCoreTests/Recordings` are replayed through the wall touch search and set timing by the unit tests, so changes are checked against real swims.

## Mac Simulator
- One window: the virtual watch on the left, swim controls on the right. The watch screen is interactive (Start, pool picker, End, Pause, Done), with a page picker for Controls, Metrics and Heart Rate, and an Always-on display toggle.
- "Watch output" lists haptics, Water Lock and HealthKit saves as they happen.
- Controls, each with a one-key shortcut:
  - **Swim:** Action button (3-2-1); Push off (Apple's set starts at that moment, so the only start correction is the snap to the 15-second clock); Swim a lap (moves the clock forward by the lap time, then Apple counts the lap)
  - **End set:** one button. The swimmer touches the wall and presses the side buttons 1 s later, and a setting controls how early or late Apple detects the end (−5 s to +5 s). Late: the tap comes first and Apple follows after that many seconds. Early: Apple closes the set first. Press-without-touch and no-press endings are covered by the scripted sets.
  - **Clock and heart rate:** Skip to next countdown, heart rate slider
  - **Scripted sets:** wall touch then side buttons, side buttons with no wall touch, no button press
- Simulated wall touches go through the same wall touch search as real sensor data. Simulated laps are reported instantly, so the estimate is not shown in the simulator. Simulated Apple events go through the same path as HealthKit events. Nothing is written to HealthKit.

## Open Work
- Record real pool workouts on a physical Apple Watch and pull the logs from the app container.
- Check which raw `HKWorkoutEvent` types and timing Apple actually emits, and how Fitness shows the corrected sets.
- Check with recorded swims that the wall touch search finds the touch and not the jolt of pressing the buttons, and tune the 3 s window and 2.5 g minimum.
- Add UI for the resting/max heart rate overrides (the iPhone settings screen was removed; the defaults apply).
