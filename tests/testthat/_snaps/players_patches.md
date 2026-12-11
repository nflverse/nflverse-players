# players_patches() rejects malformed patch files

    Code
      read(patch_file(id_patch, "reason: a", "", id_patch, "reason: b", "to: x"))
    Condition
      Error:
      ! A record of the patch file has a field more than once. Is the empty line between two records missing?
    Code
      read(patch_file(id_patch, "reason: a", "source: b"))
    Condition
      Error:
      ! Unknown field source in the patch file.
    Code
      read(patch_file(id_patch))
    Condition
      Error:
      ! column, to, and reason are required.
      x In the patch file: "AAA000001 pfr_id".
    Code
      read(patch_file(id_patch[-3], "to:", "reason: a"))
    Condition
      Error:
      ! column, to, and reason are required.
      x In the patch file: "AAA000001 pfr_id".
    Code
      read(patch_file(id_patch, "gsis_id: 00-0000001", "reason: a"))
    Condition
      Error:
      ! Every record needs exactly one of esb_id and gsis_id.
      x In the patch file: "AAA000001 pfr_id".
    Code
      read(patch_file("esb_id: AAA00001", id_patch[-1], "reason: a"))
    Condition
      Error:
      ! Invalid key. An esb_id is 3 letters and 6 digits, a gsis_id "00-" and 7 digits.
      x In the patch file: "AAA00001 pfr_id".
    Code
      read(patch_file(id_patch[1], "column: smart_id", "to: x", "reason: a"))
    Condition
      Error:
      ! Can't patch column "smart_id". Columns that can be patched: pff_id, pfr_id, otc_id, espn_id, nfl_id, birth_date, display_name, common_first_name, first_name, last_name, college_name, height, and weight.
      x In the patch file: "AAA000001 smart_id".
    Code
      read(patch_file(id_patch, "from: NA", "reason: a"))
    Condition
      Error:
      ! Patches of IDs can't have a from value: they are always applied.
      x In the patch file: "AAA000001 pfr_id".
    Code
      read(patch_file(id_patch[1], "column: weight", "to: 200", "reason: a"))
    Condition
      Error:
      ! Patches of weight need a from value.
      x In the patch file: "AAA000001 weight".
    Code
      read(patch_file(id_patch[1], "column: birth_date", "from: NA", "to: 01/01/1990",
      "reason: a"))
    Condition
      Error:
      ! Values must have the format of their column (dates are YYYY-MM-DD, height and weight are numbers).
      x In the patch file: "AAA000001 birth_date".
    Code
      read(patch_file("esb_id: BBB000002", id_patch[-1], "reason: a", "", id_patch,
      "reason: b"))
    Condition
      Error:
      ! The patch file must be sorted by key (esb_id or gsis_id), then column.
      i The first record out of place is "AAA000001 pfr_id".
    Code
      players_patches(patch_file(id_patch, "reason: a"), patch_file(
        "esb_id,gsis_id,column,to", "AAA000001,,birth_date,x"))
    Condition
      Error:
      ! The ID crosswalk can only set IDs (pff_id, pfr_id, otc_id, espn_id, and nfl_id).
      x In the ID crosswalk: "AAA000001 birth_date".

