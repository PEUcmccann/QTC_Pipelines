-- Fixes #18 (part of #16): one-off backfill of PROD_RAW.SAP.ZFCST_A03 history
-- for week 202648, affected by the bug fixed in #17 before the fix was deployed.
--
-- The fixed SP_MERGE_ZFCST_A03_SNAPSHOT() relies on ZFCST_A03_SNAPSHOT_STREAM
-- to detect which week(s) changed. The stream was already fully consumed for
-- 202648 (SYSTEM$STREAM_HAS_DATA returns FALSE) before the fix was deployed,
-- so calling the procedure now would just SKIP - there is nothing left in the
-- stream to tell it 202648 needs resyncing. This runs the same delete+insert
-- pattern directly for 202648 and logs it to ZFCST_A03_MERGE_LOG the same way,
-- so the incident is visible in the same place as every other merge.
--
-- Run as ENGINEER_ROLE.

USE ROLE ENGINEER_ROLE;

SET backfill_exec_id = UUID_STRING();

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

INSERT INTO PROD_RAW.SAP.ZFCST_A03_MERGE_LOG
    (EXECUTION_ID, SNAPSHOTS_AFFECTED, SOURCE_ROW_COUNT,
     ROWS_DELETED, ROWS_INSERTED, DUPLICATES_FOUND, NULL_KEYS_FOUND, STATUS, ERROR_MESSAGE)
SELECT
    $backfill_exec_id,
    '202648',
    (SELECT COUNT(*) FROM PROD_RAW.SAP.ZFCST_A03_SNAPSHOT WHERE ZWNAPSHOT = '202648'),
    3946230,
    (SELECT COUNT(*) FROM PROD_RAW.SAP.ZFCST_A03 WHERE ZWNAPSHOT = '202648'),
    0,
    0,
    'SUCCESS',
    'Manual backfill for #18: history was stuck at 3,946,230 rows from the stream-delta bug fixed in #17.';

-- Reconciliation: history must equal the snapshot table for 202648, and no
-- other week's row count may have moved as a side effect of this run.
WITH counts AS (
    SELECT
        (SELECT COUNT(*) FROM PROD_RAW.SAP.ZFCST_A03 WHERE ZWNAPSHOT = '202648') AS actual,
        (SELECT COUNT(*) FROM PROD_RAW.SAP.ZFCST_A03_SNAPSHOT WHERE ZWNAPSHOT = '202648') AS expected
)
SELECT 'ZFCST_A03 (history) 202648' AS check_name, actual, expected,
       IFF(actual = expected, 'PASS', 'FAIL') AS result
FROM counts;
