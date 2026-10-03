# Contributing to Perch

Read [`docs/RULES.md`](docs/RULES.md) first. It's short, and every change is checked against it.

## Workflow

1. **Pick a task** from [`docs/PRD.md`](docs/PRD.md). Every task has an ID (`P1-07`) and an
   acceptance test.
2. **Branch from `main`**, named after the task:
   ```bash
   git switch -c p1-07-notarization
   ```
3. **Build, install and check it on screen:**
   ```bash
   ./build.sh --debug --install   # Debug: includes the test channel for on-screen checks
   ./build.sh --install           # Release: what users get; check it before merging
   swift test                     # must stay green
   ```
   Pure logic (geometry, parsing, classifying) gets a test in `Tests/PerchTests`, in the
   file for its area.
4. **Commit in small steps.** Message format:
   ```
   P1-07: Notarize release builds with notarytool

   Why the change was needed and anything a reviewer should know.
   ```
   First line: task ID, then what changed, in the imperative, under 72 characters.
5. **Open a pull request** with screenshots of what you checked, and a line saying what you
   could not test.
6. **Merge to `main`** once it meets the definition of done. `main` must always build.

## Definition of done

Built · installed · checked on screen · energy unchanged or better · layout audit clean · tests
pass · docs updated if behaviour or architecture changed · what wasn't tested is written down.

## Where things go

| Change | Location |
|---|---|
| A new piece on the island | One entry in `Sources/Perch/Plugins/Parts.swift` + its case in `PartView` |
| A new widget | A `Tile` case in `Layout.swift` + its view; name and symbol in the editor palette |
| A new setting | `Preferences.swift` + its Settings pane + the settings announcer in `NotchController` |
| A new private API | Load at runtime, check at launch, add it to `docs/ARCHITECTURE.md` §10 |
| A decision | `docs/PRD.md` §6 |

## Releases

Releases are tagged (`v1.0.0`) and built only by the release script (task P1-10). Never ship a
build made on a feature branch.
