# Contributing to nflverse.players

Most contributions are corrections of player IDs or other values. They don't
need any code: you add a record to one text file, open a pull request, and an
automated check shows what your change does to the data. This guide explains
how, for people and for coding agents.

- [Scope](#scope): which sources and IDs belong in this dataset
- [Fix a wrong or missing value](#fix-a-wrong-or-missing-value): the patch
  file, its rules, and how to check your change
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
  - NFL: `gsis_id` (the ID that the rest of the nflverse uses), `smart_id`,
    `esb_id` (Elias Sports Bureau; it identifies players in this repo, see
    [PIPELINE.md](../PIPELINE.md#the-player-key)), and `nfl_id` (Next Gen
    Stats)
  - Pro Football Reference: `pfr_id`
  - Pro Football Focus: `pff_id`
  - Over The Cap: `otc_id`
  - ESPN: `espn_id`

Not in scope are FantasyData, DraftKings, FanDuel, Sleeper, Fleaflicker, CBS,
Yahoo, and MyFantasyLeague. Many of these can be found in the
[ffverse player universe](https://github.com/dynastyprocess/data).

## Fix a wrong or missing value

The pipeline matches IDs automatically (see [PIPELINE.md](../PIPELINE.md)).
That will never be perfect, so there will always be wrong or missing IDs, and
sometimes the NFL data has a wrong value, e.g. a birth date.
**This is where we are looking for contributions!**

Every correction goes into [`inst/players_patches.dcf`](../inst/players_patches.dcf),
one record per value, with a reason.

### In short

1. Find the player's `esb_id`, e.g. by name in `nflreadr::load_players()`.
2. Add a record to `inst/players_patches.dcf` following the
   [rules](#rules-of-the-patch-file) below. You can do this on the GitHub
   website, no R needed.
3. Open a pull request. Say which player you mean and link the player's pages
   (see [Review](#review)).
4. Wait for the comment "Players data check" on your pull request. It shows
   the checks and every value your change moves. Fix any errors it reports.

### Rules of the patch file

The file has one record per value. Records are separated by an empty line.
Each line is `field: value`. Lines that start with `#` are comments, lines
that start with a space continue the value of the line above (for long
reasons).

```
esb_id: CAM123456
column: pfr_id
to: CampDJ01
reason: PFR lists him under a nickname
evidence: https://www.pro-football-reference.com/players/C/CampDJ01.htm

esb_id: SMI654321
column: birth_date
from: 1999-01-01
to: 1998-01-01
reason: wrong date in the NFL roster, the team bio has 1998
evidence: https://www.example.com/team/roster/smith
```

- **Key: `esb_id`.** Every record names the player by `esb_id`. Use
  `gsis_id` instead only for players who have no `esb_id` (a few old
  players). Never both.
- **Required: `column`, `to`, `reason`.** `reason` says why the value is
  wrong, `evidence` (optional) links where the right value comes from.
- **`to: NA` removes a value.** Use it for a wrong ID if you don't know the
  right one.
- **IDs** (`column`: `pfr_id`, `pff_id`, `espn_id`, `otc_id`, `nfl_id`) have
  no `from`. They are always applied: an ID patch is the final word over the
  automatic matching, and an ID it assigns to a player is never matched to
  another player. `esb_id`, `gsis_id`, and `smart_id` come from the NFL and
  can't be patched.
- **Other values** (`column`: `birth_date`, `display_name`,
  `common_first_name`, `first_name`, `last_name`, `college_name`, `height`,
  `weight`) need `from`, the wrong value (`from: NA` if it is missing). The
  patch is only applied while the data has this value. If the NFL fixes it,
  the check reports the patch as obsolete; if the value changes to something
  else, as not fitting. Dates are `YYYY-MM-DD`, height (inches) and weight
  (pounds) are numbers. The PFR and ESPN matching use the patched values.
- **One record per player and column.** To change a patched value, edit the
  existing record.
- **Sorted by key, then column.** Keys sort like this: `gsis_id` keys
  (`00-...`) first, then `esb_id` keys alphabetically. The file can't be
  read if a record is out of place, and the error names it.

IDs must match the format of their source. The check rejects anything else
(e.g. an ESPN ID in `pfr_id`, or a URL instead of an ID).

| ID | Format | Example | Player page |
|---|---|---|---|
| `esb_id` | 3 letters and 6 digits | `CAM123456` | |
| `gsis_id` | `00-` and 7 digits | `00-0041530` | |
| `pfr_id` | letters (sometimes with `.`, `'`, `-` or `_`), then 1 to 3 digits | `CampDJ01`, `AtogO.20` | `https://www.pro-football-reference.com/players/C/CampDJ01.htm` (the folder is the first letter of the ID) |
| `espn_id` | digits | `4685248` | `https://www.espn.com/nfl/player/_/id/4685248` |
| `pff_id`, `otc_id`, `nfl_id` | digits | `144356` | |

To find the `esb_id` of a player:

```r
players <- nflreadr::load_players()
players[players$display_name == "DJ Campbell", c("display_name", "esb_id", "gsis_id")]
```

### The ID crosswalk

[`inst/players_id_crosswalk.csv`](../inst/players_id_crosswalk.csv) has
thousands of `nfl_id` and `pff_id` values (mostly of players who retired
before 2016) that no automatic source provides. It came from a bulk import
from dynastyprocess and has no reasons. Its rows work like ID patches. Don't
add to it: new corrections go into the patch file, with a reason. To fix a
wrong value of the crosswalk, delete its row and add a record to the patch
file (a record and a row for the same player and column fail the check).

### Check your change

Every pull request runs the workflow "Check Players Data". It needs no
secrets, so it also runs for pull requests from forks. It builds the full
dataset from the released data with your version of the patch file, and posts
a comment "Players data check" on the pull request (updated on every push).
The comment lists

- the result of every check,
- every value that your change moves, with the player's name, so you can
  verify that you changed what you wanted to change,
- a summary of all differences to the released dataset.

The check fails if your change introduces one of these problems:

- an ID that already belongs to another player,
- the same ID assigned to more than one player in the patch file,
- two records for the same player and column,
- an ID with an invalid format,
- a patch that doesn't show up in the built data.

Problems that already existed before your pull request are warnings and don't
fail the check. These are warnings too:

- a key that isn't in the data (yet): the patch does nothing until the player
  appears, then it applies automatically,
- an obsolete patch: the data has the value without it, so the record can be
  deleted (a patch that removes an ID is never obsolete). An ID patch also
  keeps its ID from being matched to another player, and the data check
  doesn't run the matching. So we test deleting an ID patch with a dry run
  before we merge it,
- a patch of another value that doesn't fit: the value is neither `from` nor
  `to` anymore, so the patch isn't applied.

If a check fails and you don't know why, ask in the pull request. We're happy
to help!

To run the same check locally (needs R and the package's dependencies, no
secrets), run this from the root of the repo:

```sh
Rscript build/pr_check.R
```

It writes the report to `build/pr_check/report.md` and fails if a check
fails. It compares with the patch files on `origin/master`. If `origin` is
your fork, compare with the upstream version instead:

```sh
PLAYERS_BASE_REF=upstream/master Rscript build/pr_check.R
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
- Tests run offline: `devtools::test()`. Fix a single wrong value with a
  record in the patch file, never with player-specific code in the matching.
- Never call functions that release data outside `players_dry_run()`. They
  upload to the public releases that nflverse users load.
- Pull requests get the data check described above. Changes of the code in
  `R/` or of the patch files are also tested with the complete pipeline ("Dry
  Run Players Data"), which needs our secrets. For pull requests from forks, a maintainer
  starts it after reviewing the code.

## Code of Conduct

Please note that the nflverse.players project is released with a
[Contributor Code of Conduct](CODE_OF_CONDUCT.md). By contributing to this
project you agree to abide by its terms.
