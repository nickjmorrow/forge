#!/usr/bin/env python3
"""Forge MCP server (stdio). A thin wrapper: every tool runs the `forge` CLI, so the CLI and Claude behave identically.

Environment: FORGE_DB (database file, default ~/Library/Application Support/Forge/forge.sqlite), FORGE_BIN (path to forge,
default `forge` on PATH or ~/.local/bin/forge). Everything Claude writes is recorded as author `claude`, so undo_claude can revert it.
"""
import json
import os
import shutil
import subprocess
import sys

PROTOCOL = "2025-06-18"
FORGE = os.environ.get("FORGE_BIN") or shutil.which("forge") or os.path.expanduser("~/.local/bin/forge")

INSTRUCTIONS = (
    "Forge is the user's workout tracker (it replaces Hevy). The Library is everything kept to do again: the exercises, the routines (strength workouts, cardio sessions, bodyweight lists) and the guides. Also here: logged workouts, bodyweight, guides (shown as Routines in the app: step lists to read through, such as mobility, flexibility and bodyweight; read through and marked done for a day, with how often each is done: guide_stats), and the plan (how often each kind of training is meant to happen, with this week's progress: list_plan). "
    "Weights are stored in kg; give weightLb in inputs when the user speaks in pounds, and tell them pounds. "
    "Anything the app can do you can do, including deleting custom exercises. Everything you write is logged as Claude and undone with undo_claude. "
    "Before a bulk change (removing an exercise from every routine, merging exercises) use preview_remove_exercise or list the matches first and tell the user what will change. "
    "Deleting an exercise that has history needs merge_into (history moves to the other exercise) or force (history is removed): ask which. "
    "For progress questions use exercise_prs, exercise_history, weekly_sets, or sql (call schema first)."
)


def S(desc, **props):
    return ({"type": "object",
             "properties": {k: {"type": v[0], "description": v[1], **({"items": {"type": "string"}} if v[0] == "array" else {})} for k, v in props.items()},
             "required": [k for k, v in props.items() if len(v) < 3], "additionalProperties": False}, desc)


def opt(args, flag, value):
    # "--flag=value" so a value that starts with "-" is not mistaken for another option
    return args + [f"{flag}={value}"] if value not in (None, "") else args


def put_json(base, a, key):
    value = a[key]
    return base + ["--json", value if isinstance(value, str) else json.dumps(value)]


ICON_SYMBOLS = ["figure.flexibility", "figure.cooldown", "figure.taichi", "figure.arms.open", "figure.yoga", "figure.pilates", "figure.mind.and.body",
                "figure.rolling", "figure.run", "figure.walk", "figure.hiking", "figure.outdoor.cycle", "figure.indoor.cycle", "figure.rower",
                "figure.strengthtraining.functional", "figure.strengthtraining.traditional", "dumbbell.fill", "figure.core.training", "figure.cross.training",
                "figure.highintensity.intervaltraining", "figure.jumprope", "figure.stair.stepper", "figure.elliptical", "figure.pool.swim", "figure.climbing",
                "figure.boxing"]
ICON_TEXT = ("icon? (the SF Symbol shown beside it, one of: " + ", ".join(ICON_SYMBOLS) + "; pick one that fits what it is and differs from the others; "
             "left out keeps the current icon, and a new one gets one suggested by its title; \"\" clears it)")
ROUTINE_SHAPE = ("A routine object: {title, id?, folder?, position?, " + ICON_TEXT + ", alternatives?: [routine id, ..] (routines that are versions of the same thing, like an indoor and an outdoor run: one done fills the day's slot; omit to keep, [] to clear), fixedOrder?: true (finishing a workout never reorders the exercises), exercises: [{exercise: 'Exact Name' (or exerciseID), notes?, restSeconds?, supersetID?, repsMin? and repsMax? (the rep range the exercise progresses in, e.g. 8 and 12; omit both for no targets), stepKg? or stepLb? (the weight a target adds when it steps up; omit to learn it from history), goals?: [goal id or exact name] (what the exercise is there for in this routine: list_goals; send them back as you read them), alternatives?: ['Exact Name' or id, ..] (exercises that can be done instead of this one: 'do this OR this'), phase?: before|after (the exercise sits in 'Before you work out' or 'After you work out' instead of the lifting; send it back as you read it), "
                 "sets: [{weightLb or weightKg, reps, type?: normal|warmup|failure|drop, durationSeconds?, distanceMeters?, rpe?, rampPercent? (a ramp-up set: this share, e.g. 0.5, of the first working weight, filled in when the workout starts; always a warm-up)}]}]}. "
                 "before? and after?: {steps: [{text (one short line, e.g. 'Mobility, 3 min'), guideID? (a guide the step opens)}], note? (one short caveat line)}: "
                 "the 'Before you work out' section shown above the lifting and the 'After you work out' section below it (always shown as optional). "
                 "Write them as invitations, never as something skipped or missed. Left out keeps what the routine has; {steps: []} clears one. "
                 "kind?: strength|cardio|bodyweight decides where it shows in the app: Strength workouts, Cardio sessions (started indoors or outdoors), "
                 "or Bodyweight (a daily list of sets logged any time, no session; each day's sets are one workout of kind bodyweight). "
                 "Left out keeps the routine's kind; reads show the kind suggested by the title when none is set. "
                 "place?: indoor|outdoor for a cardio routine (a session started from it records the same; '' clears). "
                 "days?: [1-7] the weekdays it is usually done, 1 = Monday ([] clears): on those days the app lists it first with a small Suggested tag, and says nothing otherwise. "
                 "With an existing id it replaces that routine.")
