# Forge on Apple Watch: runs and lifting from the wrist

## Outcome

A Forge app on Apple Watch that runs the whole workout from the wrist, so the phone can stay behind: on an outdoor run (Watch and earbuds only) and in the gym.

## Runs

- Pick a running workout (for example "Easy Run") and tap start.
- One simple live screen: time, distance, pace, heart rate.
- A wrist tap at each mile. Auto-pause when you stop (at a light, say). No voice.
- Forge records the run itself (a HealthKit workout session with a route builder), not Apple's Workout app.
- The run is also saved to Apple Health.
- Afterwards, in Forge on iPhone and Mac: the route on a map, with splits.

## Lifting

- Start a routine on the wrist.
- See each exercise with last time's weight and reps; adjust and log sets.
- Feel the rest timer (a tap when rest is over).
- See the routine's "Before you work out" and "After you work out" steps.
- Syncs to the phone later.

## Success

A run and a lifting session done without touching the phone, both in Forge afterwards, the run with its map.

## Constraints

- Simple, and Forge-native.
- Works with no phone nearby: the Watch keeps everything and syncs when it can.
- Route data is personal: it lives only in the user's own Forge store and hub, never in this repo (code, tests, docs, screenshots). Tests and previews use made-up routes.

## Out of scope

Intervals, pace targets, coaching, voice cues, indoor-run tracking, editing routines on the Watch, music controls, sharing.
