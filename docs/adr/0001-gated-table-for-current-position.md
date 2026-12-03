# The current position is a gated table, not a dynamic table

The slice tasks truncate before they load, so a dynamic table that refreshes on a lag can publish a half-loaded BoM (PROD BOM already carries this risk). For DEV ZPP_A01 a Snowflake task builds `DEV_STAGING.SAP.BILLOFMATERIALS` only when all 8 slice tables pass a completeness check, then swaps it in. On a failed run consumers keep the previous complete position, and the outcome goes to a log table. The Monday snapshot is copied from the same complete position, dated Monday, and is skipped, not filled with stale data, if Monday's run does not complete.

## Considered options

- Dynamic table on a lag (the PROD BOM pattern): simpler, but cannot tell a complete run from a partial one.
- Qlik Automate runs the slice tasks and waits for all of them: one owner for the run, but a second tool to maintain.

## Consequences

- Completeness is inferred in Snowflake: each slice was touched in this run and each slice and the total are within 2% of the last published position. A real change of more than 2% holds the run until someone releases it.
- PROD BOM keeps its dynamic table until PROD is designed separately.
