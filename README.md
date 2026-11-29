<!-- badges: start -->
[![R-CMD-check](https://github.com/nflverse/nflverse.players/actions/workflows/R-CMD-check.yaml/badge.svg)](https://github.com/nflverse/nflverse.players/actions/workflows/R-CMD-check.yaml)
<!-- badges: end -->

*!! THIS IS AN INTERNAL NFLVERSE PACKAGE. DO NOT TRY TO INSTALL IT OR WORK WITH IT !!*

# nflverse.players

This repo manages code and data to create players data available through

``` r 
nflreadr::load_players()
```

## Scope

We have a clear definition of which sources we include in the scope of 
nflverse.players. 
You can find the definition in our [contribution guide](.github/CONTRIBUTING.md) 

## Overview

New here? [PIPELINE.md](PIPELINE.md) explains the complete pipeline in a few
minutes: how the data is built, matched, checked, and released, and how
changes are tested.

The main functions of this package are

- `players_build_dataset()`: create and release the complete dataset
- `players_basis_release()`: create and release basis data (basic player info and gsis_ids)
- `players_draft_release()`: scrape and release draft information (round, pick, team, year)
- `players_otc_release()`  : fetch and release player IDs from overthecap (otc_id and pff_id)
- `players_pff_release()`  : release pff players data (joinable through pff_id)
- `players_pfr_release()`  : create and release pfr player IDs (joinable through gsis_id)
- `players_espn_release()` : create and release espn player IDs (joinable through gsis_id)
- `players_ngs_release()`  : release NGS player data (adding nfl_id)
- `players_check()`        : data checks that gate every release (duplicated and invalid IDs, dropped players, large changes, manual overwrites)
- `players_validate()`     : dataset check that searches for duplicated IDs (incl. esb_id and smart_id)
- `players_download()`     : download components from the `players_components` release tag of this repo
- `players_dry_run()`      : run any of the above without uploading anything
- `players_diff()`         : compare two versions of the players data

Basis, draft, otc, pfr, and espn data are released to the `players_components` release 
tag of this repo. Data updates automatically over night (draft data only in the 
days around the draft).

## How PFR and ESPN IDs are Matched

PFR and ESPN IDs are matched by name and further variables (rookie season,
date of birth, jersey, weight). Every candidate match has to pass a
plausibility check, so a player can't get the ID of a namesake from another
era:

- PFR: the seasons in the basis data and on PFR must overlap.
- ESPN: dates of birth must not conflict and must fit the player's seasons. An
active ESPN rookie can't be a player who has been gone for years.

The daily workflow **reconciles** the mappings: it matches all players from
scratch and merges the result with the previously released mapping. Previous
matches are kept unless they fail the plausibility check, their ID is gone from
the source, or a stronger match claims the ID. IDs that the manual overwrite
file assigns to a player are never matched to another player. Each run prints
a report of all changes. A full rebuild that drops previous matches is
available with `mode = "rebuild"` or the workflow input `id_rebuild`.

## Checking Changes Without Uploading

Every upload of this package goes through one function that respects
dry-run mode. Run the complete pipeline locally with

``` r
# writes everything to build/dry_run and compares with the released data
source("build/dry_run.R")
```

or wrap any code in `players_dry_run()`. The workflow "Dry Run Players Data"
does the same on GitHub (on pull requests that touch R code or the manual
overwrite file, and on demand) and uploads the reports as artifact.

## Data Checks

Data checks are not part of the package tests. Tests only test code, run
offline, and don't depend on released data. The checks live in
`players_check()` and run in three places:

| Where | When | Secrets | What |
|---|---|---|---|
| Release gate | every release (nightly) | yes | Basis and the full dataset are checked before upload. Nothing is uploaded if a check fails or the released data can't be loaded for comparison. PFR and ESPN mappings abort on large changes. |
| "Check Players Data" workflow | every pull request, incl. forks | no | Builds the full dataset from the released components with the code and manual overwrite file of the pull request. Reports the checks and every ID that the changes of the manual overwrite file change. |
| "Dry Run Players Data" workflow | pull requests from branches of this repo, on demand | yes | Runs the complete pipeline incl. PFR and ESPN matching and the release gate. For pull requests from forks, a maintainer starts it with the pull request number and the reviewed commit SHA **after reviewing the code** (it runs with the repo secrets). Only that commit runs. |

Problems that a change introduces are errors. Problems that already exist in
the released data are warnings, so a pull request is never blocked by problems
it didn't create. Releases also abort if they drop more than 5% of the players
or change/remove more than 5% of an ID type. Set the environment variable
`PLAYERS_MAX_CHANGE_SHARE` (or the workflow input `max_change_share`) to
release larger changes on purpose.

The packages nflapi and nflverse.espn are private. They are only suggested,
so the package can be installed and checked without access to them (e.g. in
pull requests from forks). Only the functions that query new raw data need
them.

Since the workflows can't be perfect, there will always be mismatches or missing 
IDs. The package provides a solution for this problem. The ultimate source of truth 
is saved in `inst/players_manual_overwrite.json`. The package will load this data
inside the function `players_manual_overwrite()` and overwrites all IDs with the
ones in the json file. This allows us to manually modify IDs without having to
change code.

## How to Contribute?

Please see the [contribution guide](.github/CONTRIBUTING.md) 
for further information.

## What's New in Players V2?

Players data from this repo can be considered as version 2. They were officially 
introduced to nflverse in the offseason after the 2024 season and replace the 
data previously provided via `nflreadr::load_players()`. This is a **breaking 
change** because some variables have been removed or renamed. The table below 
compares all variables from v1 and v2 and shows which have been removed, which 
have been renamed and what they are now named, including a reason.

<div align="center">
<img src="man/figures/data_comparison.png" width="800px">
</div>