WORKOUT_SHAPE = ("A workout object: {title, startedAt (ISO-8601, required), endedAt?, notes?, routineID?, offDay?: true for a deliberately lighter session (kept in history, never used as 'last time'), kind?: strength|cardio|bodyweight, place?: indoor|outdoor (cardio; both left out keep what the workout had), id?, exercises: same shape as routines}. "
                 "Reads of an outdoor run also give routePoints, mileSplits and kmSplits ([{meters, seconds}]); the route itself is kept as it was on any write. "
                 "Sets default to completed. With an existing id it replaces that workout.")
GUIDE_SHAPE = ("A guide object: {title, id?, notes? (one line for the whole guide, e.g. reps or hold time), position?, " + ICON_TEXT + ", sections: [{title?, steps: [{name, cue? (how to do it), figure? (a looping line drawing of the movement: send it back exactly as you read it, because leaving it out removes it), goals?: [goal id or exact name] (what the step is there for: list_goals; send them back as you read them)}]}], kind?: mobility|flexibility|other (omit to keep)}. "
               "With an existing id it replaces that guide, so send the whole guide.")
PLAN_SHAPE = ("A plan line: {title, daysPerWeek (1-7; 7 is every day), weekdays? ([1-7], 1 is Monday: the days it may fall on; omit for any day), partOfDay?: morning|afternoon|evening, "
              "routineIDs? (routines whose logged workouts count toward it), guideIDs? (guides whose days marked done count toward it), notes?, position?, id?}. "
              "With an existing id it replaces that line, so send the whole line.")
EXERCISE_SHAPE = ("An exercise object: {name, equipment?, primaryMuscle?, secondaryMuscles?: [..], tracking?: weightReps|repsOnly|weightedBodyweight|assistedBodyweight|duration|weightDuration|distance|distanceDuration, isMainLift? (true for a main lift such as a squat, deadlift or bench press: it stands out in routines and workouts; false clears it), id?}. "
                  "With an existing id only the given fields change.")

