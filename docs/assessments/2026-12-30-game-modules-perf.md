# Assessment — game-module PRs & perf pass (2026-12-30)

Scope: slopitect-vr PR triage (#112, #113) and the game-module speed/cleanup
work. Reviewed in a cloud container by reading the diffs and supporting code;
nothing was run on a headset and no device action was taken.

## 1. PR #112 / #113 overlap — already resolved, nothing to de-conflict

An earlier triage flagged that **#112** (remove GameCube: `gamecube.gd` +
the `gamecoob` gdextension/native crate) and **#113** (+1517 speed pass,
incl. SOUL-ar step 2) overlapped, with #113 said to "still carry the gamecoob
piece".

Current reality on `main`:

- **Both are merged.** #112 merged as `6d18866`, #113 right after; several more
  PRs (#114–#119) have merged on top.
- **No conflict occurred.** #113's own file list touches no `gamecube`/
  `gamecoob` file at all (its 15 files are game/live modules + tests); the
  "still carries the gamecoob piece" note was stale.
- **`main` is coherent:** a tree-wide search for `gamecube`/`gamecoob`
  (`.gd`, `.md`, `.json`, `.cfg`, docs) returns **zero** matches. The removal
  is clean.
- **CI is green** on `main` (latest run `2451e65`, "Quest 1 APK" success).

There is no branch to prepare and no merge order to recommend — the question
is moot.

## 2. Open PR #120 — cleanup + speed pass on four game modules

`claude/game-cleanup-20261230`, +552/-219 across `beatsaber`, `holdout`,
`soular`, `stackwild`, plus a new `tests/bench_games.gd` and `zz_soular`
additions. Mergeable/clean against `main`; its `build` + `whisper` checks pass.

**Correctness review: no blocking bugs found.** Detail:

- **soular (the big one, save-format v3):**
  - The untouched-planet shortcut is faithful. `_untouched(pl)` requires
    exactly the values a fresh `_planet(climate,size,moons,phase)` produces
    (owner -1, hit -1, empty building/yard/works, platforms/shield/shield_max 0,
    integrity 100, no capital key → `.get("capital",false)`, all slots ""), so
    saving such a planet as `[climate,size,moons]` and rebuilding it via
    `_planet()` round-trips losslessly. Versions 1 and 2 still load (and are
    re-written as v3), and `zz_soular` now round-trips a v2 save and compares
    every planet.
  - The background-save change (dropping the top-level `data.duplicate(true)`)
    is safe **because** every mutable sub-object is freshly built or explicitly
    duplicated during construction (`res.duplicate()`, `ships.duplicate(true)`,
    `log.duplicate()`, `_alerts.duplicate(true)`, and per-planet
    `slots/building/yard/works` duplicated). Nothing live is handed to the
    worker thread.
  - **Rival-think spread does not starve any rival.** Each rival now plans on
    `day % MONTH == its index` instead of all on the month's last day. Empire
    count is capped by `COLORS` (8) ≪ `MONTH` (30), so every rival index (1–7)
    hits a distinct day and still thinks once a month. One nuance worth knowing:
    the `day > MONTH` guard means rivals first plan in month 2 (previously
    day 30); minor early-game effect, isaac already OK'd the cadence change.
  - The galaxy MultiMesh buffer rewrite writes a correct row-major 3×4
    transform + RGBA per instance (verified index-by-index against the old
    per-instance setters); the top-bar dedup compares the stable elements and
    only the volatile date/resources go through `set_text`.

- **holdout:** pathing memo (`_path_step` + `_in_next`/`_out_next`) is sound —
  the memo write is bounds-guarded (`if memo.size()==field.size()`), `-1`
  encodes the "walk straight" (INF) case consistently, and the memo is reset to
  `-2` exactly where each field is rebuilt (`_make_in_field`, `_build_grid`).
  `_allowed_boxes`/`_spread_out`/`_effects_frame` extractions are behaviour-
  preserving.
  - **Very-low nit (optional):** `_boxes_for := 0` as the "no cache yet"
    sentinel could, on a 1-in-2³² hash collision, return the empty initial
    `_boxes` once. A dedicated `_boxes_valid := false` bool would be airtight.
    Not worth blocking.

- **stackwild / beatsaber:** pure code-motion (`_clear_world`,
  `_make_aim_nodes`, `_clear_trails`, `_song_ended`, `_wav`; `range(-1,2)` ≡
  `[-1,0,1]`). Behaviour-preserving; `_wav` callers still set loop fields after.

## 3. What needs a headset check

PC-headless tests cover the logic; the Quest 1 is several times slower than the
PC and thumbsticks / rendering can only be judged in VR. On-device, confirm:

**From #113 (already on `main`, so in any new tester build):**
- SOUL-ar step 2 as a whole plays correctly (it's a large new feature, +1063).
- Rhythm Sabers (beatsaber) trails render/clear right in VR.

**From #120 (if/when merged):**
- soular galaxy renders correctly via the new MultiMesh buffers — stars, owner
  hexes, lanes, routes, orbit lines all draw and the right colours/sizes.
- Top bar: date + resources update smoothly and the speed-button highlight
  tracks the current speed.
- A real headset save/quit/reload of a mid-game soular (v3 write + v1/v2 load).
- holdout with ~20 zombies: pathing/crowding still looks right (the memo is the
  one change that could, if wrong, alter movement — it reviewed clean, but it's
  the thing to watch).
- **Frame rate**, the real point of the pass: does soular/holdout hold ~72 fps
  on-device? All µs/ms figures in the PR are PC-relative only.

## 4. Gap worth closing — CI doesn't run the module test suite

CI (`.github/workflows/quest1-apk.yml`) imports the project, exports the APK,
and checks `com.oculus.supportedDevices` stays `quest|quest2`. It does **not**
run `live-modules/tests/*.gd`. So the 1,150 headless checks (and
`bench_games.gd`) are author-run only — nothing stops a future PR from
regressing a module the suite would have caught, in a project whose whole model
is "headless-green before the headset".

Recommendation (its own PR, on isaac's go): add a CI job that runs each `zz_`
suite headless with the Godot 4.7.2 CI already downloads, mirroring each test's
`Run:` line. That makes the test model actually gate merges.

## 5. Verify commands for isaac (cd-first; PC with Godot 4.7.2)

Set `GODOT` to the 4.7.2 binary. First run needs `FRESH=1`.

```sh
cd /path/to/slopitect-vr
GODOT=/path/to/Godot_v4.7.2-stable_linux.x86_64 FRESH=1 live-modules/tests/run.sh lib controls vrui save projects audio soular zz_soular
GODOT=/path/to/Godot_v4.7.2-stable_linux.x86_64 live-modules/tests/run.sh lib controls vrui save projects audio holdout zz_holdout
GODOT=/path/to/Godot_v4.7.2-stable_linux.x86_64 GAME=holdout live-modules/tests/run.sh lib controls vrui save projects audio holdout bench_games
```

Each prints `PASS`/`FAIL` lines and a `RESULT` line.
