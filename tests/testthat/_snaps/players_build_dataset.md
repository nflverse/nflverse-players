# players_build_dataset() releases nothing if a check fails

    Code
      suppressMessages(players_build_dataset(release = TRUE))
    Output
          gsis_id    display_name rookie_season espn_id
       00-0000384 Charles Anthony          1996    1001
        ANT103822 Charles Anthony          1974    1001
    Condition
      Error in `players_check_abort()`:
      ! Players data failed 1 check.
      x duplicated_ids (espn_id): 1 new and 0 released duplicated values

# players_build_dataset() can't release without checks

    Code
      players_build_dataset(release = TRUE, check = FALSE)
    Condition
      Error in `players_build_dataset()`:
      ! Can't release without checks.

