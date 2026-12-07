-- One-off backfill of PROD_RAW.SAP.ZFCST_A03 history for week 202648. See #16, #18.
-- On 2026-12-07 history held 3,946,230 rows for 202648 while the snapshot
-- table held 7,416,752 - the gap left by the bug fixed in #17.
--
-- The fixed SP_MERGE_ZFCST_A03_SNAPSHOT() finds which week(s) to resync from
-- ZFCST_A03_SNAPSHOT_STREAM. On 2026-12-07 the stream was already empty for
-- 202648 (SYSTEM$STREAM_HAS_DATA returned FALSE), so a CALL would just SKIP.
-- This runs the same delete+insert pattern directly for 202648 and logs it
-- to ZFCST_A03_MERGE_LOG the same way, so the record sits with every other
-- merge. Recorded on #18: this departs from "trigger one run of the fixed
-- procedure" because the stream had nothing left to trigger on.
--
-- Run as ENGINEER_ROLE.

USE ROLE ENGINEER_ROLE;

BEGIN TRANSACTION;

    DELETE FROM PROD_RAW.SAP.ZFCST_A03
    WHERE ZWNAPSHOT = '202648';

    INSERT INTO PROD_RAW.SAP.ZFCST_A03
    SELECT DISTINCT
        "0APO_DPVERS","0CALDAY","0CALMONTH","0CALMONTH2","0CALWEEK",
        "0CALYEAR","0COMP_CODE","0COMP_CODE___T","0COUNTRY","0COUNTRY___T",
        "0CUSTOMER","0CUSTOMER___T","0CUST_GROUP","0CUST_GROUP___T",
        "0CUST_SALES","0CUST_SALES___T","0DISTR_CHAN","0DISTR_CHAN___T",
        "0DIVISION","0DIVISION___T","0FISCPER","0FISCVARNT","0FISCYEAR",
        "0MATERIAL","0MATERIAL___T","0MAT_PLANT","0MAT_PLANT___T",
        "0MAT_SALES","0MAT_SALES___T","0PLANT","0PLANT___T",
        "0PROMOTION","0PROMOTION___T","0REQTSN","0SALESORG","0SALESORG___T",
        "0SALES_OFF","0SALES_OFF___T","0SALES_UNIT","0SALES_UNIT___T",
        "0SOLD_TO","0SOLD_TO___T","ZAPOSNAP","ZCOUNTMAT","ZCST_MAT",
        "ZCUSTMATR","ZCWEEK","ZPRODNR","ZWEEK","ZWEEK_YR","ZWNAPSHOT",
        "1ROWCOUNT","ZACTSALE","ZACT_LY1","ZACT_LY2","ZAVG_PROM",
        "ZAVPSALES","ZBASESALE","ZCLESALE","ZCOM_PROM","ZCUSOLDW",
        "ZCUSTFCT2","ZCUSTFOLD","ZCUSTFORC","ZCUSTID","ZDESECLE",
        "ZDICHAIND","ZDISTCHLS","ZDOD","ZDODPCT","ZDPEXTRA1",
        "ZDPEXTRA2","ZDPEXTRA3","ZDPGETOSP","ZDPSOTOSP","ZFFGETOSP",
        "ZFFSOTOSP","ZFINALFC","ZFINAL_LS","ZFORCADJU","ZFORCPROM",
        "ZFOREOLD","ZFORSEA","ZGROWTH","ZLOCSPLIT","ZLTGRP",
        "ZMANADJ","ZPRMO","ZPROCON_C","ZPROINLS","ZPROMHIS",
        "ZPROM_ADJ","ZPROM_UNC","ZPROUNC_C","ZSEASINDE","ZSTATFORC",
        "ZTENDERS","ZTUKSPLIT"
    FROM PROD_RAW.SAP.ZFCST_A03_SNAPSHOT
    WHERE ZWNAPSHOT = '202648';

COMMIT;

-- 3946230 is the row count the 2026-12-07 pre-backfill check found stuck in
-- history for 202648 (see #18). DUPLICATES_FOUND and NULL_KEYS_FOUND are 0
-- because this is a hand-written log row, not measured by the procedure.
INSERT INTO PROD_RAW.SAP.ZFCST_A03_MERGE_LOG
    (EXECUTION_ID, SNAPSHOTS_AFFECTED, SOURCE_ROW_COUNT,
     ROWS_DELETED, ROWS_INSERTED, DUPLICATES_FOUND, NULL_KEYS_FOUND, STATUS, ERROR_MESSAGE)
SELECT
    UUID_STRING(),
    '202648',
    (SELECT COUNT(*) FROM PROD_RAW.SAP.ZFCST_A03_SNAPSHOT WHERE ZWNAPSHOT = '202648'),
    3946230,
    (SELECT COUNT(*) FROM PROD_RAW.SAP.ZFCST_A03 WHERE ZWNAPSHOT = '202648'),
    0,
    0,
    'SUCCESS',
    'Manual backfill for #18. Pre-backfill count on 2026-12-07 was 3,946,230, from the stream-delta bug fixed in #17.';

-- Reconciliation. History must equal the snapshot table for 202648. The four
-- weeks loaded just before it (expected values from the 2026-12-07 pre-backfill
-- check) must be unchanged, so the backfill touched only 202648.
WITH counts AS (
    SELECT
        (SELECT COUNT(*) FROM PROD_RAW.SAP.ZFCST_A03 WHERE ZWNAPSHOT = '202648') AS actual,
        (SELECT COUNT(*) FROM PROD_RAW.SAP.ZFCST_A03_SNAPSHOT WHERE ZWNAPSHOT = '202648') AS expected
),
checks AS (
    SELECT 1 AS ord, 'ZFCST_A03 (history) 202648 equals the snapshot table' AS check_name,
           (SELECT actual FROM counts) AS actual, (SELECT expected FROM counts) AS expected
    UNION ALL SELECT 2, '202643 unchanged by this backfill', (SELECT COUNT(*) FROM PROD_RAW.SAP.ZFCST_A03 WHERE ZWNAPSHOT = '202643'), 6681607
    UNION ALL SELECT 3, '202644 unchanged by this backfill', (SELECT COUNT(*) FROM PROD_RAW.SAP.ZFCST_A03 WHERE ZWNAPSHOT = '202644'), 6681707
    UNION ALL SELECT 4, '202646 unchanged by this backfill', (SELECT COUNT(*) FROM PROD_RAW.SAP.ZFCST_A03 WHERE ZWNAPSHOT = '202646'), 7242781
    UNION ALL SELECT 5, '202647 unchanged by this backfill', (SELECT COUNT(*) FROM PROD_RAW.SAP.ZFCST_A03 WHERE ZWNAPSHOT = '202647'), 7336595
)
SELECT check_name, actual, expected, IFF(actual = expected, 'PASS', 'FAIL') AS result
FROM checks
ORDER BY ord;
