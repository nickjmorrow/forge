# How Forge suggests targets

An exercise in a routine can have a rep range (for example 8–12). When you start that routine, each working set shows a
target as ghost numbers: tick the set to take them, or type your own. "Why This Target" in the exercise's menu says the
rule that decided today's numbers and how far each of last time's sets is from a step up ("Why No Target" when there
are none). The corner of an input says how much more than last time its number is. A set that meets its target gets a small mark, and the
summary counts the exercises that met theirs ("3 of 5 targets hit"). Nothing is said about a target not met. History
shows each set's target beside what was done. The engine is `Overload` in ForgeCore, so the Watch can use it too.

Weight and reps, weighted bodyweight and reps-only exercises get targets. Warm-up and ramp-up sets are left out, and off
days are never used. An exercise done instead of another (an alternative) uses its own history.

## Turning targets off

- **For one exercise:** set its rep range to "No targets"; the sets come in as the routine has them.
- **Everywhere:** Settings, Training, "Suggested targets".
- **For a day:** an off day sets the targets aside and fills in lighter numbers instead.

## The rules

Forge looks back over the last six sessions of the exercise.

1. **No history, or no rep range:** no target.
2. **A break of 3 weeks or more:** the same as last time. **Six weeks or more:** about 10% lighter, to ease back in.
3. **Three sessions in a row at the same weight with no more total reps:** a small step back (about 10% lighter) to
   build up again.
4. **A tougher day** (last time's best set, as an estimated one-rep max, under 95% of the session before's): the same
   numbers again. The best set rather than the total, so a day with fewer sets doesn't count.
5. **Add reps** (double progression): one more rep on each set below the top of the range.
6. **Add weight:** once every set reached the top of the range, the weight goes up one step and the reps go back to the
   bottom of the range.
7. **A step too big for the weight:** when one step is more than 10% of the working weight (2.5 kg on a 12 kg dumbbell),
   the reps go three past the top of the range before the weight goes up.
8. **Reps only (bodyweight):** one more rep on each set, up to the top of the range; at the top, the same again (or a
   harder version, which is your call).

**The weight step** is the exercise's own if you set one (routine editor, "Weight step"); otherwise the step you take
most often between sessions on that kind of equipment, learned from your history; otherwise 5 lb or 2.5 kg.

## Where the rules come from

- Rules 5 and 6 follow the ACSM position stand on progression [1]: a 2–10% increase in load "when the individual can
  perform the current workload for one to two repetitions over the desired number on two consecutive training sessions".
  Forge uses one session, the simpler form for most lifters.
- Rule 7 uses the same 2–10% ceiling [1] together with the finding that adding reps works about as well as adding load
  for muscle growth [2]. The "three extra reps" is a rule of thumb, not from a study.
- The one-more-rep step in rules 5 and 8 is a rule of thumb; no study sets that number.
- Rules 2 to 4 (breaks, stalls, tougher days) are coaching rules, not trials: the stall rule follows the usual "cut
  about 10% and climb again" advice [3]; the 3- and 6-week thresholds and the 95% line for a tougher day are Forge's own choices.

Not built, considered from the same research:

- **Deload weeks:** not scheduled automatically; the evidence for them is thin [4], and a one-week break gave no extra
  muscle growth in one trial [5].
- **Effort ratings (RPE, reps in reserve):** lifters misjudge reps left by about one on average [6], so a logged rating
  could adjust the step but is noisy.

## Sources

1. American College of Sports Medicine. Progression models in resistance training for healthy adults. *Med Sci Sports
   Exerc* 2009;41(3):687–708. https://pubmed.ncbi.nlm.nih.gov/19204579/
2. Plotkin D et al. Progressive overload without progressing load? *PeerJ* 2022;10:e14142.
   https://peerj.com/articles/14142
3. StrongLifts 5×5, "How to Overcome Failure". https://stronglifts.com/stronglifts-5x5/failure/
4. Bell L et al. Integrating deloading into strength and physique sports training programmes: an international Delphi
   consensus. *Sports Med Open* 2023;9:87. https://pmc.ncbi.nlm.nih.gov/articles/PMC10511399/
5. Coleman M et al. Gaining more from doing less? One-week deload. *PeerJ* 2024;12:e16777.
   https://peerj.com/articles/16777
6. Halperin I et al. Accuracy in predicting repetitions to task failure in resistance exercise. *Sports Med*
   2022;52(2):377–390. https://pubmed.ncbi.nlm.nih.gov/34542869/
