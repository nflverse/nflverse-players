# players_basis_release() refuses to release duplicated players

    Code
      suppressMessages(players_basis_release(supplement_rosters = FALSE))
    Output
          gsis_id display_name rookie_season    esb_id
       00-0000001     John Doe          2020 DOE000001
       00-0000002     John Doe          2020 DOE000001
          gsis_id display_name rookie_season                             smart_id
       00-0000001     John Doe          2020 00000000-0000-0000-0000-000000000001
       00-0000002     John Doe          2020 00000000-0000-0000-0000-000000000001
    Condition
      Error in `players_check_abort()`:
      ! Players data failed 2 checks.
      x duplicated_ids (esb_id): 1 new and 0 released duplicated values
      x duplicated_ids (smart_id): 1 new and 0 released duplicated values

# players_basis_release() releases nothing without the released basis

    Code
      suppressMessages(players_basis_release(supplement_rosters = FALSE))
    Condition
      Error in `players_basis_release()`:
      ! Couldn't load the released "basis" data. Refusing to release without comparing to it.
      Caused by error in `players_download()`:
      ! No released component basis

