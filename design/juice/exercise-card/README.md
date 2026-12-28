# Exercise card (Juice)

`d.html` / `d.png`: one Juice design (generation `gen_rA0dMmyrJWQDLvbpMpFwyD0q`, built on the set-row design in
`../active-workout/c.html`) for the exercise card in an open workout: the title without a bracket that repeats the
equipment, a symbol before the equipment's word, the note in full, and a "Swap" bar for the exercises that can be done
instead.

Built from it (`ExerciseCard` in `UI/Sources/ForgeUI/Views/ActiveWorkoutView.swift`):
- the Swap bar: an inset bar with "Swap" and one bordered chip per alternative; a tap switches;
- the note: every line shows, with a thin accent rule down its side once something is written.

What differs from the picture:
- no round letter badge before the title;
- colours, type and spacing come from SharedUI's tokens, and each chip keeps a 44 point tap height;
- a symbol is drawn only for equipment SF Symbols has a readable one for (dumbbell, barbell, bodyweight); a machine,
  kettlebell, plate, band and straps show the word alone.
