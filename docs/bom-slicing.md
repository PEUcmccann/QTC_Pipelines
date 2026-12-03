# BoM landing in slices (DEV and PROD)

The BoM loads in slices because HANA times out on one read of the whole view. This note explains the slices and how to keep them correct.

DEV and PROD use different SAP views. DEV reads the BW view ZPP_A01. PROD still reads `C_BOMITEMVALIDMATERIALSEXPLOSION` in 11 slices. See the PROD section.

## DEV: ZPP_A01

On 2026-12-01 the DEV project `SAP_BW_BILLOFMATERIALS_SLICED` (ID `6b001cac615236a2d9dcb200`) holds 8 slice tasks for ZPP_A01. This replaced the 11 BoM slice tasks.

- Source view: `_SYS_BIC."system-local.bw.bw2hana/ZPP_A01"`. Source connection: `DEV_SRC_SAP_HBP_BW`.
- Target connection: `DEV_TGT_SNOWFLAKE_DEV_RAW`. Target schema: `SAP`.
- Each task is a full load. It writes `ZPP_A01_<nn>` and truncates the table first.
- One task for the whole view ran 12 minutes on 2026-12-01 and loaded no rows. So the view is sliced.
- The first design reused the BoM ranges. They did not fit ZPP_A01, so the slices follow the real row spread.

### Slice rules

The slices do not overlap. Together they cover every plant in the data on 2026-12-01.

| Slice | Filter | Rows (2026-12-01) |
| --- | --- | --- |
| 01 | `0PLANT` below `2504` | 462,616 |
| 02 | `0PLANT` from `2504` up to `FR90` | 416,328 |
| 03 | `0PLANT` from `FR93` up to `PF53` | 449,580 |
| 04 | `0PLANT` from `PF53`, except `PF69` | 514,660 |
| 05-07 | Plant `PF69`, split by `4ZPP_A01_BOMNUMBER` range | 422,184 / 477,648 / 471,444 |
| 08 | Plants `FR90`, `FR91`, `FR92` | 615,536 |

The filters are in each task dataset, in `transformations.filter`. The build script is `scripts/build-zpp-a01-sliced.ps1`.

### Current position and Monday snapshot

- Consumers read the table `DEV_STAGING.SAP.BILLOFMATERIALS`. It is the current position. ADR 0001 explains why it is a table, not a dynamic table.
- The procedure `BILLOFMATERIALS_PUBLISH` is the gate. It publishes only if all 8 slices were loaded in the last 6 hours. Each slice and the total must be within 2% of the last publish.
- If the gate fails, the old position stays. The gate writes `HELD` and the failing check to `BILLOFMATERIALS_LOG`.
- The procedure `BILLOFMATERIALS_SNAPSHOT_MONDAY` copies the position into `BILLOFMATERIALS_SNAPSHOT` on a Monday. It runs only if the gate published that day. Otherwise it writes `SKIPPED` to the log.
- The DDL is in `sql/dev/billofmaterials_position.sql`. The checks are in `sql/dev/billofmaterials_reconciliation.sql`.
- The tasks `BILLOFMATERIALS_PUBLISH_TASK` (03:00 London time) and `BILLOFMATERIALS_SNAPSHOT_TASK` have run since 2026-12-01. The owner says the QTC slice tasks run daily at 02:00. The API has no schedule command, so this is not checked here.
- To release a held run, check the cause. Then run `CALL DEV_STAGING.SAP.BILLOFMATERIALS_PUBLISH(TRUE, 6, NULL)`.

### Columns

The position keeps the 32 ZPP_A01 columns. It renames 12 of them to the old BoM names.

