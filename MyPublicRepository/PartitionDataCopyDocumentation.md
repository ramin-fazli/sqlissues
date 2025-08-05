# Azure SQL Database Partition Data Copy Solutions

## Overview

This document provides optimized and efficient solutions for copying data from the previous day's partition to today's partition in Azure SQL Database. The solutions are specifically designed for the `ESMA_INS_C` table which is partitioned by `processed_date`.

## Table Structure Analysis

### Current Setup
- **Table**: `[dbo].[ESMA_INS_C]`
- **Partition Column**: `processed_date` (date)
- **Partition Function**: `PF_dbo_ESMA_INS` with daily partitions
- **Partition Scheme**: `PS_dbo_ESMA_INS` mapping all partitions to PRIMARY filegroup
- **Index**: Clustered Columnstore Index (`CCIX_dbo_ESMA_INS`)
- **Identity Column**: `ID` (int identity(1,1))

### Key Constraints
- Multiple foreign key relationships
- Unique constraints on `(processed_date, Fn_Id, Tr_Id)`
- Default values for `is_terminated` and `is_cancelled`

## Solution Options

### Option 1: Partition Switch Method (Most Efficient)

**Best for**: Large datasets, minimal downtime requirements

This method uses metadata operations for maximum efficiency:

```sql
-- Step 1: Create a staging table with identical structure
CREATE TABLE [dbo].[ESMA_INS_C_STAGING]	
(	
	processed_date	date	NOT NULL,
	ID	int	identity(1,1)	NOT NULL,
	Fn_Id	nvarchar(12)	NOT NULL,
	Tr_Id	nvarchar(4)	NOT NULL,
	Fn_ClssfctnTp_ID	smallint,	
	Fn_FullNm_ID	int,	
	Fn_ShrtNm_ID	int,
	Fn_NtnlCcy_ID	tinyint,
	Fn_CmdtyDerivInd	bit,
	Tr_AdmssnApprvlDtByIssr	datetime2(0),
	Tr_FrstTradDt	datetime2(0),
	Tr_TermntnDt	datetime2(0),
	Tr_IssrReq	bit,
	Tr_ReqForAdmssnDt	datetime2(0),
	Issr_ID	int,	
	Dv_PricMltplr	decimal(18,17),
	Dv_UndrlygInstrm_Sngl_Indx_Nm_RefRate_Nm_ID	int,
	Dv_UndrlygInstrm_Sngl_ISIN_ID	int,	
	Tc_IncnsstncyInd	bit,
	Tc_LastUpd	datetime2(0),
	Tc_NvrPblshd	bit,
	Tc_PblctnPrd_Dt	date,
	Tc_PblctnPrd_FrDt	date,
	Tc_PblctnPrd_ToDt	date,
	Tc_PblctnPrd_FrDtToDt_FrDt	date,
	Tc_PblctnPrd_FrDtToDt_ToDt	date,
	Tc_RlvntCmptntAuthrty_ID	smallint,
	Tc_RlvntTradgVn_ID	smallint,
	is_terminated bit DEFAULT 0,
    is_cancelled bit DEFAULT 0,
    
    INDEX [IX_STAGING_processed_date] NONCLUSTERED (processed_date)
) ON [PRIMARY];

-- Step 2: Copy data with updated processed_date
INSERT INTO [dbo].[ESMA_INS_C_STAGING] 
(processed_date, Fn_Id, Tr_Id, Fn_ClssfctnTp_ID, Fn_FullNm_ID, Fn_ShrtNm_ID, 
 Fn_NtnlCcy_ID, Fn_CmdtyDerivInd, Tr_AdmssnApprvlDtByIssr, Tr_FrstTradDt, 
 Tr_TermntnDt, Tr_IssrReq, Tr_ReqForAdmssnDt, Issr_ID, Dv_PricMltplr, 
 Dv_UndrlygInstrm_Sngl_Indx_Nm_RefRate_Nm_ID, Dv_UndrlygInstrm_Sngl_ISIN_ID, 
 Tc_IncnsstncyInd, Tc_LastUpd, Tc_NvrPblshd, Tc_PblctnPrd_Dt, Tc_PblctnPrd_FrDt, 
 Tc_PblctnPrd_ToDt, Tc_PblctnPrd_FrDtToDt_FrDt, Tc_PblctnPrd_FrDtToDt_ToDt, 
 Tc_RlvntCmptntAuthrty_ID, Tc_RlvntTradgVn_ID, is_terminated, is_cancelled)
SELECT 
    CAST(GETDATE() AS DATE) as processed_date, -- Today's date
    Fn_Id, Tr_Id, Fn_ClssfctnTp_ID, Fn_FullNm_ID, Fn_ShrtNm_ID, 
    Fn_NtnlCcy_ID, Fn_CmdtyDerivInd, Tr_AdmssnApprvlDtByIssr, Tr_FrstTradDt, 
    Tr_TermntnDt, Tr_IssrReq, Tr_ReqForAdmssnDt, Issr_ID, Dv_PricMltplr, 
    Dv_UndrlygInstrm_Sngl_Indx_Nm_RefRate_Nm_ID, Dv_UndrlygInstrm_Sngl_ISIN_ID, 
    Tc_IncnsstncyInd, Tc_LastUpd, Tc_NvrPblshd, Tc_PblctnPrd_Dt, Tc_PblctnPrd_FrDt, 
    Tc_PblctnPrd_ToDt, Tc_PblctnPrd_FrDtToDt_FrDt, Tc_PblctnPrd_FrDtToDt_ToDt, 
    Tc_RlvntCmptntAuthrty_ID, Tc_RlvntTradgVn_ID, is_terminated, is_cancelled
FROM [dbo].[ESMA_INS_C] 
WHERE processed_date = CAST(DATEADD(DAY, -1, GETDATE()) AS DATE); -- Yesterday's data

-- Step 3: Switch staging table data into main table
ALTER TABLE [dbo].[ESMA_INS_C_STAGING] 
SWITCH TO [dbo].[ESMA_INS_C] PARTITION $PARTITION.[PF_dbo_ESMA_INS](CAST(GETDATE() AS DATE));

-- Step 4: Clean up staging table
DROP TABLE [dbo].[ESMA_INS_C_STAGING];
```

