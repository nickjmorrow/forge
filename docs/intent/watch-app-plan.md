# Watch app: slices

Each slice ships on its own (main, CI, deployed, checked). See `watch-app.md` for the intent.

Look: Tactile Cards (rounded tiles like the iPhone cards, big tap targets, run stats in a 2×2 grid, rest as a bar that empties), in the existing Forge theme.

## How data moves

- The Watch keeps its own Forge store and works with no phone nearby.
- The hub is reachable only on the private network the phone and Mac use, which the Watch can't join. So the Watch hands finished workouts (and the route) to the iPhone app over WatchConnectivity when the phone is next in reach; the phone saves them and syncs to the hub as today. Routines and last-time numbers go the other way, phone to Watch.
- A run is recorded with a HealthKit workout session and a route builder, so it is also in Apple Health.
- The Watch follows the phone's groups: Strength (routines of kind strength), Cardio (kind cardio, started outdoors or indoors, which sets the workout's `place`), and Bodyweight (a day's sets, no session). A routine's `kind` and a workout's `kind` and `place` already exist in the model and sync like any other field.

## Slice A: runs

- watchOS target embedded in the iPhone app (HealthKit, location while in use, workout background mode).
- Watch: pick a Cardio session, then Outdoors or Indoors; live (time, distance, pace, heart rate), auto-pause, a tap each mile, summary. Indoors records time and heart rate only (no GPS, no route).
- Model: a workout gains an optional route (time-stamped points) and per-mile splits; migration; connector and CLI read them.
- iPhone and Mac: run detail with the route on a map and splits.
- Checked: unit tests for distance, pace, splits and auto-pause on made-up tracks; the Watch simulator with a simulated route. Real GPS, heart rate and HealthKit saving only on his Watch.

## Slice B: lifting on the Watch

- Strength list, the before steps (short lines, a step may open a guide), each exercise with last time's numbers, Digital Crown to adjust, log a set, rest timer with a tap, after steps (optional), finish.
- The workout reaches the phone and then the hub; the phone shows it like any other.

## Slice C: polish

- Bodyweight from the wrist: today's sets and bests for each exercise, log a set with the Digital Crown; it joins the same day's log the phone shows.

- Complications or a Smart Stack widget to start a run, workout resume after the app is closed, edge cases (no GPS, Watch out of battery mid-run, a run started with no routines synced yet).
