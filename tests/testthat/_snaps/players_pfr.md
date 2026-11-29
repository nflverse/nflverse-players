# players_pfr_release() refuses to reconcile without the previous mapping

    Code
      players_pfr_release(mode = "reconcile")
    Condition
      Error in `.previous_mapping()`:
      ! Couldn't load the previous "pfr" mapping. Refusing to reconcile without it because previous matches would be lost. Use the rebuild mode to start from scratch.
      Caused by error in `players_download()`:
      ! No released component pfr

# players_pfr_release() refuses to release large changes

    Code
      suppressMessages(players_pfr_release(mode = "reconcile"))
    Condition
      Error in `.check_reconcile_changes()`:
      ! PFR reconcile changed or removed 1 of 3 previous matches (33.33%), more than the limit of 5%. Refusing to release. Set `PLAYERS_MAX_CHANGE_SHARE` to accept this.

