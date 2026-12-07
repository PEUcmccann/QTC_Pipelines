-- Fixes #17 (part of #16): SP_MERGE_ZFCST_A03_SNAPSHOT re-syncs history from the
-- full current content of PROD_RAW.SAP.ZFCST_A03_SNAPSHOT for the changed
-- ZWNAPSHOT week(s), instead of inserting from the stream's row-level delta.
--
-- Why: ZFCST_A03_SNAPSHOT_STREAM only ever exposes the delta since the task's
-- last consumed offset. QTC's weekly full load lands in many separate commit
-- batches (65 for week 202648). The old procedure's DELETE+INSERT-from-stream
-- pattern assumed each stream read was the complete current state for that
-- week; when the hourly poll fired mid-load, it deleted the previous batch's
-- rows and replaced them with only the newest batch, permanently losing every
-- earlier batch. The stream is still used to detect WHICH week(s) changed
-- (and for the null-key diagnostic); the actual re-insert now always reads
-- the live base table, making every run idempotent regardless of how many
-- batches the load takes.
--
-- Run as ENGINEER_ROLE. Suspends/resumes TASK_MERGE_ZFCST_A03_SNAPSHOT around
-- the procedure replacement so no poll fires mid-change.

USE ROLE ENGINEER_ROLE;

ALTER TASK PROD_RAW.SAP.TASK_MERGE_ZFCST_A03_SNAPSHOT SUSPEND;

CREATE OR REPLACE PROCEDURE PROD_RAW.SAP."SP_MERGE_ZFCST_A03_SNAPSHOT"()
RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS CALLER
AS
$$
DECLARE
    v_source_count NUMBER;
    v_null_keys NUMBER;
    v_duplicates NUMBER;
    v_deleted NUMBER;
    v_inserted NUMBER;
    v_snapshots VARCHAR;
    v_exec_id VARCHAR DEFAULT UUID_STRING();
    v_err_msg VARCHAR;
BEGIN
    -- 1. Count NULL keys (stream diagnostic, unchanged)
    SELECT COUNT(*) INTO :v_null_keys
    FROM PROD_RAW.SAP.ZFCST_A03_SNAPSHOT_STREAM
    WHERE ZWNAPSHOT IS NULL AND METADATA$ACTION = 'INSERT';

    -- 2. Identify which ZWNAPSHOT(s) changed. The stream is only used as the
    --    trigger/change-detection signal from here on - not as the data source.
    SELECT LISTAGG(DISTINCT ZWNAPSHOT, ',') INTO :v_snapshots
    FROM PROD_RAW.SAP.ZFCST_A03_SNAPSHOT_STREAM
    WHERE ZWNAPSHOT IS NOT NULL AND METADATA$ACTION = 'INSERT';

    -- 3. Early exit if nothing changed
    IF (v_snapshots IS NULL) THEN
        INSERT INTO PROD_RAW.SAP.ZFCST_A03_MERGE_LOG
            (EXECUTION_ID, SOURCE_ROW_COUNT, NULL_KEYS_FOUND, STATUS, ERROR_MESSAGE)
        VALUES (:v_exec_id, 0, :v_null_keys, 'SKIPPED', 'No valid rows in stream');
        RETURN 'SKIPPED: No valid data';
    END IF;

    -- 4. Source count from the FULL current content of the base table for the
    --    affected week(s), not from the stream delta.
    SELECT COUNT(*) INTO :v_source_count
    FROM PROD_RAW.SAP.ZFCST_A03_SNAPSHOT
    WHERE ZWNAPSHOT IN (SELECT VALUE FROM TABLE(SPLIT_TO_TABLE(:v_snapshots, ',')));

    -- 5. Detect duplicates in the base table for the affected week(s)
    SELECT :v_source_count - COUNT(DISTINCT HASH(*)) INTO :v_duplicates
    FROM PROD_RAW.SAP.ZFCST_A03_SNAPSHOT
    WHERE ZWNAPSHOT IN (SELECT VALUE FROM TABLE(SPLIT_TO_TABLE(:v_snapshots, ',')));

    -- 6. Atomic delete + insert, sourced from the base table (idempotent: safe
    --    to re-run for the same week(s) regardless of load progress).
    BEGIN TRANSACTION;

        DELETE FROM PROD_RAW.SAP.ZFCST_A03
        WHERE ZWNAPSHOT IN (SELECT VALUE FROM TABLE(SPLIT_TO_TABLE(:v_snapshots, ',')));
        v_deleted := SQLROWCOUNT;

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
        WHERE ZWNAPSHOT IN (SELECT VALUE FROM TABLE(SPLIT_TO_TABLE(:v_snapshots, ',')));
        v_inserted := SQLROWCOUNT;

    COMMIT;

    -- 7. Audit log
    INSERT INTO PROD_RAW.SAP.ZFCST_A03_MERGE_LOG
        (EXECUTION_ID, SNAPSHOTS_AFFECTED, SOURCE_ROW_COUNT,
         ROWS_DELETED, ROWS_INSERTED, DUPLICATES_FOUND, NULL_KEYS_FOUND, STATUS)
    VALUES
        (:v_exec_id, :v_snapshots, :v_source_count,
         :v_deleted, :v_inserted, :v_duplicates, :v_null_keys, 'SUCCESS');

    RETURN 'SUCCESS: Deleted ' || :v_deleted || ', Inserted ' || :v_inserted ||
           ' rows for snapshots: ' || :v_snapshots;

EXCEPTION
    WHEN OTHER THEN
        ROLLBACK;
        v_err_msg := SQLCODE || ': ' || SQLERRM;
        INSERT INTO PROD_RAW.SAP.ZFCST_A03_MERGE_LOG
            (EXECUTION_ID, STATUS, ERROR_MESSAGE)
        VALUES (:v_exec_id, 'FAILED', :v_err_msg);
        RETURN 'FAILED: ' || :v_err_msg;
END;
$$;

ALTER TASK PROD_RAW.SAP.TASK_MERGE_ZFCST_A03_SNAPSHOT RESUME;
