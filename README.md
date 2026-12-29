# Forge

<img src="App/Mac/Assets.xcassets/AppIcon.appiconset/icon-256@1x.png" width="96" align="right" alt="Forge app icon">

A strength-training tracker for iPhone and Mac, with a JSON command line and an MCP server so an AI assistant can read and change the same data as the apps, safely and undoably. Built as a self-hosted replacement for Hevy.

## What it does

- **Log workouts on iPhone**: start from a workout, see what you lifted last time, tick off sets, and get a rest timer with a lock-screen Live Activity and a bell that rings even with the phone locked. An in-progress workout is saved to disk as you type, so it survives the app being killed.
- **Progress and off days**: give an exercise a rep range (say 8–12) and each workout starts one rep up from last time, then at the next weight once every set reaches the top. The number to aim for sits dimmed inside each weight and reps input, with how much more than last time it is in the corner and last time in a column of its own; ticking an untouched set takes it, typing replaces it. The range can also be changed from the exercise's menu during a workout, and the routine keeps it. The same menu says why today's numbers are what they are: the rule that decided, and how far each of last time's sets is from a step up. Mark a workout as an off day to lift at 80%: it is kept in history but never changes the routine or what "last time" means. A routine slot can list alternatives ("this or that"): during a workout, tap one to do it instead.
- **Review and plan on Mac**: a dashboard (the week's totals, training calendar, recent records, sleep against training), per-exercise progress charts, and workouts and routines laid out whole and edited in place with drag-to-reorder.
- **The Library: Strength, Cardio and Routines**: everything kept to do again is the Library, and the Workout tab lists it by kind under Today. A routine's `kind` (strength, cardio or bodyweight) decides where it shows. A strength routine can list the weekdays it is usually done (`days`): on those days it comes first, marked Suggested. A cardio entry is indoors or outdoors (`place`); tapping an outdoor one starts a session at once with time, GPS distance and pace, plus pause, lock and end. An indoor one starts nothing: you type what the treadmill showed, distance and time, in as many sections as the run had (a reset part-way makes a second), and the total is saved as one run whose sets are the sections; a timer is still there if you want one.
- **Routines for mobility and flexibility** (called guides in the CLI and tools): step lists grouped into sections, each step with an optional cue. They are for reading, not logging: open one from the Workout tab or from a step in a workout's "Before" or "After" part, and edit it on either device.
- **Today, in the order a day runs**: mobility, strength, bodyweight, cardio, flexibility, each named under its kind ("Strength: Lower A"). Two routines can be versions of one thing (`alternatives`, an indoor and an outdoor run): doing one takes the other off Today. When everything is done a banner says so above the list.
- **The order you lift in is remembered**: finishing a workout puts the routine's exercises in the order you did them (within the warm-up, the lifting and the cool-down; supersets stay together; anything skipped keeps its place). The summary can put the old order back, and a routine can keep its order for good (`fixedOrder`).
- **The rest of the day, ticked off from a workout**: a workout in progress keeps a count in its top bar ("2/5") that opens "Also today" from anywhere: the routines to check off and the cardio sessions, each marked done with one tap while the workout's clock runs on; an indoor run can be typed in from there. The same list is at the foot of the workout. A session you start is saved with its start and end; one you tick is saved as done with the time of the tick and nothing else (`forge guide done <guide or cardio routine id>`). Both show in Today, the widget, the plan and the day in History.
- **Bodyweight through the day**: a bodyweight routine has no session to start. Log each set when you do it; the day's sets collect into one entry that starts fresh at midnight, and each exercise shows its best single set (most reps, or longest hold).
- **The month by kind**: History's calendar puts a dot in each kind's colour on the days it happened, with the month's count of strength and cardio sessions and of bodyweight, mobility and flexibility days.
- **A plan for the week**: how often each kind of training should happen ("Strength, 4 days a week", "Mobility, every day in the morning"), which workouts count toward it and which routines go with it. Kept as data for Claude: `forge plan list` and the connector show each line against this week. It never says a week is behind.
- **Progress stats**: estimated one-rep max (Epley), personal records recomputed from history, weekly working sets per muscle, and a forgiving exercise search that tolerates typos and abbreviations ("bnch", "extention").
- **Every change is an undoable op**: all writes go through a log of typed operations with stored inverses. Undo is per author and refuses, rather than forces, when someone else has since edited the same thing.
- **AI-safe agent interface**: the `forge` CLI and the MCP server expose everything the apps can do, including bulk edits with a preview step and read-only SQL. Deleting an exercise with history requires an explicit merge or force, so nothing is silently wiped.
- **Sync and integrations**: phone, Mac and a server copy stay in step through a small self-hosted hub. Imports exercises, routines and workouts from Hevy (API or exported JSON), writes finished workouts to Apple Health and reads sleep, HRV and resting heart rate back.

## How it works

```
  iPhone app ─┐                                     ┌─ Mac app
  (SwiftUI,   │        ForgeUI (shared SwiftUI)     │  (SwiftUI)
   widget)    └──────────────┬──────────────────────┘
                             │
                ForgeCore: model, op log, undo, stats, sync      forge CLI ── forge_mcp.py ── AI assistant
                             │                                       │
                     SQLite (GRDB)  ◄────────────────────────────────┘
                             │
                     forge sync / sync-serve  ◄──►  hub (a Forge database behind HTTP)
```

- **`ForgeCore`** (Swift package) owns the data: the SQLite schema (via GRDB), whole-aggregate reads and writes, the `Op` enum every change is expressed in, the change log with inverses for undo, stats, Hevy import, recovery data and both sides of sync.
- **`ForgeUI`** (Swift package) holds the app model, the live workout session, the rest timer, the Apple Health bridge and every SwiftUI screen, shared by both apps.
- **`App/`** is an XcodeGen project with three targets: the iOS app, its rest-timer Live Activity widget extension, and the macOS app.
- **`forge`** (Swift CLI, swift-argument-parser) is a JSON-in, JSON-out command line over `ForgeCore`. Changes are tagged with an author (`claude` by default), and `forge sync-serve` runs the sync hub.
- **`mcp/forge_mcp.py`** is a dependency-free stdio MCP server that wraps the CLI one tool per command (26 tools), so the assistant and the command line behave identically. It syncs before each call and after each write.
- **Sync** is last-writer-wins per entity with a logical clock: each device pushes its ops to the hub, the hub numbers them in one global order, and every device applies them with the same rule, so all copies converge with nothing to resolve by hand. See [docs/hub.md](docs/hub.md).

## Tech stack

Swift 6, SwiftUI, GRDB (SQLite), swift-argument-parser, ActivityKit / WidgetKit, HealthKit, XcodeGen, Swift Testing; Python 3 (standard library only) for the MCP server.

## Getting started

Requirements: macOS 15+, Xcode 16+ (Swift 6 toolchain), [XcodeGen](https://github.com/yonaskolb/XcodeGen) for the apps (`brew install xcodegen`), Python 3 for the MCP server. The apps target macOS 15 and iOS 18.

```bash
cp .env.example .env            # set DEVELOPMENT_TEAM for iOS device builds
```

**Mac app**

```bash
scripts/install-mac             # builds a Release Forge.app and installs it (scripts/build-mac.sh Release does the same)
```

`scripts/install-mac` is SharedUI's shared install script (its build step is in `scripts/install-mac.conf`): with Forge running, the new build is staged beside it and Forge reloads into it by itself once you aren't using it (it waits while a workout or routine has unsaved edits), coming back on the same section and item. Forge is never quit, and a running copy's bundle is never written.

**iPhone app**: run `scripts/generate-project.sh`, open `App/Forge.xcodeproj` and run the `ForgeiOS` scheme. Apple Health needs a signed build with the HealthKit entitlement, so it works on a device or a signed simulator build.

**CLI**

```bash
swift build --package-path CLI -c release       # CLI/.build/release/forge
mkdir -p ~/.local/bin && ln -sf "$PWD/CLI/.build/release/forge" ~/.local/bin/forge
```

**MCP server** (for Claude Code; any MCP client that runs stdio servers works):

```bash
claude mcp add forge -- python3 /path/to/forge/mcp/forge_mcp.py
```

**Sync hub**: see [docs/hub.md](docs/hub.md) for tokens, running `forge sync-serve`, and a launchd template in `scripts/`.

### Configuration

The database defaults to `~/Library/Application Support/Forge/forge.sqlite`, the file the Mac app opens.

| Variable | Used by | Purpose |
| --- | --- | --- |
| `DEVELOPMENT_TEAM` | `scripts/generate-project.sh` (from `.env`) | Apple Developer team ID for iOS signing |
| `FORGE_DB` | CLI, MCP server, Mac app | Database path override (the CLI also takes `--db`) |
| `HEVY_API_KEY` | `forge import-hevy` | Hevy API key (or use `--from-dir` with exported JSON) |
| `FORGE_BIN` | MCP server | Path to the `forge` binary |
| `FORGE_AUTOSYNC` | MCP server | `0` turns off syncing around tool calls |

## Playlist tending (optional)

A separate server you run can "tend" a music playlist (cut, rest and add songs). With one set up, finishing a workout asks it to tend the playlists marked for that, and the finish screen shows what changed; History keeps the result with each workout, so one that arrives later (or a tend that could not be done within a day) is still seen. The open workout has a switch to skip it for that session, and a "Tend Now" button.

The app starts the tend and then asks how it is going every 3 seconds, for up to 5 minutes; a longer one carries on at the server and its result shows the next time the app opens. If the server can't be reached the request is kept and tried again then, up to 5 times, and a tend that fails is asked for again, up to 3 times.

It is off, and nothing about it shows, unless an address and token are saved in Settings → Playlist tending. Both are kept in a private file (`tending.json`, mode 600) beside the database, never in the repo.

The server's endpoints, all JSON with `Authorization: Bearer <token>`, for example at `https://tend.example`:

| Request | Purpose |
| --- | --- |
| `POST /workouts/{workoutId}/tend` with body `{}` | start the tend for a finished workout; answers at once with its status. `?dry=1` on this and the next reports what it would do and changes nothing (no screen uses it) |
| `GET /workouts/{workoutId}/tend` | the status now (`running`, `done`, `failed` or `nothing`, and each playlist's); 404 if never asked for |
| `GET /playlists` | the playlists, and which are marked `tendAfterWorkout` ("Tend Now") |
| `POST /playlists/{id}/tend` | tend one now and answer with what changed ("Tend Now"); sent once, never retried |

## The command line

Everything prints JSON; errors are `{"error": "..."}` on stderr with exit code 1. A database created by the CLI starts with no exercises: the apps offer a one-tap starter library, `forge exercise put` adds one, and `forge import-hevy` brings a full library. Routines and workouts refer to exercises by name or id.

```bash
forge import-hevy                                   # HEVY_API_KEY, or --from-dir with templates/routines/workouts JSON
forge exercise list --match acme
forge routine remove-exercise Acme --preview        # see the effect first
forge routine remove-exercise Acme                  # one undoable change
forge exercise delete <id> --merge-into <other id>  # history moves; --force removes it everywhere
forge routine put --json '{"title":"Push","exercises":[{"exercise":"Bench Press (Barbell)","sets":[{"weightLb":135,"reps":8}]}]}'
forge guide put --json '{"title":"Warm-up","notes":"5 each way","sections":[{"title":"Arms","steps":[{"name":"Wrist circles","cue":"Both directions"}]}]}'
forge plan put --json '{"title":"Cardio","daysPerWeek":1,"weekdays":[6,7]}'   # once on Sat or Sun; `forge plan list` shows this week
forge goal put --json '{"name":"Climbing","icon":"trophy.fill"}'   # a goal; an exercise or step that lists it in `goals` shows its icon
forge stats prs <exercise id>
forge sql "select name, count(*) from exercises group by 1"   # read-only; `forge schema` lists the tables
forge undo                                          # reverses the latest change by --author
forge export --out backup.json                      # everything as one readable JSON document
forge sync-setup --url https://… --token …  &&  forge sync
```

## Tests

```bash
swift test --package-path Core                  # 154 tests
swift test --package-path UI                    # 178 tests
swift test --package-path CLI                   # 23 tests
swift build --package-path CLI -c release && python3 -m unittest discover -s mcp   # 14 tests, uses the release CLI
```

About 370 tests in all. Core covers the op log and undo, routine edits and exercise merges, guides, the plan and its weekly progress, stats, Hevy import, recovery, export, the read-only SQL guard, loading a thousand workouts quickly, and sync convergence (concurrent edits, deletes against edits, two connections to one file). UI covers the workout session, rest timer and units, search ranking, dashboard numbers, the history calendar, reordering inside a guide, rendered dashboard, guide and figure snapshots, and performance budgets for reloading the app model and typing into a live workout. CLI and MCP tests run the real commands and a real hub end to end against temporary databases.

## Project layout

```
Core/        ForgeCore: model, schema, ops and undo, stats, Hevy import, sync (client and hub)
UI/          ForgeUI: app model, workout session, rest timer, HealthKit bridge, SwiftUI views
App/         XcodeGen project.yml, iOS app, Live Activity widget, macOS app, asset catalogs
CLI/         forge command line, including the sync hub server
mcp/         stdio MCP server wrapping the CLI, with tests
docs/        hub.md: running the sync hub
scripts/     project generation, Mac build, hub launchd template, rest-bell synthesizer
tools/       app icon sources and the script that renders them into the asset catalogs
CLAUDE.md    notes for AI coding assistants working in this repo
```

## License

See [LICENSE](LICENSE).
