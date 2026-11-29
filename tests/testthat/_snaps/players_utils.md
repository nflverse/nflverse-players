# .check_private_package() explains missing private packages

    Code
      .check_private_package("notapackage")
    Condition
      Error in `.check_private_package()`:
      ! Package notapackage is required to query new raw data. It's a private nflverse package that needs a GitHub token with read access.

