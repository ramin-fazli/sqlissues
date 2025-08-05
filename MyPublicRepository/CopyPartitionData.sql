-- Optimized stored procedure for copying partition data in Azure SQL Database
CREATE OR ALTER PROCEDURE [dbo].[sp_CopyPartitionData]
    @SourceDate DATE = NULL,
    @TargetDate DATE = NULL,
    @BatchSize INT = 50000
AS
BEGIN
    SET NOCOUNT ON;
    
    -- Default to yesterday and today if not specified
    IF @SourceDate IS NULL
        SET @SourceDate = CAST(DATEADD(DAY, -1, GETDATE()) AS DATE);
        
    IF @TargetDate IS NULL
        SET @TargetDate = CAST(GETDATE() AS DATE);
    
    DECLARE @RowsProcessed INT = 0;
    DECLARE @TotalRows INT;
    DECLARE @RowsAffected INT = 1;
    
    -- Check if source partition has data
    SELECT @TotalRows = COUNT(*) 
    FROM [dbo].[ESMA_INS_C] 
    WHERE processed_date = @SourceDate;
    
    IF @TotalRows = 0
    BEGIN
        PRINT 'No data found in source partition for date: ' + CAST(@SourceDate AS VARCHAR(10));
        RETURN;
    END;
    
    PRINT 'Starting copy operation...';
    PRINT 'Source Date: ' + CAST(@SourceDate AS VARCHAR(10));
    PRINT 'Target Date: ' + CAST(@TargetDate AS VARCHAR(10));
    PRINT 'Total rows to copy: ' + CAST(@TotalRows AS VARCHAR(20));
    
    -- Create a temporary table for efficient processing
    CREATE TABLE #TempCopy (
        Fn_Id NVARCHAR(12),
        Tr_Id NVARCHAR(4),
        RowNum BIGINT
    );
    
    -- Get unique identifiers for batching
    INSERT INTO #TempCopy (Fn_Id, Tr_Id, RowNum)
    SELECT Fn_Id, Tr_Id, ROW_NUMBER() OVER (ORDER BY Fn_Id, Tr_Id)
    FROM [dbo].[ESMA_INS_C] 
    WHERE processed_date = @SourceDate
    AND NOT EXISTS (
        SELECT 1 FROM [dbo].[ESMA_INS_C] tgt 
        WHERE tgt.processed_date = @TargetDate
        AND tgt.Fn_Id = [dbo].[ESMA_INS_C].Fn_Id 
        AND tgt.Tr_Id = [dbo].[ESMA_INS_C].Tr_Id
    );
    
    DECLARE @MinRow BIGINT = 1;
    DECLARE @MaxRow BIGINT;
    SELECT @MaxRow = MAX(RowNum) FROM #TempCopy;
    
    -- Process in batches
    WHILE @MinRow <= @MaxRow
    BEGIN
        INSERT INTO [dbo].[ESMA_INS_C] 
        (processed_date, Fn_Id, Tr_Id, Fn_ClssfctnTp_ID, Fn_FullNm_ID, Fn_ShrtNm_ID, 
         Fn_NtnlCcy_ID, Fn_CmdtyDerivInd, Tr_AdmssnApprvlDtByIssr, Tr_FrstTradDt, 
         Tr_TermntnDt, Tr_IssrReq, Tr_ReqForAdmssnDt, Issr_ID, Dv_PricMltplr, 
         Dv_UndrlygInstrm_Sngl_Indx_Nm_RefRate_Nm_ID, Dv_UndrlygInstrm_Sngl_ISIN_ID, 
         Tc_IncnsstncyInd, Tc_LastUpd, Tc_NvrPblshd, Tc_PblctnPrd_Dt, Tc_PblctnPrd_FrDt, 
         Tc_PblctnPrd_ToDt, Tc_PblctnPrd_FrDtToDt_FrDt, Tc_PblctnPrd_FrDtToDt_ToDt, 
         Tc_RlvntCmptntAuthrty_ID, Tc_RlvntTradgVn_ID, is_terminated, is_cancelled)
        SELECT 
            @TargetDate as processed_date,
            src.Fn_Id, src.Tr_Id, src.Fn_ClssfctnTp_ID, src.Fn_FullNm_ID, src.Fn_ShrtNm_ID, 
            src.Fn_NtnlCcy_ID, src.Fn_CmdtyDerivInd, src.Tr_AdmssnApprvlDtByIssr, src.Tr_FrstTradDt, 
            src.Tr_TermntnDt, src.Tr_IssrReq, src.Tr_ReqForAdmssnDt, src.Issr_ID, src.Dv_PricMltplr, 
            src.Dv_UndrlygInstrm_Sngl_Indx_Nm_RefRate_Nm_ID, src.Dv_UndrlygInstrm_Sngl_ISIN_ID, 
            src.Tc_IncnsstncyInd, src.Tc_LastUpd, src.Tc_NvrPblshd, src.Tc_PblctnPrd_Dt, src.Tc_PblctnPrd_FrDt, 
            src.Tc_PblctnPrd_ToDt, src.Tc_PblctnPrd_FrDtToDt_FrDt, src.Tc_PblctnPrd_FrDtToDt_ToDt, 
            src.Tc_RlvntCmptntAuthrty_ID, src.Tc_RlvntTradgVn_ID, src.is_terminated, src.is_cancelled
        FROM [dbo].[ESMA_INS_C] src
        INNER JOIN #TempCopy tmp ON src.Fn_Id = tmp.Fn_Id AND src.Tr_Id = tmp.Tr_Id
        WHERE src.processed_date = @SourceDate
        AND tmp.RowNum BETWEEN @MinRow AND @MinRow + @BatchSize - 1;
        
        SET @RowsAffected = @@ROWCOUNT;
        SET @RowsProcessed = @RowsProcessed + @RowsAffected;
        SET @MinRow = @MinRow + @BatchSize;
        
        -- Progress reporting
        IF @RowsProcessed % (@BatchSize * 10) = 0 OR @MinRow > @MaxRow
        BEGIN
            PRINT 'Processed: ' + CAST(@RowsProcessed AS VARCHAR(20)) + ' of ' + CAST(@TotalRows AS VARCHAR(20)) + ' rows';
        END;
    END;
    
    DROP TABLE #TempCopy;
    
    PRINT 'Copy operation completed successfully.';
    PRINT 'Total rows copied: ' + CAST(@RowsProcessed AS VARCHAR(20));
END;
GO

-- Usage examples:
-- EXEC [dbo].[sp_CopyPartitionData]; -- Copy from yesterday to today
-- EXEC [dbo].[sp_CopyPartitionData] @SourceDate = '2025-08-04', @TargetDate = '2025-08-05';
-- EXEC [dbo].[sp_CopyPartitionData] @BatchSize = 25000; -- Custom batch size