# name -> (schema, description, argv builder). Builders return the arguments after `forge`.
TOOLS = {
    "list_exercises": (*S("The exercise library, optionally filtered by text in the name, equipment or muscles.", match=("string", "Text to match", "opt")),
                       lambda a: opt(["exercise", "list"], "--match", a.get("match"))),
    "get_exercise": (*S("One exercise with how many workouts and routines use it, and its personal records.", id=("string", "Exercise id")),
                     lambda a: ["exercise", "show", a["id"]]),
    "put_exercise": (*S("Create an exercise or update fields of one (rename, change muscle, equipment, tracking, main lift).", exercise=("object", EXERCISE_SHAPE)),
                     lambda a: put_json(["exercise", "put"], a, "exercise")),
    "delete_exercise": (*S("Delete an exercise. If it appears in routines or workouts you must give merge_into (history moves to that exercise) or force=true (removed everywhere); otherwise it is refused.",
                           id=("string", "Exercise id"), merge_into=("string", "Exercise id to receive its history", "opt"), force=("boolean", "Remove it from every routine and workout", "opt")),
                        lambda a: opt(["exercise", "delete", a["id"]], "--merge-into", a.get("merge_into")) + (["--force"] if a.get("force") else [])),
    "list_routines": (*S("All routines in order, with their exercises and planned sets."), lambda a: ["routine", "list"]),
    "get_routine": (*S("One routine.", id=("string", "Routine id")), lambda a: ["routine", "show", a["id"]]),
    "put_routine": (*S("Create a routine or replace one (use it to rewrite sets, reorder exercises or build a suggested routine once the user agrees).", routine=("object", ROUTINE_SHAPE)),
                    lambda a: put_json(["routine", "put"], a, "routine")),
    "delete_routine": (*S("Delete a routine. Past workouts from it are kept.", id=("string", "Routine id")), lambda a: ["routine", "delete", a["id"]]),
    "reorder_routines": (*S("Put the routines in a new order. Give every routine id exactly once.", ids=("array", "All routine ids in the new order")),
                         lambda a: ["routine", "reorder", "--"] + list(a["ids"])),
    "list_guides": (*S("All guides (shown as Routines in the app) in order: step lists to read through (mobility, flexibility, bodyweight and similar), each with sections of steps. They are reference only and never logged."), lambda a: ["guide", "list"]),
    "get_guide": (*S("One guide.", id=("string", "Guide id")), lambda a: ["guide", "show", a["id"]]),
    "set_icon": (*S("Set only the icon of a routine or guide, leaving the rest of it as it is (no need to send the whole thing).",
                    id=("string", "The routine's or guide's id"), icon=("string", "One of: " + ", ".join(ICON_SYMBOLS) + "; \"\" clears it")),
                 lambda a: ["icons", "set", a["id"], a["icon"]]),
    "put_guide": (*S("Create a guide or replace one (use it to add, change, remove or reorder steps and sections: read the guide, edit it, send it back whole).", guide=("object", GUIDE_SHAPE)),
                  lambda a: put_json(["guide", "put"], a, "guide")),
    "delete_guide": (*S("Delete a guide.", id=("string", "Guide id")), lambda a: ["guide", "delete", a["id"]]),
    "reorder_guides": (*S("Put the guides in a new order. Give every guide id exactly once.", ids=("array", "All guide ids in the new order")),
                       lambda a: ["guide", "reorder", "--"] + list(a["ids"])),
    "preview_remove_exercise": (*S("Which routines would lose which exercises if every exercise whose name contains any of these texts were removed. Changes nothing.",
                                   names=("array", "Name fragments, case-insensitive (e.g. ['Acme'])")),
                                lambda a: ["routine", "remove-exercise", "--preview", "--"] + list(a["names"])),
    "remove_exercise_from_routines": (*S("Remove every exercise whose name contains any of these texts from ALL routines in one undoable change. Workout history is untouched. Preview first.",
                                         names=("array", "Name fragments, case-insensitive")),
                                      lambda a: ["routine", "remove-exercise", "--"] + list(a["names"])),
    "guide_stats": (*S("How often each guide (routine) has been done: thisWeek (days, weeks start Monday), last4Weeks (days in the last 28), lastDone (yyyy-MM-dd) and doneToday."),
                    lambda a: ["guide", "stats"]),
    "list_guide_days": (*S("Days guides were marked done, newest first (loggedAt is when: the completion time). A cardio routine marked done without a session is listed too, its routine id as guideID.", since=("string", "First day YYYY-MM-DD", "opt")),
                        lambda a: opt(["guide", "days"], "--since", a.get("since"))),
    "mark_guide_done": (*S("Mark a guide (routine) done for a day, or take the mark away with done=false. Marking twice is the same as once. Also takes a cardio routine's id, for a session that was simply done with no start or end time (it counts toward the plan like a workout from it); a session with times is a workout: put_workout. Strength and bodyweight routines are refused.",
                           id=("string", "Guide id, or a cardio routine's id"), date=("string", "Day YYYY-MM-DD (default today)", "opt"), done=("boolean", "false to unmark (default true)", "opt")),
                        lambda a: opt(["guide", "done" if a.get("done", True) is not False else "undone", a["id"]], "--date", a.get("date"))),
    "list_plan": (*S("The plan: each line's cadence (how many days a week, which days, part of day), the routines and guides it covers, and this week so far (weeks start Monday): "
                     "week.status is done (the week's count reached), open (not yet) or notTracked (a line with no workouts or guides); the plan is a habit, so describe it by what was done, never as behind or missed; guides count on days they were marked done; week.doneDays; forToday says whether it is meant for today."), lambda a: ["plan", "list"]),
    "put_plan_item": (*S("Create a plan line or replace one (change its cadence, days, part of day or what counts toward it).", item=("object", PLAN_SHAPE)),
                      lambda a: put_json(["plan", "put"], a, "item")),
    "list_goals": (*S("The goals: what the training is for, in the user's words. Each has a name, an icon, an optional note and moveNotes (how each move serves the goal, by exercise id or step:<step name in lower case>; the app shows a move's line when the move is opened from the goal); routine exercises and guide steps carry goal ids in their goals field, and the app shows each as its icon with the name as a tooltip."),
                   lambda a: ["goal", "list"]),
    "put_goal": (*S("Create a goal or replace one by id. On a replace, a field left out keeps its value.",
                    goal=("object", "A goal: {name, id?, icon? (an SF Symbol the CLI lists in its error when wrong; default flag.fill), note? (one line said with the name; \"\" clears it), position?, moveNotes? (how a move serves this goal, one or two short plain lines each: {move: line}, where move is an exercise's id or exact name, or \"step:\" and a guide step's name; moves left out keep their line, \"\" clears one)}")),
                 lambda a: put_json(["goal", "put"], a, "goal")),
    "delete_goal": (*S("Delete a goal and take it off every exercise and step that carried it.", id=("string", "Goal id")), lambda a: ["goal", "delete", a["id"]]),
    "delete_plan_item": (*S("Delete a plan line.", id=("string", "Plan line id")), lambda a: ["plan", "delete", a["id"]]),
    "list_workouts": (*S("Recent workouts, newest first, with exercise names and sets.", limit=("integer", "How many (default 20)", "opt")),
                      lambda a: opt(["workout", "list"], "--limit", a.get("limit"))),
    "get_workout": (*S("One workout.", id=("string", "Workout id")), lambda a: ["workout", "show", a["id"]]),
    "put_workout": (*S("Log a past workout, or replace/fix one by id.", workout=("object", WORKOUT_SHAPE)), lambda a: put_json(["workout", "put"], a, "workout")),
    "delete_workout": (*S("Delete a workout.", id=("string", "Workout id")), lambda a: ["workout", "delete", a["id"]]),
    "exercise_prs": (*S("Personal records for an exercise: heaviest weight, best estimated 1-rep max, best set volume (kg).", id=("string", "Exercise id")),
                     lambda a: ["stats", "prs", a["id"]]),
    "exercise_history": (*S("Completed sets of an exercise per workout, newest first.", id=("string", "Exercise id"), limit=("integer", "Sessions (default 20)", "opt")),
                         lambda a: opt(["stats", "history", a["id"]], "--limit", a.get("limit"))),
    "weekly_sets": (*S("Completed working sets per muscle per week (weeks start Monday).", weeks=("integer", "How many weeks back (default 8)", "opt")),
                    lambda a: opt(["stats", "weekly-sets"], "--weeks", a.get("weeks"))),
    "set_bodyweight": (*S("Record bodyweight for a day.", date=("string", "YYYY-MM-DD"), lb=("number", "Pounds", "opt"), kg=("number", "Kilograms", "opt")),
                       lambda a: opt(opt(["bodyweight", "set", a["date"]], "--lb", a.get("lb")), "--kg", a.get("kg"))),
    "list_bodyweight": (*S("Bodyweight entries, newest first.", limit=("integer", "How many (default 90)", "opt")), lambda a: opt(["bodyweight", "list"], "--limit", a.get("limit"))),
    "put_recovery": (*S("Save sleep/recovery rows (one per morning per source). Use it to copy Eight Sleep nights (from the eight_sleep tools) or Apple Health numbers into Forge. Only the given fields change.",
                        entries=("array", "Rows: {date: 'YYYY-MM-DD' (the morning), source: 'eight_sleep' | 'apple_health', sleepSeconds?, sleepScore?, hrvMs?, restingHR?}")),
                     lambda a: ["recovery", "put", "--json", json.dumps(a["entries"])]),
    "list_recovery": (*S("Sleep and recovery rows, newest first.", from_date=("string", "First day YYYY-MM-DD", "opt"), to_date=("string", "Last day YYYY-MM-DD", "opt")),
                      lambda a: opt(opt(["recovery", "list"], "--from", a.get("from_date")), "--to", a.get("to_date"))),
    "schema": (*S("The database tables and columns, for writing sql queries. Weights are kg, times are milliseconds since epoch."), lambda a: ["schema"]),
    "sql": (*S("Read-only SQL (one SELECT) for progress questions nobody planned for. Call schema first.", query=("string", "A SELECT statement"), limit=("integer", "Max rows (default 500)", "opt")),
            lambda a: opt(["sql"], "--limit", a.get("limit")) + ["--", a["query"]]),
    "changes": (*S("The change log: what was changed, by whom, and whether it was undone or skipped.", by=("string", "me, claude or importer", "opt"), since=("integer", "Milliseconds since epoch", "opt")),
                lambda a: opt(opt(["changes"], "--by", a.get("by")), "--since", a.get("since"))),
}