| ZPP_A01 column | Old name |
| --- | --- |
| `0PLANT` | `PLANT` |
| `4ZPP_A01_BOMNUMBER` | `BILLOFMATERIAL` |
| `4ZPP_A01_BOMITEMNUMBER` | `BILLOFMATERIALITEMNUMBER` |
| `4ZPP_A01_BOMCATEGORY` | `BILLOFMATERIALCATEGORY` |
| `4ZPP_A01_MATERIAL` | `MATERIAL` |
| `4ZPP_A01_COMPONENT` | `BILLOFMATERIALCOMPONENT` |
| `4ZPP_A01_BASEUNITOFMEASURE` | `BILLOFMATERIALUNIT` |
| `4ZPP_A01_UNIT` | `BILLOFMATERIALITEMUNIT` |
| `0VALIDFROM` | `BOMVALIDITYSTARTDATE` |
| `0VALIDTO` | `BOMVALIDITYENDDATE` |
| `4ZPP_A01_BASEQUANTITY` | `BILLOFMATERIALQUANTITY` |
| `4ZPP_A01_QUANTITY` | `BILLOFMATERIALITEMQUANTITY` |

The old object had 29 columns. These 17 have no ZPP_A01 source:

- `CLIENT`, `BILLOFMATERIALVARIANT`, `BILLOFMATERIALVARIANTUSAGE`, `BILLOFMATERIALSTATUS`, `MATERIALTYPE`, `BILLOFMATERIALCOMPONENTTYPE`.
- `BILLOFMATERIALITEMEXTENDEDQUANTITY`, `HIERARCHY_LEVEL`.
- The seven `PARENT_*` columns.
- `BILLOFMATERIALVARIANT` may match `4ZPP_A01_ALTERNATIVEBOM`. This is Unknown, so it is not mapped.

### Keep it correct

- Run all 8 tasks to refresh. Do not query the slice tables during a refresh.
- Run the reconciliation file after each full reload. Check 5 shows REVIEW while a slice has more than 500,000 rows.
- On 2026-12-01 slices 04 and 08 had more than 500,000 rows. Both loaded without a timeout. Re-slice if a load times out.
- Between two loads on 2026-12-01, slice 08 grew by 1,480 rows. The source changed.

### Drills

Run these in DEV after a change to the gate. Each drill needs a complete load first.

1. Gate hold: `CALL DEV_STAGING.SAP.BILLOFMATERIALS_PUBLISH(FALSE, 0, NULL)` must return `HELD`. The position must not change.
2. Monday snapshot: publish with `P_TODAY` set to a Monday. Then run `BILLOFMATERIALS_SNAPSHOT_MONDAY` with the same date. It must return `TAKEN`.
3. Repeat the snapshot call with the same date. It must return `Snapshot already taken`.
4. Call the snapshot with a Monday that has no publish. It must return `SKIPPED`.
5. Delete the drill rows from the snapshot and log tables after the drills.

On 2026-12-01 all five drills gave the expected result.

## DEV: old BoM view

On 2026-12-01 the owner approved the drop of the old DEV view `DEV_RAW.SAP.BILLOFMATERIALS` and its 11 slice tables. They are gone. On 2026-11-26 the user STHOMPSON read the view.

The first project `SAP_BW_BILLOFMATERIALS` (ID `6b001421443ce800a27244a9`) is unused. The API cannot delete it. Delete it in the Qlik Cloud UI.

## PROD: the old BoM view

PROD reads `_SYS_BIC."jbs_bw4_hana.edw.plm.bom/C_BOMITEMVALIDMATERIALSEXPLOSION"` in 11 slices. Consumers read the dynamic table `PROD_STAGING.SAP.BILLOFMATERIALS`.

### PROD slice rules

The PROD slices use the old DEV ranges. Together they equal `PLANT IN (96 plants)` from the Qlik Sense statement.

| Slice | Filter | Rows (2026-11-20) |
| --- | --- | --- |
| 01-06 | Plant `2500`, split by `BILLOFMATERIAL` range | about 212,000 each |
| 07-09 | Plant `PF69`, split by `BILLOFMATERIAL` range | about 169,000 each |
| 10 | Plants `FR90`, `FR91`, `FR92` | 285,695 |
| 11 | The other plants in the list of 96 | 459,000 |

The range limits are in each task dataset, in `transformations.filter`. Slice 11 also catches any plant that is in the list of 96 but not in slices 01-10.