**Advantages:**
- Fastest method (metadata operation)
- Minimal logging
- Atomic operation
- Low resource consumption

**Considerations:**
- Requires staging table creation
- Must ensure partition alignment

### Option 2: Direct INSERT with Batch Processing

**Best for**: Medium datasets, simple implementation

```sql
-- Use batch processing for large datasets
DECLARE @BatchSize INT = 10000;
DECLARE @RowsAffected INT = 1;

WHILE @RowsAffected > 0
BEGIN
    INSERT INTO [dbo].[ESMA_INS_C] 
    (processed_date, Fn_Id, Tr_Id, Fn_ClssfctnTp_ID, Fn_FullNm_ID, Fn_ShrtNm_ID, 
     Fn_NtnlCcy_ID, Fn_CmdtyDerivInd, Tr_AdmssnApprvlDtByIssr, Tr_FrstTradDt, 
     Tr_TermntnDt, Tr_IssrReq, Tr_ReqForAdmssnDt, Issr_ID, Dv_PricMltplr, 
     Dv_UndrlygInstrm_Sngl_Indx_Nm_RefRate_Nm_ID, Dv_UndrlygInstrm_Sngl_ISIN_ID, 
     Tc_IncnsstncyInd, Tc_LastUpd, Tc_NvrPblshd, Tc_PblctnPrd_Dt, Tc_PblctnPrd_FrDt, 
     Tc_PblctnPrd_ToDt, Tc_PblctnPrd_FrDtToDt_FrDt, Tc_PblctnPrd_FrDtToDt_ToDt, 
     Tc_RlvntCmptntAuthrty_ID, Tc_RlvntTradgVn_ID, is_terminated, is_cancelled)
    SELECT TOP (@BatchSize)
        CAST(GETDATE() AS DATE) as processed_date,
        Fn_Id, Tr_Id, Fn_ClssfctnTp_ID, Fn_FullNm_ID, Fn_ShrtNm_ID, 
        Fn_NtnlCcy_ID, Fn_CmdtyDerivInd, Tr_AdmssnApprvlDtByIssr, Tr_FrstTradDt, 
        Tr_TermntnDt, Tr_IssrReq, Tr_ReqForAdmssnDt, Issr_ID, Dv_PricMltplr, 
        Dv_UndrlygInstrm_Sngl_Indx_Nm_RefRate_Nm_ID, Dv_UndrlygInstrm_Sngl_ISIN_ID, 
        Tc_IncnsstncyInd, Tc_LastUpd, Tc_NvrPblshd, Tc_PblctnPrd_Dt, Tc_PblctnPrd_FrDt, 
        Tc_PblctnPrd_ToDt, Tc_PblctnPrd_FrDtToDt_FrDt, Tc_PblctnPrd_FrDtToDt_ToDt, 
        Tc_RlvntCmptntAuthrty_ID, Tc_RlvntTradgVn_ID, is_terminated, is_cancelled
    FROM [dbo].[ESMA_INS_C] src
    WHERE src.processed_date = CAST(DATEADD(DAY, -1, GETDATE()) AS DATE)
    AND NOT EXISTS (
        SELECT 1 FROM [dbo].[ESMA_INS_C] tgt 
        WHERE tgt.processed_date = CAST(GETDATE() AS DATE)
        AND tgt.Fn_Id = src.Fn_Id 
        AND tgt.Tr_Id = src.Tr_Id
    );
    
    SET @RowsAffected = @@ROWCOUNT;
END;
```

**Advantages:**
- Simple implementation
- Built-in duplicate prevention
- Controlled batch processing

**Considerations:**
- Slower than partition switch
- More transaction log usage

### Option 3: Optimized Stored Procedure (Recommended)

**Best for**: Production environments, automated daily operations

See the complete stored procedure in `CopyPartitionData.sql`. Key features:

