# Pool Swim Tracker — Minimal PRD

## Overview
- Personal watchOS swimming workout app designed to look and feel very similar to Apple's built-in Pool Swim Workout app.
- Solves Apple Watch's inaccurate Auto Set timing so the swimmer gets exact set times and pace—both live on the watch and saved cleanly to Apple Fitness.

## HealthKit & Fitness Integration
- Use `HKWorkoutSession` + `HKLiveWorkoutBuilder` so workouts, heart rate, calories, and adjusted Auto Sets display properly in Apple's Fitness app.
- Intercept Apple's auto-detected swim events (e.g., via `shouldCollectWorkoutEvents = false`), adjust set start/end timestamps using the rules below, and write the adjusted sets back to the workout.
- Enable Water Lock automatically during active workouts.

## Pool Configuration
- Default to a **25-yard** pool.
- Include a simple way to switch pool length and units (yards or meters).

## Precision Set Detection (Hands-Free)
- **Set start (15-second clock snapping):**
  - Display the total elapsed workout time prominently (e.g., `23:22`) so the swimmer can always push off at exact `:00`, `:15`, `:30`, or `:45` marks.
  - Take the set start time reported by Apple's Auto Set detection and snap it to the nearest 15-second interval of the workout clock.
- **Set end (watch-hand wall tap):**
  - The swimmer finishes each set by tapping the wall with their watch hand.
  - Detect the wall tap via accelerometer (with a tunable threshold).
  - Wait until both the wall tap is detected and Apple reports the set has ended, then adjust the set end time to the wall-tap timestamp.
  - Show a brief `"Calculating..."` state while waiting for Apple to finalize the set.
- **Fallback:**
  - If Apple ends a set and no wall tap was detected, fall back to Apple's set end time and show a small `"Tap not detected"` indicator at the bottom of the screen.

## Watch UI & Post-Set Stats
- Mirror Apple's native Pool Swim layout closely (elapsed workout time, distance/laps, heart rate, etc.), omitting music/media playback controls and Activity rings UI.
- Include the Heart Rate Zones view like Apple's native Watch Workout app.
- Immediately after finishing a set (during rest), prominently show the **last set's equivalent 100-yard (or 100-meter) pace**—for example, `2 × 25y` in `55s` displays `1:50/100y`—alongside the **best 100y/100m pace of the workout** (plus set distance and time).

## Companion iOS App & Tap-Detection Logging
- Include a companion iOS app that lists and shows a detailed view of all workouts recorded by this watch app.
- Display extra debugging metadata per workout (e.g., Apple's raw Auto Set times vs. adjusted times, detected wall taps, thresholds, and fallback states).
- Record the exact sensor/event data used for wall-tap detection during each workout, sync it to the iOS app, and allow exporting it via the iOS share sheet for offline analysis and tuning.

## Simulator Testing & Virtual Swimmer Harness
- Real-world pool testing is slow and hard to iterate on, so build a thorough watchOS simulator testing setup to exercise the full UX end-to-end.
- Plan for a "virtual swimmer" test harness (e.g., a companion/debug controller) that can simulate workout events—pushing off to start a set, flip turns/laps, wall taps, and resting/Apple Auto Set completion—and feed them directly into the watch app so UI states (`Calculating...`, adjusted pace, `Tap not detected`, etc.) can be tested interactively. (Exact architecture TBD.)
