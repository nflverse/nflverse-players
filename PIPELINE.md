# How the players pipeline works

This page explains how the nflverse players data is built, checked, and
released, and how changes are tested before they reach the data.

## The big picture

```mermaid
flowchart LR
  subgraph raw["1. Raw data (per season)"]
    R1[NFL rosters]
    R2[Draft]
    R3[PFF]
    R4[ESPN]
    R5[NGS]
  end
  subgraph comp["2. Components"]
    B[basis<br/>one row per player]
    O[otc / pff / draft / ngs]
  end
  subgraph map["3. Mappings"]
    P[PFR IDs]
    E[ESPN IDs]
  end
  M[(patches<br/>DCF + ID crosswalk)]
  F[4. Full dataset]
  G{checks}
  REL[Release]

  raw --> comp
  B --> P & E
  B & O & P & E --> F
  M -->|other values| B
  M -->|IDs| F
  F --> G -->|pass| REL
  G -->|fail| X[nothing is released]
```

The workflow "Update Players Data" runs every night, in New York time
(schedule: <https://status.nflverse.com>), and goes through these steps in
order:

1. **Raw data.** NFL rosters, draft, PFF, ESPN, and NGS data are downloaded
   and stored as release files per season (tags `raw_roster`, `draft`,
   `raw_pff`, `raw_espn`, `raw_ngs`). Normally only the current season is
   updated.
2. **Components.** The raw data is summarised into components (tag
   `players_components`). The most important one is **basis**: one row per
   player with basic info such as name, birth date, and seasons played.
   Players without `gsis_id` (mostly rookies in the offseason) get their
   `esb_id` as placeholder `gsis_id`. OTC, PFF, draft, and NGS data are joined
   by IDs they already share with basis (`gsis_id`, `pff_id`, `esb_id`, ...).
   OTC rows without `gsis_id` are joined by `nfl_id` if no other OTC row has
   the same `nfl_id` or `pff_id`.
3. **Mappings.** PFR and ESPN don't know NFL IDs. Their IDs are matched to
   basis players by name and other variables (see below). This step runs
   after basis, so new players can be matched on the same day.
4. **Full dataset.** All components are joined, the ID patches are applied,
   the result is checked, and released to this repo
   (`players_components`) and to nflverse-data (`players`, used by
   `nflreadr::load_players()`).

## The player key

Internally, players are identified by a key: the `esb_id`, or the `gsis_id`
for the few players without `esb_id`. Unlike the `gsis_id`, the key doesn't
change when a player gets a `gsis_id` later, so their PFR and ESPN matches and
patches stay with them. The key is never stored: the PFR and ESPN
mappings list `gsis_id` and `esb_id`, and the key is derived from them. The
released data looks the same as before, placeholder `gsis_id`s included.

## Matching PFR and ESPN IDs

Matching by name is risky: there are many players with the same name. Each
match goes through two steps.

**Find candidates.** Players are joined in several rounds, from strict to
loose. PFR: name and all seasons (tells apart players of the same name and
era), name and rookie season, then name, then first and last name, and
finally name variants: the same last name, a compatible first name (a
nickname such as Jim for James, or initials) and a rookie season that differs
by one season at most.
ESPN: name and birth date (full, last, or first name), then name and jersey
number or weight, and finally name only.
A candidate must be **plausible**: the player's seasons must overlap with the
seasons on PFR, birth dates must roughly agree, and an ESPN rookie can't be a
player who retired years ago. A name that fits more than one plausible player
is not matched at all.

**Reconcile with the last release.** The fresh matches are merged with the
previously released matches instead of replacing them:

- Previous matches stay unless they fail the same plausibility checks, their
  ID disappeared from the source, or an ID patch assigns the ID to another
  player.
- If two matches compete for the same ID, the stronger one wins (rookie
  season or birth date beats jersey or weight beats name only). On a tie, the
  previous match wins, so IDs don't flip back and forth.
- Every ID and every player is used at most once.

This keeps good matches that today's logic can't reproduce, and still fixes
wrong matches, e.g. when a rookie shows up whose ID was previously given to a
veteran with the same name. Every run writes a report of what was kept,
added, changed, or removed, and why.

## Patches

Automatic matching will never be perfect, and the source data has errors too.
[`inst/players_patches.dcf`](inst/players_patches.dcf) fixes single values,
one record per value with a reason, keyed by the player key (`esb_id`, or
`gsis_id` for players without `esb_id`).
[`inst/players_id_crosswalk.csv`](inst/players_id_crosswalk.csv) adds
thousands of `nfl_id` and `pff_id` values of mostly retired players that no
automatic source provides (a bulk import, without reasons). Both are read by
`players_patches()`.

- **ID patches** (and the crosswalk) are the final word: they set (or, with
  `to: NA`, remove) any ID of any player. They are applied after the
  components are joined, and IDs they assign are never matched to another
  player.
- **Patches of other values** (e.g. birth dates) are only applied while the
  data has their `from` value. They are applied whenever basis is read, so the
  PFR and ESPN matching see them, but never stored in basis: a basis with the
  patch would make it look obsolete, and the data check builds from the
  released basis.

The basis uses the most common birth date of a player's roster rows. The
summary of the basis job lists all players with more than one date, so that
they can be checked and patched.

Every patch has a result: applied, obsolete (the data has the value without
the patch, so it can be deleted; never for ID removals), not fitting (another
value doesn't have its `from` value anymore), or unknown key. The checks
report them. An obsolete ID patch may only look obsolete because it reserves
its ID in the matching, so deleting one needs a dry run.

`players_full_no_overwrites` (tag `players_components`) is the full dataset
before the ID patches. It contains the patches of other values, because they
come with the basis. See the [contribution guide](.github/CONTRIBUTING.md) for how to
add a patch.

## Checks before every release

`players_check()` runs before basis and the full dataset are released.
**If a check fails, nothing is released** and the workflow fails. Both are
compared with the released version; if that can't be loaded, the release
aborts too. It checks

- duplicated IDs (an ID must belong to exactly one player),
- IDs with an invalid format (e.g. an ESPN ID in the PFR column),
- rows without `gsis_id`,
- whether a large share of players (compared by key) or IDs disappeared or
  changed (more than 5%, which usually means broken input data),
- players whose `gsis_id` changed although their `esb_id` didn't (a warning:
  the key relies on `esb_id`s never changing),
- whether every patch was applied, and which patches are obsolete or don't
  fit (warnings).

Problems that were already in the released data are reported as warnings, so
an old problem doesn't stop new data from being released.

The PFR and ESPN mappings don't run `players_check()`. Reconciling makes them
one-to-one, and they abort if they change or remove more than 5% of the
previous matches. Their IDs are checked as part of the full dataset.

To release a large change on purpose (e.g. after fixing the matching logic),
start the workflow manually with a higher `max_change_share` (locally: the
environment variable `PLAYERS_MAX_CHANGE_SHARE`). To match PFR and ESPN IDs
from scratch instead of reconciling, use `id_rebuild` (locally:
`players_pfr_release(mode = "rebuild")`, the same for ESPN).

## Testing changes before they are merged

| What | When | What it tells you |
|---|---|---|
| **R-CMD-check** | every pull request | The code works. Tests are offline and don't depend on released data. |
| **Check players data** | every pull request, also from forks | Builds the full dataset with the pull request's code and patch files, runs the release checks, and lists every value the change moves. Needs no secrets. The result is posted as a comment. |
| **Dry run** | pull requests from this repo that change `R/`, the patch files, `build/dry_run.R`, or the workflow, or started manually | Runs the pipeline on real data and compares the result with the released data. It rebuilds basis, the PFR and ESPN mappings, and the full dataset; the other components are loaded from the release (a manual run can rebuild them too, input `steps`). Nothing is uploaded. For pull requests from forks, a maintainer starts it after reviewing the code because it runs with the repo secrets. It takes the pull request number and the reviewed commit and only runs that commit. |

Both "R-CMD-check" and "Check players data" must pass before a pull request
can be merged.

### Running things locally

```r
pkgload::load_all()

# Run any release function without uploading. Files are written to
# build/dry_run and later steps read them from there.
players_dry_run({
  players_basis_release()
  players_pfr_release()
  players_build_dataset(release = TRUE)
})

# Compare two versions of the data
players_diff(old, new)
```

Or run the scripts used by the workflows:

- `Rscript build/pr_check.R`: the pull request data check
- `Rscript build/dry_run.R`: the dry run (needs the PFR secrets as
  environment variables, and the OTC secrets if `NFLVERSE_PLAYERS_DRY_RUN_STEPS`
  includes `otc`; see the header of the script)
