# .check_source_coverage() refuses incomplete sources

    Code
      .check_source_coverage(c("1", "2"), "1", "PFR")
    Condition
      Error in `.check_source_coverage()`:
      ! 50% of previously matched PFR IDs are missing in the PFR source. The source is probably incomplete. Refusing to continue.

# .previous_mapping() aborts if a required mapping can't be loaded

    Code
      .previous_mapping("pfr", "pfr_id", "pfr_match_method", new_basis())
    Condition
      Error in `.previous_mapping()`:
      ! Couldn't load the previous "pfr" mapping. Refusing to reconcile without it because previous matches would be lost. Use the rebuild mode to start from scratch.
      Caused by error in `players_download()`:
      ! No released component pfr

# .check_reconcile_changes() refuses large changes unless allowed

    Code
      .check_reconcile_changes(report, "PFR", max_change_share = 0.05)
    Condition
      Error in `.check_reconcile_changes()`:
      ! PFR reconcile changed or removed 1 of 4 previous matches (25%), more than the limit of 5%. Refusing to release. Set `PLAYERS_MAX_CHANGE_SHARE` to accept this.