READ_ONLY = {"list_goals", "list_exercises", "get_exercise", "list_routines", "get_routine", "list_guides", "get_guide", "guide_stats", "list_guide_days", "list_plan", "list_workouts", "get_workout", "exercise_prs", "exercise_history",
             "weekly_sets", "list_bodyweight", "list_recovery", "schema", "sql", "changes", "preview_remove_exercise"}
AUTOSYNC = os.environ.get("FORGE_AUTOSYNC", "1") != "0"


def sync_quietly():
    """Keep this copy in step with the sync hub when sync is set up (a no-op, quickly, when it isn't, or when the hub is unreachable)."""
    if not AUTOSYNC:
        return
    try:
        subprocess.run([FORGE, "sync"], capture_output=True, text=True, timeout=8)
    except (OSError, subprocess.TimeoutExpired):
        pass


def run_forge(args):
    argv = [FORGE] + args
    if "--author" not in argv:
        i = argv.index("--") if "--" in argv else len(argv)
        argv[i:i] = ["--author", "claude"]
    try:
        p = subprocess.run(argv, capture_output=True, text=True, timeout=120)
    except (OSError, subprocess.TimeoutExpired) as e:
        return f"could not run forge: {e}", True
    out = (p.stdout or "").strip()
    if p.returncode != 0:
        return (p.stderr.strip() or out or f"forge exited {p.returncode}"), True
    return out or "ok", False