### Keeping PROD correct

- Run all 11 tasks to refresh. Each task truncates its table first. Do not query the view during a refresh.
- Check for skew after a refresh. If one slice has more than 500,000 rows, move its range limits.
- The first limit was 400,000. Slice 11 has about 459,000 rows and does not time out. So the limit is now 500,000.
- The `PLANT NOT IN (...)` list in the Qlik Sense statement has 818 plants. None of them is in the include list. The slices do not use it.
- A QVD built before the load has fewer rows if SAP changed after the QVD was built. On 2026-11-20 the load had 32 more rows than the QVD, all in plant `PF56`.

No schedule is set in PROD. Ask before you enable one.

### Steps to build PROD from the DEV export

1. Copy the DEV export folder `SAP_BW_BILLOFMATERIALS_SLICED_2026-11-20T10_23_17.420Z_ALL`.
2. In `bindings.json`, change the source to `PROD.PROD_SRC_SAP_HBP_BW`.
3. In `bindings.json`, change the target to `PROD.PROD_TGT_SNOWFLAKE_PROD_RAW`.
4. Write `vars.json` with the PROD connection IDs in `nameToIdMap`.
5. Create the project in the PROD space. Then pack, import, validate and prepare. See `docs/qtc-import.md`.
6. Run the smallest slice first. Then run the other 10.
7. Run `sql/prod/billofmaterials_dynamic_table.sql` as `ENGINEER_ROLE`.
8. Run `sql/prod/billofmaterials_reconciliation.sql`.
9. Compare the per-plant counts with the QVD by hand. The QVD is not in Snowflake. Use `docs/qvds/masterdata/bill_of_materials.csv`.
10. Export the project into a new folder `<PROJECT>_<timestamp>_ALL`.

### What was built in PROD

- Project: `SAP_BW_BILLOFMATERIALS_SLICED` (ID `6b004ecf615236a2d9dcb2c3`), PROD space. Source connection: `PROD_SRC_SAP_HBP_BW`. Target connection: `PROD_TGT_SNOWFLAKE_PROD_RAW`. Target schema: `SAP`.
- The slice ranges are the DEV ranges. All 11 tasks ran once on 2026-11-20 in about 2 minutes. HANA did not time out.
- The slices land in `PROD_RAW.SAP.BILLOFMATERIALS_01` to `_11`. The combined object is the dynamic table `PROD_STAGING.SAP.BILLOFMATERIALS`. On 2026-11-20 it had 2,528,670 rows.
- The dynamic table uses `STAGING_WH`, `TARGET_LAG` 24 hours and owner `ENGINEER_ROLE`. The DDL is in `sql/prod/billofmaterials_dynamic_table.sql`.
- The reconciliation query is `sql/prod/billofmaterials_reconciliation.sql`. Run it after each full reload.
- On 2026-11-20 slice 11 had 459,556 rows. This is below the 500,000 limit.
- On 2026-11-20 PROD had small count differences from DEV in 4 plants (PF57, 2501, PF56, 2503). The cause is Unknown.
- `PROD_RAW.SAP.BOM` is an empty table that is not part of this build. Do not use it.
- The export is in the folder `SAP_BW_BILLOFMATERIALS_SLICED_2026-11-20T14_02_42.117Z_ALL`. It is the PROD project. The DEV export has an earlier timestamp.

## Where sliced data comes together

Use this pattern for every sliced view.

1. The slice tasks write the slice tables to the raw database. QTC writes only to the raw database.
2. One combined object combines the slice tables with `UNION ALL BY NAME`. It lives in the staging database, in the schema that matches the raw schema.
3. The combined object is a dynamic table, not a view. A view shows partial data while a slice truncates its table.
4. Consumers read the combined object only. They never read the slice tables.

Open risk in PROD: the dynamic table refreshes every 24 hours, whatever the slice schedule. If a slice reload is running at refresh time, the table holds partial data until the next refresh. When you set a schedule, finish the 11 slices well before the refresh time. DEV has such a gate. See ADR 0001. PROD does not.
