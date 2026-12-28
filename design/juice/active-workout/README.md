# The workout in progress (Juice, Dec 2026)

Two directions for one screen in three states: a workout in progress, the day's other routines opened over it, and an
indoor run typed in. Sample data only. `a.html` and `b.html` are Juice's pages, `a.png` and `b.png` captures of them,
and `built-*.png` the app in the simulator on sample data.

- **A:** a tile per set. Last time's number sits under the big one and the step up is spelled out ("+5").
- **B (built):** one short row per set. The number to aim for is the input's own number, dimmed until it is typed or
  ticked; what the set was last time sits small at the trailing edge of the same box, with an arrow while today asks
  for more. A count in the top bar ("2/5") opens Today as a sheet that stops below the clock. The run is a card per
  section, a dashed Add Section, and the total on a card warmed by the accent.

B was built because the complaint it answers is about room: it fits about a third more sets on the screen.

## What differs from B, and why

- **Type, spacing, radii and colours are SharedUI's**, the nearest role or token to each of Juice's values, so the
  screen follows the theme. Inputs and buttons keep the 44-point tap height, where Juice drew 26 to 34.
- **A ticked set** keeps the app's tick (the accent, as everywhere else) and its tinted row; Juice drew a white tick
  and lighter inputs.
- **No letter badge beside the exercise name.** The head already carries the goal and record icons; the chart and
  menu buttons are narrower than Juice's so a name keeps its line, and a long name with two icons still wraps.
- **The clock reads "12:56"**, the app's one clock format, not "12m :56s".
- **Top bar:** the system's, so the title is centred and the count shares a capsule with Finish.
- **The rest bar** is the app's existing one.
- **Today sheet:** a done row is struck through as in the rest of the app; a routine with steps keeps its fold and
  its own progress line; the list shows what is due today, so the count is of those.
- **Treadmill:** a section gets a small remove button once there are two (Juice drew none); "Use a Timer Instead" sits
  under the total, not at the foot, and is absent once a run is saved or a workout is open; a time that can't be read
  says so under its section.
- **A ramp set** shows its share ("70%") where last time's number would be, and a target met shows a seal there.
- **Mac:** workouts are logged on the phone, so none of this screen exists there.
