# Contributing to nflverse.players

Most contributions are corrections of player IDs. They don't need any code:
you edit one JSON file, open a pull request, and an automated check shows what
your change does to the data. This guide explains how, for people and for
coding agents.

- [Scope](#scope): which sources and IDs belong in this dataset
- [Fix a wrong or missing ID](#fix-a-wrong-or-missing-id): the manual
  overwrite file, its rules, and how to check your change
- [Change code](#change-code): for changes of the pipeline itself

## Scope

The players dataset aims to be the single source of truth for NFL player IDs
across the sources that are relevant to the nflverse. In scope are

- basic player information, e.g. name, height, weight, age, date of birth,
  years of experience, college, status, position, headshot (mostly from the
  NFL),
- draft information: draft year, round, pick, and team,
- PFF position and status,
- IDs of these sources:
  - NFL: `gsis_id` (the primary key), `smart_id`, `esb_id` (Elias Sports
    Bureau), and `nfl_id` (Next Gen Stats)
  - Pro Football Reference: `pfr_id`
  - Pro Football Focus: `pff_id`
  - Over The Cap: `otc_id`
  - ESPN: `espn_id`

Not in scope are FantasyData, DraftKings, FanDuel, Sleeper, Fleaflicker, CBS,
Yahoo, and MyFantasyLeague. Many of these can be found in the
[ffverse player universe](https://github.com/dynastyprocess/data).

## Fix a wrong or missing ID

The pipeline matches IDs automatically (see [PIPELINE.md](../PIPELINE.md)).
That will never be perfect, so there will always be wrong or missing IDs.
**This is where we are looking for contributions!**

Every correction goes into
[`inst/players_manual_overwrite.json`](../inst/players_manual_overwrite.json).
It is the final word on IDs: an ID in this file overwrites whatever the
automatic matching found, and an ID that the file assigns to a player is never
matched to another player.

### In short

1. Find the player's `gsis_id`, e.g. by name in `nflreadr::load_players()`.
2. Edit `inst/players_manual_overwrite.json` following the
   [rules](#rules-of-the-file) below. You can do this on the GitHub website,
   no R needed.
3. Open a pull request. Say which player you mean and link the player's pages
   (see [Review](#review)).
4. Wait for the comment "Players data check" on your pull request. It shows
   the checks and every ID your change moves. Fix any errors it reports.

### Rules of the file

The file is a JSON array with one object per player.

- **`gsis_id` is the key.** Every object has a `gsis_id`, and every `gsis_id`
  appears at most once. To change another ID of a player who is already in the
  file, edit that player's object instead of adding a second one.
- **Only these IDs can be set:** `pfr_id`, `pff_id`, `espn_id`, `otc_id`,
  `nfl_id`. `esb_id` and `smart_id` come from the NFL and can't be overwritten.
- **All values are strings**, numeric IDs too: `"espn_id": "4685248"`, not
  `"espn_id": 4685248`.
- **`""` removes an ID.** Use it for a wrong ID if you don't know the right
  one. Omitting an ID means "keep what the automatic matching found".
- **Sorted by `gsis_id` in descending order.** Placeholder keys (see below)
  come first, then the `00-` IDs from newest to oldest.
- **Formatted like `jsonlite::write_json(pretty = TRUE)`**: two spaces of
  indentation, `gsis_id` first in each object.
- **Players without a `gsis_id`** (often rookies in the offseason) are listed
  with their `esb_id` as placeholder key, e.g. `"WIL752823"`. You can use it as
  key. Once the NFL assigns a `gsis_id`, the entry moves to it automatically.

Example: the first entry sets a PFR ID, the second removes a wrong ESPN ID.

```json
[
  {
    "gsis_id": "WAS569019",
    "espn_id": ""
  },
  {
    "gsis_id": "00-0041530",
    "pfr_id": "CampDJ01"
  }
]
```

IDs must match the format of their source. The check rejects anything else
(e.g. an ESPN ID in `pfr_id`, or a URL instead of an ID).

| ID | Format | Example | Player page |
|---|---|---|---|
| `gsis_id` | `00-` and 7 digits, or a placeholder (3 letters and 6 digits) | `00-0041530`, `WIL752823` | |
| `pfr_id` | letters, then 1 to 3 digits | `CampDJ01` | `https://www.pro-football-reference.com/players/C/CampDJ01.htm` (the folder is the first letter of the ID) |
| `espn_id` | digits | `4685248` | `https://www.espn.com/nfl/player/_/id/4685248` |
| `pff_id`, `otc_id`, `nfl_id` | digits | `144356` | |

To keep the order and formatting after editing in R, sort and write the file
like this:

```r
manual <- jsonlite::read_json("inst/players_manual_overwrite.json")
manual <- manual[order(vapply(manual, \(x) x$gsis_id, ""), decreasing = TRUE)]
jsonlite::write_json(
  manual,
  "inst/players_manual_overwrite.json",
  pretty = TRUE,
  auto_unbox = TRUE
)
```

### Check your change

Every pull request runs the workflow "Check Players Data". It needs no
secrets, so it also runs for pull requests from forks. It builds the full
dataset from the released data with your version of the file, and posts a
comment "Players data check" on the pull request (updated on every push). The
comment lists

- the result of every check,
- every ID that your change of the file moves, with the player's name, so you
  can verify that you changed what you wanted to change,
- a summary of all differences to the released dataset.

The check fails if your change introduces one of these problems:

- an ID that already belongs to another player,
- the same ID assigned to more than one player in the file,
- the same `gsis_id` listed twice,
- an ID with an invalid format,
- an entry that doesn't show up in the built data.

Problems that already existed before your pull request are warnings and don't
fail the check. An entry whose `gsis_id` isn't in the data (yet) is a warning
too: it does nothing until the player appears, then it applies automatically.

If a check fails and you don't know why, ask in the pull request. We're happy
to help!

To run the same check locally (needs R and the package's dependencies, no
secrets), run this from the root of the repo:

```sh
Rscript build/pr_check.R
```

It writes the report to `build/pr_check/report.md` and fails if a check
fails. It compares with the file on `origin/master`. If `origin` is your fork,
point it to the upstream version instead:

```sh
git show upstream/master:inst/players_manual_overwrite.json > base.json
PLAYERS_BASE_JSON=base.json Rscript build/pr_check.R
```

### Review

The check verifies that your change is consistent, not that the IDs are
right. So we need your help: in the pull request,

- name the player you mean (name, team, seasons),
- link the player's pages on the sources you changed (PFR, ESPN, PFF, OTC).

## Change code

Changes of the pipeline itself are welcome, too.

- Read [PIPELINE.md](../PIPELINE.md) first. It explains how the data is built,
  matched, checked, and released.
- Coding agents: [AGENTS.md](../AGENTS.md) has the rules for this repo
  (style, tests, and what must never run by accident). It applies to humans
  as well.
- Tests run offline: `devtools::test()`. Fix a single wrong ID with an entry
  in the JSON file, never with player-specific code in the matching.
- Never call functions that release data outside `players_dry_run()`. They
  upload to the public releases that nflverse users load.
- Pull requests get the data check described above. Changes of the PFR or
  ESPN matching are also tested with the complete pipeline ("Dry Run Players
  Data"), which needs our secrets. For pull requests from forks, a maintainer
  starts it after reviewing the code.

## Code of Conduct

Please note that the nflverse.players project is released with a
[Contributor Code of Conduct](CODE_OF_CONDUCT.md). By contributing to this
project you agree to abide by its terms.