def run_tool(name, args):
    sync_quietly()                      # pick up what the phone and Mac did since the last call
    text, err = _run_tool(name, args)
    if name not in READ_ONLY and not err:
        sync_quietly()                  # and send what this call changed
    return text, err


def _run_tool(name, args):
    if name == "undo_claude":
        results = []
        for _ in range(max(1, int(args.get("last") or 1))):
            text, err = run_forge(["undo"])
            if err:
                return text, True
            results.append(json.loads(text))
            if results[-1].get("undone", 0) == 0 and not results[-1].get("skipped"):
                break
        return json.dumps(results if len(results) > 1 else results[0], indent=1), False
    if name not in TOOLS:
        return f"unknown tool: {name}", True
    try:
        return run_forge(TOOLS[name][2](args))
    except KeyError as e:
        return f"missing argument: {e}", True


TOOLS["put_recovery"][0]["properties"]["entries"]["items"] = {"type": "object"}
TOOL_LIST = [{"name": n, "description": d, "inputSchema": s} for n, (s, d, _) in TOOLS.items()]
TOOL_LIST.append({"name": "undo_claude", "description": "Undo Claude's latest change(s) (a bulk edit is one change). A change is skipped, not forced, if the user edited the same thing afterwards.",
                  "inputSchema": S("", last=("integer", "How many changes (default 1)", "opt"))[0]})


def handle(msg):
    method, mid = msg.get("method"), msg.get("id")
    if mid is None:  # notification
        return None

    def ok(result): return {"jsonrpc": "2.0", "id": mid, "result": result}

    def err(code, text): return {"jsonrpc": "2.0", "id": mid, "error": {"code": code, "message": text}}

    if method == "initialize":
        return ok({"protocolVersion": PROTOCOL, "capabilities": {"tools": {}}, "serverInfo": {"name": "forge", "version": "1.0"}, "instructions": INSTRUCTIONS})
    if method == "ping":
        return ok({})
    if method == "tools/list":
        return ok({"tools": TOOL_LIST})
    if method == "tools/call":
        params = msg.get("params") or {}
        text, is_err = run_tool(params.get("name", ""), params.get("arguments") or {})
        return ok({"content": [{"type": "text", "text": text}], "isError": is_err})
    return err(-32601, f"method not found: {method}")


def main():
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            msg = json.loads(line)
        except ValueError:
            continue
        try:
            reply = handle(msg)
        except Exception as e:  # never die on one bad request
            reply = {"jsonrpc": "2.0", "id": msg.get("id"), "error": {"code": -32603, "message": str(e)}}
        if reply is not None:
            sys.stdout.write(json.dumps(reply) + "\n")
            sys.stdout.flush()


if __name__ == "__main__":
    main()
