# .check_source_coverage() refuses incomplete sources

    Code
      .check_source_coverage(c("1", "2"), "1", "PFR")
    Condition
      Error in `.check_source_coverage()`:
      ! 50% of previously matched PFR IDs are missing in the PFR source. The source is probably incomplete. Refusing to continue.