- **Batch Processing**: Configurable batch sizes (default: 50,000 rows)
- **Duplicate Prevention**: Checks for existing records before inserting
- **Progress Tracking**: Real-time progress reporting
- **Error Handling**: Validates source data exists
- **Flexibility**: Custom source/target dates and batch sizes
- **Efficiency**: Uses temporary tables for optimized batching

## Usage Examples

### Basic Usage
```sql
-- Copy from yesterday to today (default behavior)
EXEC [dbo].[sp_CopyPartitionData];
```

### Custom Dates
```sql
-- Copy specific date ranges
EXEC [dbo].[sp_CopyPartitionData] 
    @SourceDate = '2025-08-04', 
    @TargetDate = '2025-08-05';
```

### Custom Batch Size
```sql
-- Use smaller batch size for resource-constrained environments
EXEC [dbo].[sp_CopyPartitionData] @BatchSize = 25000;
```

## Azure SQL Database Specific Optimizations

### 1. Columnstore Index Benefits
- Your table uses clustered columnstore index, excellent for analytical workloads
- Provides superior compression and query performance
- Optimized for batch inserts

### 2. Partition Elimination
- Queries automatically eliminate irrelevant partitions
- Reduces I/O and improves performance
- Leverages Azure SQL's query optimizer

### 3. Resource Management
- **DTU/eDTU Monitoring**: Monitor resource consumption during operations
- **Batch Sizing**: 50,000 rows balances performance and resource usage
- **Memory Optimization**: Temporary tables provide efficient processing

### 4. Transaction Log Considerations
- Batch processing reduces transaction log pressure
- Consider log backup frequency for large operations
- Monitor log space usage during execution

## Performance Recommendations

### 1. Timing
- **Run during off-peak hours** to minimize impact on other operations
- **Schedule consistently** for predictable resource usage patterns

### 2. Monitoring
- Monitor DTU/eDTU usage during operations
- Track execution time and adjust batch sizes accordingly
- Use Azure SQL Database monitoring tools

### 3. Scaling
- Consider temporarily increasing service tier for large datasets
- Use Premium or Business Critical tiers for better performance
- Scale back after operation completion

### 4. Maintenance
- Update partition function regularly to include new date ranges
- Monitor partition sizes and consider archiving old data
- Maintain statistics on partitioned columns

## Daily Automation Options

### 1. Azure SQL Database Jobs
```sql
-- Create a job to run daily at 2 AM
EXEC [dbo].[sp_CopyPartitionData];
```

### 2. Azure Logic Apps
- Create workflow to trigger stored procedure
- Add error handling and notification
- Schedule execution times

### 3. Azure Functions
- Serverless approach for triggering operations
- Integration with other Azure services
- Cost-effective for scheduled tasks

### 4. Azure Data Factory
- Part of larger ETL/ELT pipelines
- Rich monitoring and error handling
- Integration with data movement activities

## Error Handling and Monitoring

### 1. Common Issues
- **Partition function not updated**: Ensure new date ranges are added
- **Insufficient resources**: Monitor DTU/eDTU consumption
- **Foreign key violations**: Verify reference data exists
- **Timeout issues**: Reduce batch size or increase service tier

### 2. Monitoring Queries
```sql
-- Check partition data distribution
SELECT 
    SCHEMA_NAME(t.schema_id) AS SchemaName,
    t.name AS TableName,
    i.name AS IndexName,
    p.partition_number,
    p.rows,
    rv.value AS PartitionValue
FROM sys.tables t
JOIN sys.indexes i ON t.object_id = i.object_id
JOIN sys.partitions p ON i.object_id = p.object_id AND i.index_id = p.index_id
JOIN sys.partition_schemes ps ON i.data_space_id = ps.data_space_id
JOIN sys.partition_functions f ON ps.function_id = f.function_id
LEFT JOIN sys.partition_range_values rv ON f.function_id = rv.function_id 
    AND p.partition_number = rv.boundary_id
WHERE t.name = 'ESMA_INS_C'
ORDER BY p.partition_number;
```

### 3. Performance Monitoring
```sql
-- Monitor active sessions and resource usage
SELECT 
    session_id,
    status,
    command,
    cpu_time,
    reads,
    writes,
    elapsed_time_ms = total_elapsed_time,
    wait_type,
    wait_time,
    wait_resource
FROM sys.dm_exec_requests
WHERE command LIKE '%INSERT%' OR command LIKE '%SELECT%';
```

## Best Practices Summary

1. **Use the stored procedure approach** for production environments
2. **Schedule during off-peak hours** to minimize impact
3. **Monitor resource consumption** and adjust batch sizes accordingly
4. **Implement proper error handling** and alerting
5. **Test thoroughly** in non-production environments first
6. **Keep partition functions updated** with future date ranges
7. **Document operational procedures** for team members
8. **Regular performance reviews** to optimize batch sizes and timing

## Conclusion

The optimized stored procedure (`sp_CopyPartitionData`) provides the best balance of performance, reliability, and maintainability for copying partition data in Azure SQL Database. It handles the complexities of batch processing, duplicate prevention, and progress monitoring while leveraging Azure SQL's columnstore index and partitioning features for optimal performance.

For production use, implement proper monitoring, error handling, and automation to ensure reliable daily operations.
