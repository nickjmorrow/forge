# The workout in progress (Juice, Dec 2026)

Three designs for one screen: a workout in progress, the day's other routines opened over it, and an indoor run typed
in. Sample data only. `a.html`, `b.html` and `c.html` are Juice's pages, the `.png` beside each a capture of it, and
`built-*.png` the app in the simulator on sample data.

- **A:** a tile per set. Last time's number sits under the big one and the step up is spelled out ("+5").
- **B:** one short row per set, with last time's number small at the trailing edge of each input. Its Today sheet and
  treadmill entry are the ones built.
- **C (the set rows built):** B's rows with last time back in a column of its own ("135 x 5") and only the increase
  in the corner of the input ("+5"). Drawn after B was shown and the answer was that last time should have its own
  column and need not sit inside the input.

So the screen is C's exercise card with B's Today sheet and treadmill entry: the number to aim for is the input's own
number, dimmed until it is typed or the set is ticked; a count in the top bar ("2/5") opens Today as a sheet that
stops below the clock; the run is a card per section, a dashed Add Section, and the total on a card warmed by the accent.

## What differs from the designs, and why

- **Type, spacing, radii and colours are SharedUI's**, the nearest role or token to each of Juice's values, so the
  screen follows the theme. Inputs and buttons keep the 44-point tap height, where Juice drew 26 to 40.
- **A ticked set** keeps the app's tick (the accent, as everywhere else) and its tinted row; Juice drew a white tick
  and lighter inputs.
- **The corner of an input** follows what is typed: the increase is of the typed number once there is one, and goes
  when the number is no increase. A time shows an arrow, since a time can't be written as "+n".
- **No letter badge beside the exercise name.** The head already carries the goal and record icons; the chart and
  menu buttons are narrower than Juice's so a name keeps its line, and a long name with two icons still wraps.
- **Top bar:** the system's, so the title is centred and the count shares a capsule with Finish.
- **The rest bar** is the app's existing one, and the Off day chip stays beside the clock (C left it out).
- **A warm-up worked out from the working weight** shows its share ("70%") in the last-time column, under the same W
  as any warm-up; a target met shows a seal beside last time. Tapping a set's letter or number names its kind.
- **A number to aim for that eases back** shows the drop in the corner ("−5"), dimmed.
- **Rep range** is in the exercise's "…" menu, with the range in use shown under it.
- **Today sheet (B):** a done row is struck through as in the rest of the app; a routine with steps keeps its fold and
  its own progress line; the list shows what is due today, so the count is of those.
- **Treadmill (B):** a section gets a small remove button once there are two (Juice drew none); "Use a Timer Instead"
  sits under the total, not at the foot, and is absent once a run is saved or a workout is open; a time that can't be
  read says so under its section.
- **Mac:** workouts are logged on the phone, so none of this screen exists there.
