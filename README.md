<!-- badges: start -->
[![R-CMD-check](https://github.com/nflverse/nflverse-players/actions/workflows/R-CMD-check.yaml/badge.svg)](https://github.com/nflverse/nflverse-players/actions/workflows/R-CMD-check.yaml)
<!-- badges: end -->

# nflverse.players

This repo builds and releases the nflverse players data: one row per NFL
player with basic player information and the player's IDs across sources
(NFL, Pro Football Reference, PFF, ESPN, Over The Cap, Next Gen Stats). Load
the data with

``` r
nflreadr::load_players()
```

**You don't need this package to use the data.** It's the code that builds
the data. Install it if you want to look at the pipeline, run the data checks
locally, or contribute:

``` r
# install.packages("pak")
pak::pak("nflverse/nflverse-players")
```

Everything that reads released data works out of the box. Querying new raw
data needs secrets and the private packages nflapi and nflverse.espn (they are
only suggested, so the package installs without them). Releasing data needs
write access to the nflverse releases.

## How it works

[PIPELINE.md](PIPELINE.md) explains the complete pipeline in a few minutes:
how the data is built, how PFR and ESPN IDs are matched, which checks run
before a release, and how changes are tested before they are merged.

The data is updated every night. Draft data is only scraped in the weeks
around the draft.

## Main functions

- `players_build_dataset()`: build the complete dataset from its components
  and release it
- `players_basis_release()`: build and release the basis data (one row per
  player, basic player info and `gsis_id`)
- `players_pfr_release()`, `players_espn_release()`: match PFR and ESPN IDs to
  basis players and release the mappings
- `players_otc_release()`: release Over The Cap IDs (`otc_id` and `pff_id`)
- `players_pff_release()`: release PFF player data (joined by `pff_id`)
- `players_draft_release()`: release draft data (round, pick, team, year)
- `players_ngs_release()`: release NGS player data (adds `nfl_id`)
- `players_download()`: download components from the `players_components`
  release tag of this repo
- `players_check()`: data checks that gate the releases (duplicated and
  invalid IDs, dropped players, large changes, patches)
  - `players_check_report()`, `players_check_markdown()`: print the result
    of the checks, or format it as a markdown table
  - `players_check_abort()`: abort if a check failed
- `players_diff()`: compare two versions of the players data
  - `players_diff_summary()`: count the differences per ID and type of
    change
- `players_dry_run()`: run any of the above without uploading anything
- `players_validate()`: find duplicated IDs in a table
  - `players_validate_extract_duplicated()`: extract the duplicated rows of
    one ID
- `players_patches()`: load the patches of single values and the ID
  crosswalk

## Wrong or missing IDs

Automatic matching will never be perfect. Wrong or missing IDs and other
values are fixed in [`inst/players_patches.dcf`](inst/players_patches.dcf),
no code required. The [contribution guide](.github/CONTRIBUTING.md) explains
how, and which sources are in scope.

## What's new in players v2?

Players data from this repo can be considered as version 2. They were
officially introduced to nflverse in the offseason after the 2024 season and
replace the data previously provided via `nflreadr::load_players()`. This is a
**breaking change** because some variables have been removed or renamed. The
table below compares all variables from v1 and v2 and shows which have been
removed, which have been renamed and what they are now named, including a
reason.

<div align="center">
<img src="man/figures/data_comparison.png" width="800px">
</div>
