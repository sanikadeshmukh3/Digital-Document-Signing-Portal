# Phase 7: GUI query performance evidence

- Generated: 2026-12-07 01:15:29
- Database: `p11_scratch_test` on MySQL 8.0.46-0ubuntu0.24.04.5
- Grid rows (vw_WorkflowGrid): **10,005**; deep-page tests at row **5,002**
- Timings: median of 5 runs, client-side, including fetch
- Grid SQL built by `app/grid.py` (the API's own builder)

## Table sizes

| Table | Rows |
|---|---|
| Workflow | 10,005 |
| WorkflowStep | 21,054 |
| WorkflowParticipant | 21,054 |
| Document | 10,004 |
| AuditLog | 46,796 |
| User | 110 |


## Summary

| Query | Median ms | Rows returned | Workflow access (type / index) | Est. Workflow rows read |
|---|---|---|---|---|
| Grid: first page | 2.68 | 51 | index / idx_Workflow_StartDate_ID | 51 |
| Grid: page at row 5,002 (keyset cursor) | 3.04 | 51 | range / idx_Workflow_StartDate_ID | 5,004 |
| Grid: page at row 5,002 (OFFSET, NOT used by the app) | 36.83 | 51 | ALL / NO INDEX | 9,490 |
| Grid: status = ACTIVE | 9.96 | 51 | ALL / NO INDEX | 9,490 |
| Grid: status = COMPLETED | 12.39 | 51 | ALL / NO INDEX | 9,490 |
| Grid: ownerId = 114 | 6.47 | 51 | ref / idx_Workflow_Document | 1 |
| Grid: title contains 'Contract' | 12.05 | 51 | ref / idx_Workflow_Document | 1 |
| Drill-down: Completed Today | 4.38 | 0 | ALL / NO INDEX | 9,490 |
| Drill-down: Overdue Active | 9.85 | 51 | ALL / NO INDEX | 9,490 |
| Count: all workflows | 38.93 | 1 | ALL / NO INDEX | 9,490 |
| Count: status = ACTIVE | 14.90 | 1 | ALL / NO INDEX | 9,490 |
| Dashboard: daily metrics | 10.07 | 6 | ref / idx_Workflow_Status; range / idx_Workflow_StartDate_ID; ref / idx_Workflow_Status; range / idx_Workflow_Status_Expiration; ref / idx_Workflow_Status; ref / idx_Workflow_Status | 11,132 |


## With vs. without the grid paging indexes

Indexes made INVISIBLE for the second column: `idx_Workflow_StartDate_ID`, `idx_Workflow_Status_StartDate_ID`. They were made visible again afterwards.

| Query | With indexes (ms) | Without (ms) | Speed-up | Est. Workflow rows with | Est. Workflow rows without | Access without |
|---|---|---|---|---|---|---|
| Grid: first page | 2.68 | 8.64 | 3.2x | 51 | 9,490 | ALL / NO INDEX |
| Grid: page at row 5,002 (keyset cursor) | 3.04 | 7.50 | 2.5x | 5,004 | 9,490 | ALL / NO INDEX |
| Grid: page at row 5,002 (OFFSET, NOT used by the app) | 36.83 | 29.93 | 0.8x | 9,490 | 9,490 | ALL / NO INDEX |
| Grid: status = ACTIVE | 9.96 | 8.92 | 0.9x | 9,490 | 9,490 | ALL / NO INDEX |
| Grid: status = COMPLETED | 12.39 | 9.82 | 0.8x | 9,490 | 9,490 | ALL / NO INDEX |
| Grid: ownerId = 114 | 6.47 | 5.87 | 0.9x | 1 | 1 | ref / idx_Workflow_Document |
| Grid: title contains 'Contract' | 12.05 | 12.42 | 1.0x | 1 | 1 | ref / idx_Workflow_Document |
| Drill-down: Completed Today | 4.38 | 5.44 | 1.2x | 9,490 | 9,490 | ALL / NO INDEX |
| Drill-down: Overdue Active | 9.85 | 9.69 | 1.0x | 9,490 | 9,490 | ALL / NO INDEX |
| Count: all workflows | 38.93 | 29.18 | 0.7x | 9,490 | 9,490 | ALL / NO INDEX |
| Count: status = ACTIVE | 14.90 | 14.71 | 1.0x | 9,490 | 9,490 | ALL / NO INDEX |
| Dashboard: daily metrics | 10.07 | 11.62 | 1.2x | 11,132 | 20,621 | ref / idx_Workflow_Status; ALL / NO INDEX; ref / idx_Workflow_Status; range / idx_Workflow_Status_Expiration; ref / idx_Workflow_Status; ref / idx_Workflow_Status |


## Details

### Grid: first page

_Default grid load (no filters)_

```sql
SELECT WorkflowID, DocumentID, DocumentTitle, OwnerUserID, OwnerName, InitiatorUserID, InitiatorName, WorkflowPurposeCode, WorkflowPurposeName, WorkflowStatusCode, WorkflowStatusName, StartDateTime, ExpirationDateTime, CompletionDateTime, CancellationDateTime FROM vw_WorkflowGrid ORDER BY StartDateTime DESC, WorkflowID DESC LIMIT %s
```
Parameters: `[51]`

**EXPLAIN**

| id | select_type | table | partitions | type | possible_keys | key | key_len | ref | rows | filtered | Extra |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | SIMPLE | w |  | index | fk_Workflow_Initiator,fk_Workflow_PurposeType,idx_Workflow_Document,idx_Workflow_Status,idx_Workflow_Status_Expiration,idx_Workflow_Status_StartDate_ID | idx_Workflow_StartDate_ID | 14 |  | 51 | 100.0 |  |
| 1 | SIMPLE | purpose |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowPurposeTypeID | 1 | 100.0 |  |
| 1 | SIMPLE | workflow_status |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowStatusID | 1 | 100.0 |  |
| 1 | SIMPLE | initiator |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.InitiatorUserID | 1 | 100.0 |  |
| 1 | SIMPLE | d |  | eq_ref | PRIMARY,idx_Document_Owner | PRIMARY | 8 | p11_scratch_test.w.DocumentID | 1 | 100.0 |  |
| 1 | SIMPLE | owner_user |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.d.OwnerUserID | 1 | 100.0 |  |


**EXPLAIN ANALYZE**

```
-> Limit: 51 row(s)  (cost=11888 rows=51) (actual time=0.068..0.662 rows=51 loops=1)
    -> Nested loop inner join  (cost=11888 rows=51) (actual time=0.0669..0.656 rows=51 loops=1)
        -> Nested loop inner join  (cost=9511 rows=51) (actual time=0.0639..0.572 rows=51 loops=1)
            -> Nested loop inner join  (cost=7133 rows=51) (actual time=0.0606..0.472 rows=51 loops=1)
                -> Nested loop inner join  (cost=4755 rows=51) (actual time=0.0548..0.379 rows=51 loops=1)
                    -> Nested loop inner join  (cost=2378 rows=51) (actual time=0.0523..0.36 rows=51 loops=1)
                        -> Index scan on w using idx_Workflow_StartDate_ID  (cost=0.158 rows=51) (actual time=0.0442..0.287 rows=51 loops=1)
                        -> Single-row index lookup on purpose using PRIMARY (ReferenceDataID=w.WorkflowPurposeTypeID)  (cost=0.25 rows=1) (actual time=0.0012..0.00123 rows=1 loops=51)
                    -> Single-row index lookup on workflow_status using PRIMARY (ReferenceDataID=w.WorkflowStatusID)  (cost=0.25 rows=1) (actual time=193e-6..216e-6 rows=1 loops=51)
                -> Single-row index lookup on initiator using PRIMARY (UserID=w.InitiatorUserID)  (cost=0.25 rows=1) (actual time=0.00164..0.00166 rows=1 loops=51)
            -> Single-row index lookup on d using PRIMARY (DocumentID=w.DocumentID)  (cost=0.25 rows=1) (actual time=0.00175..0.00177 rows=1 loops=51)
        -> Single-row index lookup on owner_user using PRIMARY (UserID=d.OwnerUserID)  (cost=0.25 rows=1) (actual time=0.00144..0.00146 rows=1 loops=51)

```

### Grid: page at row 5,002 (keyset cursor)

_Scrolling deep into the grid_

```sql
SELECT WorkflowID, DocumentID, DocumentTitle, OwnerUserID, OwnerName, InitiatorUserID, InitiatorName, WorkflowPurposeCode, WorkflowPurposeName, WorkflowStatusCode, WorkflowStatusName, StartDateTime, ExpirationDateTime, CompletionDateTime, CancellationDateTime FROM vw_WorkflowGrid WHERE (StartDateTime < %s OR (StartDateTime = %s AND WorkflowID < %s) OR StartDateTime IS NULL) ORDER BY StartDateTime DESC, WorkflowID DESC LIMIT %s
```
Parameters: `[datetime.datetime(2026, 4, 24, 8, 7), datetime.datetime(2026, 4, 24, 8, 7), 12339, 51]`

**EXPLAIN**

| id | select_type | table | partitions | type | possible_keys | key | key_len | ref | rows | filtered | Extra |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | SIMPLE | w |  | range | PRIMARY,fk_Workflow_Initiator,fk_Workflow_PurposeType,idx_Workflow_Document,idx_Workflow_Status,idx_Workflow_Status_Expiration,idx_Workflow_StartDate_ID,idx_Workflow_Status_StartDate_ID | idx_Workflow_StartDate_ID | 14 |  | 5004 | 100.0 | Using index condition |
| 1 | SIMPLE | purpose |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowPurposeTypeID | 1 | 100.0 |  |
| 1 | SIMPLE | workflow_status |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowStatusID | 1 | 100.0 |  |
| 1 | SIMPLE | initiator |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.InitiatorUserID | 1 | 100.0 |  |
| 1 | SIMPLE | d |  | eq_ref | PRIMARY,idx_Document_Owner | PRIMARY | 8 | p11_scratch_test.w.DocumentID | 1 | 100.0 |  |
| 1 | SIMPLE | owner_user |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.d.OwnerUserID | 1 | 100.0 |  |


**EXPLAIN ANALYZE**

```
-> Limit: 51 row(s)  (cost=9730 rows=51) (actual time=0.416..0.801 rows=51 loops=1)
    -> Nested loop inner join  (cost=9730 rows=5004) (actual time=0.416..0.795 rows=51 loops=1)
        -> Nested loop inner join  (cost=7979 rows=5004) (actual time=0.412..0.712 rows=51 loops=1)
            -> Nested loop inner join  (cost=6227 rows=5004) (actual time=0.408..0.604 rows=51 loops=1)
                -> Nested loop inner join  (cost=4476 rows=5004) (actual time=0.402..0.516 rows=51 loops=1)
                    -> Nested loop inner join  (cost=2725 rows=5004) (actual time=0.398..0.469 rows=51 loops=1)
                        -> Index range scan on w using idx_Workflow_StartDate_ID over (StartDateTime = '2026-04-24 08:07:00' AND 12339 < WorkflowID) OR ('2026-04-24 08:07:00' < StartDateTime <= NULL), with index condition: ((w.StartDateTime < TIMESTAMP'2026-04-24 08:07:00') or ((w.StartDateTime = TIMESTAMP'2026-04-24 08:07:00') and (w.WorkflowID < 12339)) or (w.StartDateTime is null))  (cost=973 rows=5004) (actual time=0.386..0.403 rows=51 loops=1)
                        -> Single-row index lookup on purpose using PRIMARY (ReferenceDataID=w.WorkflowPurposeTypeID)  (cost=0.25 rows=1) (actual time=0.00105..0.00108 rows=1 loops=51)
                    -> Single-row index lookup on workflow_status using PRIMARY (ReferenceDataID=w.WorkflowStatusID)  (cost=0.25 rows=1) (actual time=731e-6..754e-6 rows=1 loops=51)
                -> Single-row index lookup on initiator using PRIMARY (UserID=w.InitiatorUserID)  (cost=0.25 rows=1) (actual time=0.00155..0.00157 rows=1 loops=51)
            -> Single-row index lookup on d using PRIMARY (DocumentID=w.DocumentID)  (cost=0.25 rows=1) (actual time=0.00189..0.00191 rows=1 loops=51)
        -> Single-row index lookup on owner_user using PRIMARY (UserID=d.OwnerUserID)  (cost=0.25 rows=1) (actual time=0.00142..0.00144 rows=1 loops=51)

```

### Grid: page at row 5,002 (OFFSET, NOT used by the app)

_Comparison only: what OFFSET paging would cost_

```sql
SELECT WorkflowID, DocumentID, DocumentTitle, OwnerUserID, OwnerName, InitiatorUserID, InitiatorName, WorkflowPurposeCode, WorkflowPurposeName, WorkflowStatusCode, WorkflowStatusName, StartDateTime, ExpirationDateTime, CompletionDateTime, CancellationDateTime FROM vw_WorkflowGrid ORDER BY StartDateTime DESC, WorkflowID DESC LIMIT %s OFFSET %s
```
Parameters: `[51, 5002]`

**EXPLAIN**

| id | select_type | table | partitions | type | possible_keys | key | key_len | ref | rows | filtered | Extra |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | SIMPLE | w |  | ALL | fk_Workflow_Initiator,fk_Workflow_PurposeType,idx_Workflow_Document,idx_Workflow_Status,idx_Workflow_Status_Expiration,idx_Workflow_Status_StartDate_ID |  |  |  | 9490 | 100.0 | Using filesort |
| 1 | SIMPLE | purpose |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowPurposeTypeID | 1 | 100.0 |  |
| 1 | SIMPLE | workflow_status |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowStatusID | 1 | 100.0 |  |
| 1 | SIMPLE | initiator |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.InitiatorUserID | 1 | 100.0 |  |
| 1 | SIMPLE | d |  | eq_ref | PRIMARY,idx_Document_Owner | PRIMARY | 8 | p11_scratch_test.w.DocumentID | 1 | 100.0 |  |
| 1 | SIMPLE | owner_user |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.d.OwnerUserID | 1 | 100.0 |  |


**EXPLAIN ANALYZE**

```
-> Limit/Offset: 51/5002 row(s)  (cost=17581 rows=51) (actual time=27.2..27.4 rows=51 loops=1)
    -> Nested loop inner join  (cost=17581 rows=9490) (actual time=7.28..27.2 rows=5053 loops=1)
        -> Nested loop inner join  (cost=14259 rows=9490) (actual time=7.28..23 rows=5053 loops=1)
            -> Nested loop inner join  (cost=10938 rows=9490) (actual time=7.27..17.6 rows=5053 loops=1)
                -> Nested loop inner join  (cost=7616 rows=9490) (actual time=7.26..13.3 rows=5053 loops=1)
                    -> Nested loop inner join  (cost=4295 rows=9490) (actual time=7.26..11.1 rows=5053 loops=1)
                        -> Sort: StartDateTime DESC, WorkflowID DESC  (cost=973 rows=9490) (actual time=7.24..7.82 rows=5053 loops=1)
                            -> Table scan on w  (cost=973 rows=9490) (actual time=0.0341..3.52 rows=10005 loops=1)
                        -> Single-row index lookup on purpose using PRIMARY (ReferenceDataID=w.WorkflowPurposeTypeID)  (cost=0.25 rows=1) (actual time=523e-6..538e-6 rows=1 loops=5053)
                    -> Single-row index lookup on workflow_status using PRIMARY (ReferenceDataID=w.WorkflowStatusID)  (cost=0.25 rows=1) (actual time=310e-6..326e-6 rows=1 loops=5053)
                -> Single-row index lookup on initiator using PRIMARY (UserID=w.InitiatorUserID)  (cost=0.25 rows=1) (actual time=743e-6..758e-6 rows=1 loops=5053)
            -> Single-row index lookup on d using PRIMARY (DocumentID=w.DocumentID)  (cost=0.25 rows=1) (actual time=939e-6..955e-6 rows=1 loops=5053)
        -> Single-row index lookup on owner_user using PRIMARY (UserID=d.OwnerUserID)  (cost=0.25 rows=1) (actual time=714e-6..730e-6 rows=1 loops=5053)

```

### Grid: status = ACTIVE

_Status filter / Active Workflows drill-down_

```sql
SELECT WorkflowID, DocumentID, DocumentTitle, OwnerUserID, OwnerName, InitiatorUserID, InitiatorName, WorkflowPurposeCode, WorkflowPurposeName, WorkflowStatusCode, WorkflowStatusName, StartDateTime, ExpirationDateTime, CompletionDateTime, CancellationDateTime FROM vw_WorkflowGrid WHERE WorkflowStatusCode = %s ORDER BY StartDateTime DESC, WorkflowID DESC LIMIT %s
```
Parameters: `['ACTIVE', 51]`

**EXPLAIN**

| id | select_type | table | partitions | type | possible_keys | key | key_len | ref | rows | filtered | Extra |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | SIMPLE | w |  | ALL | fk_Workflow_Initiator,fk_Workflow_PurposeType,idx_Workflow_Document,idx_Workflow_Status,idx_Workflow_Status_Expiration,idx_Workflow_Status_StartDate_ID |  |  |  | 9490 | 100.0 | Using filesort |
| 1 | SIMPLE | purpose |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowPurposeTypeID | 1 | 100.0 |  |
| 1 | SIMPLE | workflow_status |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowStatusID | 1 | 10.0 | Using where |
| 1 | SIMPLE | initiator |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.InitiatorUserID | 1 | 100.0 |  |
| 1 | SIMPLE | d |  | eq_ref | PRIMARY,idx_Document_Owner | PRIMARY | 8 | p11_scratch_test.w.DocumentID | 1 | 100.0 |  |
| 1 | SIMPLE | owner_user |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.d.OwnerUserID | 1 | 100.0 |  |


**EXPLAIN ANALYZE**

```
-> Limit: 51 row(s)  (cost=8613 rows=51) (actual time=8.37..8.61 rows=51 loops=1)
    -> Nested loop inner join  (cost=8613 rows=949) (actual time=8.37..8.6 rows=51 loops=1)
        -> Nested loop inner join  (cost=8281 rows=949) (actual time=8.37..8.56 rows=51 loops=1)
            -> Nested loop inner join  (cost=7948 rows=949) (actual time=8.36..8.47 rows=51 loops=1)
                -> Nested loop inner join  (cost=7616 rows=949) (actual time=8.35..8.42 rows=51 loops=1)
                    -> Nested loop inner join  (cost=4295 rows=9490) (actual time=8.34..8.39 rows=51 loops=1)
                        -> Sort: StartDateTime DESC, WorkflowID DESC  (cost=973 rows=9490) (actual time=8.32..8.32 rows=51 loops=1)
                            -> Table scan on w  (cost=973 rows=9490) (actual time=0.027..3.91 rows=10005 loops=1)
                        -> Single-row index lookup on purpose using PRIMARY (ReferenceDataID=w.WorkflowPurposeTypeID)  (cost=0.25 rows=1) (actual time=0.0011..0.00112 rows=1 loops=51)
                    -> Filter: (workflow_status.`Code` = 'ACTIVE')  (cost=0.25 rows=0.1) (actual time=408e-6..460e-6 rows=1 loops=51)
                        -> Single-row index lookup on workflow_status using PRIMARY (ReferenceDataID=w.WorkflowStatusID)  (cost=0.25 rows=1) (actual time=154e-6..170e-6 rows=1 loops=51)
                -> Single-row index lookup on initiator using PRIMARY (UserID=w.InitiatorUserID)  (cost=0.25 rows=1) (actual time=989e-6..0.001 rows=1 loops=51)
            -> Single-row index lookup on d using PRIMARY (DocumentID=w.DocumentID)  (cost=0.25 rows=1) (actual time=0.00148..0.0015 rows=1 loops=51)
        -> Single-row index lookup on owner_user using PRIMARY (UserID=d.OwnerUserID)  (cost=0.25 rows=1) (actual time=772e-6..789e-6 rows=1 loops=51)

```

### Grid: status = COMPLETED

_Status filter (large result set)_

```sql
SELECT WorkflowID, DocumentID, DocumentTitle, OwnerUserID, OwnerName, InitiatorUserID, InitiatorName, WorkflowPurposeCode, WorkflowPurposeName, WorkflowStatusCode, WorkflowStatusName, StartDateTime, ExpirationDateTime, CompletionDateTime, CancellationDateTime FROM vw_WorkflowGrid WHERE WorkflowStatusCode = %s ORDER BY StartDateTime DESC, WorkflowID DESC LIMIT %s
```
Parameters: `['COMPLETED', 51]`

**EXPLAIN**

| id | select_type | table | partitions | type | possible_keys | key | key_len | ref | rows | filtered | Extra |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | SIMPLE | w |  | ALL | fk_Workflow_Initiator,fk_Workflow_PurposeType,idx_Workflow_Document,idx_Workflow_Status,idx_Workflow_Status_Expiration,idx_Workflow_Status_StartDate_ID |  |  |  | 9490 | 100.0 | Using filesort |
| 1 | SIMPLE | purpose |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowPurposeTypeID | 1 | 100.0 |  |
| 1 | SIMPLE | workflow_status |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowStatusID | 1 | 10.0 | Using where |
| 1 | SIMPLE | initiator |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.InitiatorUserID | 1 | 100.0 |  |
| 1 | SIMPLE | d |  | eq_ref | PRIMARY,idx_Document_Owner | PRIMARY | 8 | p11_scratch_test.w.DocumentID | 1 | 100.0 |  |
| 1 | SIMPLE | owner_user |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.d.OwnerUserID | 1 | 100.0 |  |


**EXPLAIN ANALYZE**

```
-> Limit: 51 row(s)  (cost=8613 rows=51) (actual time=9.51..9.89 rows=51 loops=1)
    -> Nested loop inner join  (cost=8613 rows=949) (actual time=9.5..9.88 rows=51 loops=1)
        -> Nested loop inner join  (cost=8281 rows=949) (actual time=9.5..9.81 rows=51 loops=1)
            -> Nested loop inner join  (cost=7948 rows=949) (actual time=9.49..9.69 rows=51 loops=1)
                -> Nested loop inner join  (cost=7616 rows=949) (actual time=9.48..9.61 rows=51 loops=1)
                    -> Nested loop inner join  (cost=4295 rows=9490) (actual time=8.58..9.28 rows=662 loops=1)
                        -> Sort: StartDateTime DESC, WorkflowID DESC  (cost=973 rows=9490) (actual time=8.56..8.65 rows=662 loops=1)
                            -> Table scan on w  (cost=973 rows=9490) (actual time=0.0393..4.18 rows=10005 loops=1)
                        -> Single-row index lookup on purpose using PRIMARY (ReferenceDataID=w.WorkflowPurposeTypeID)  (cost=0.25 rows=1) (actual time=797e-6..819e-6 rows=1 loops=662)
                    -> Filter: (workflow_status.`Code` = 'COMPLETED')  (cost=0.25 rows=0.1) (actual time=378e-6..383e-6 rows=0.077 loops=662)
                        -> Single-row index lookup on workflow_status using PRIMARY (ReferenceDataID=w.WorkflowStatusID)  (cost=0.25 rows=1) (actual time=160e-6..186e-6 rows=1 loops=662)
                -> Single-row index lookup on initiator using PRIMARY (UserID=w.InitiatorUserID)  (cost=0.25 rows=1) (actual time=0.0014..0.00142 rows=1 loops=51)
            -> Single-row index lookup on d using PRIMARY (DocumentID=w.DocumentID)  (cost=0.25 rows=1) (actual time=0.00222..0.00224 rows=1 loops=51)
        -> Single-row index lookup on owner_user using PRIMARY (UserID=d.OwnerUserID)  (cost=0.25 rows=1) (actual time=0.00118..0.0012 rows=1 loops=51)

```

### Grid: ownerId = 114

_Owner filter (busiest owner)_

```sql
SELECT WorkflowID, DocumentID, DocumentTitle, OwnerUserID, OwnerName, InitiatorUserID, InitiatorName, WorkflowPurposeCode, WorkflowPurposeName, WorkflowStatusCode, WorkflowStatusName, StartDateTime, ExpirationDateTime, CompletionDateTime, CancellationDateTime FROM vw_WorkflowGrid WHERE OwnerUserID = %s ORDER BY StartDateTime DESC, WorkflowID DESC LIMIT %s
```
Parameters: `[114, 51]`

**EXPLAIN**

| id | select_type | table | partitions | type | possible_keys | key | key_len | ref | rows | filtered | Extra |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | SIMPLE | owner_user |  | const | PRIMARY | PRIMARY | 8 | const | 1 | 100.0 | Using temporary; Using filesort |
| 1 | SIMPLE | d |  | ref | PRIMARY,idx_Document_Owner | idx_Document_Owner | 8 | const | 709 | 100.0 |  |
| 1 | SIMPLE | w |  | ref | fk_Workflow_Initiator,fk_Workflow_PurposeType,idx_Workflow_Document,idx_Workflow_Status,idx_Workflow_Status_Expiration,idx_Workflow_Status_StartDate_ID | idx_Workflow_Document | 8 | p11_scratch_test.d.DocumentID | 1 | 100.0 |  |
| 1 | SIMPLE | purpose |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowPurposeTypeID | 1 | 100.0 |  |
| 1 | SIMPLE | workflow_status |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowStatusID | 1 | 100.0 |  |
| 1 | SIMPLE | initiator |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.InitiatorUserID | 1 | 100.0 |  |


**EXPLAIN ANALYZE**

```
-> Limit: 51 row(s)  (actual time=4.22..4.23 rows=51 loops=1)
    -> Sort: vw_WorkflowGrid.StartDateTime DESC, vw_WorkflowGrid.WorkflowID DESC, limit input to 51 row(s) per chunk  (actual time=4.22..4.22 rows=51 loops=1)
        -> Stream results  (cost=1136 rows=709) (actual time=0.0778..4 rows=709 loops=1)
            -> Nested loop inner join  (cost=1136 rows=709) (actual time=0.0734..3.22 rows=709 loops=1)
                -> Nested loop inner join  (cost=888 rows=709) (actual time=0.0707..3.07 rows=709 loops=1)
                    -> Nested loop inner join  (cost=640 rows=709) (actual time=0.0692..2.72 rows=709 loops=1)
                        -> Nested loop inner join  (cost=392 rows=709) (actual time=0.0661..2.28 rows=709 loops=1)
                            -> Index lookup on d using idx_Document_Owner (OwnerUserID=114)  (cost=144 rows=709) (actual time=0.0611..0.606 rows=709 loops=1)
                            -> Index lookup on w using idx_Workflow_Document (DocumentID=d.DocumentID)  (cost=0.25 rows=1) (actual time=0.00189..0.00226 rows=1 loops=709)
                        -> Single-row index lookup on purpose using PRIMARY (ReferenceDataID=w.WorkflowPurposeTypeID)  (cost=0.25 rows=1) (actual time=506e-6..521e-6 rows=1 loops=709)
                    -> Single-row index lookup on workflow_status using PRIMARY (ReferenceDataID=w.WorkflowStatusID)  (cost=0.25 rows=1) (actual time=362e-6..377e-6 rows=1 loops=709)
                -> Single-row index lookup on initiator using PRIMARY (UserID=w.InitiatorUserID)  (cost=0.25 rows=1) (actual time=82.5e-6..99e-6 rows=1 loops=709)

```

### Grid: title contains 'Contract'

_Free-text title search_

```sql
SELECT WorkflowID, DocumentID, DocumentTitle, OwnerUserID, OwnerName, InitiatorUserID, InitiatorName, WorkflowPurposeCode, WorkflowPurposeName, WorkflowStatusCode, WorkflowStatusName, StartDateTime, ExpirationDateTime, CompletionDateTime, CancellationDateTime FROM vw_WorkflowGrid WHERE DocumentTitle LIKE %s ESCAPE '\\' ORDER BY StartDateTime DESC, WorkflowID DESC LIMIT %s
```
Parameters: `['%Contract%', 51]`

**EXPLAIN**

| id | select_type | table | partitions | type | possible_keys | key | key_len | ref | rows | filtered | Extra |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | SIMPLE | d |  | ALL | PRIMARY,idx_Document_Owner |  |  |  | 9757 | 11.11 | Using where; Using temporary; Using filesort |
| 1 | SIMPLE | owner_user |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.d.OwnerUserID | 1 | 100.0 |  |
| 1 | SIMPLE | w |  | ref | fk_Workflow_Initiator,fk_Workflow_PurposeType,idx_Workflow_Document,idx_Workflow_Status,idx_Workflow_Status_Expiration,idx_Workflow_Status_StartDate_ID | idx_Workflow_Document | 8 | p11_scratch_test.d.DocumentID | 1 | 100.0 |  |
| 1 | SIMPLE | purpose |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowPurposeTypeID | 1 | 100.0 |  |
| 1 | SIMPLE | workflow_status |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowStatusID | 1 | 100.0 |  |
| 1 | SIMPLE | initiator |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.InitiatorUserID | 1 | 100.0 |  |


**EXPLAIN ANALYZE**

```
-> Limit: 51 row(s)  (actual time=12.2..12.2 rows=51 loops=1)
    -> Sort: vw_WorkflowGrid.StartDateTime DESC, vw_WorkflowGrid.WorkflowID DESC, limit input to 51 row(s) per chunk  (actual time=12.2..12.2 rows=51 loops=1)
        -> Stream results  (cost=2897 rows=1084) (actual time=0.0679..11.9 rows=829 loops=1)
            -> Nested loop inner join  (cost=2897 rows=1084) (actual time=0.0623..10.9 rows=829 loops=1)
                -> Nested loop inner join  (cost=2518 rows=1084) (actual time=0.0599..9.94 rows=829 loops=1)
                    -> Nested loop inner join  (cost=2138 rows=1084) (actual time=0.058..9.05 rows=829 loops=1)
                        -> Nested loop inner join  (cost=1759 rows=1084) (actual time=0.0547..8.5 rows=829 loops=1)
                            -> Nested loop inner join  (cost=1379 rows=1084) (actual time=0.0449..6.19 rows=829 loops=1)
                                -> Filter: (d.Title like '%Contract%' escape '\\')  (cost=1000 rows=1084) (actual time=0.0354..5.33 rows=829 loops=1)
                                    -> Table scan on d  (cost=1000 rows=9757) (actual time=0.0278..2.35 rows=10004 loops=1)
                                -> Single-row index lookup on owner_user using PRIMARY (UserID=d.OwnerUserID)  (cost=0.25 rows=1) (actual time=905e-6..922e-6 rows=1 loops=829)
                            -> Index lookup on w using idx_Workflow_Document (DocumentID=d.DocumentID)  (cost=0.25 rows=1) (actual time=0.00227..0.00267 rows=1 loops=829)
                        -> Single-row index lookup on purpose using PRIMARY (ReferenceDataID=w.WorkflowPurposeTypeID)  (cost=0.25 rows=1) (actual time=535e-6..551e-6 rows=1 loops=829)
                    -> Single-row index lookup on workflow_status using PRIMARY (ReferenceDataID=w.WorkflowStatusID)  (cost=0.25 rows=1) (actual time=929e-6..946e-6 rows=1 loops=829)
                -> Single-row index lookup on initiator using PRIMARY (UserID=w.InitiatorUserID)  (cost=0.25 rows=1) (actual time=884e-6..901e-6 rows=1 loops=829)

```

### Drill-down: Completed Today

_Dashboard tile drill-down_

```sql
SELECT WorkflowID, DocumentID, DocumentTitle, OwnerUserID, OwnerName, InitiatorUserID, InitiatorName, WorkflowPurposeCode, WorkflowPurposeName, WorkflowStatusCode, WorkflowStatusName, StartDateTime, ExpirationDateTime, CompletionDateTime, CancellationDateTime FROM vw_WorkflowGrid WHERE WorkflowStatusCode = %s AND (CompletionDateTime >= CURRENT_DATE AND CompletionDateTime < CURRENT_DATE + INTERVAL 1 DAY) ORDER BY StartDateTime DESC, WorkflowID DESC LIMIT %s
```
Parameters: `['COMPLETED', 51]`

**EXPLAIN**

| id | select_type | table | partitions | type | possible_keys | key | key_len | ref | rows | filtered | Extra |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | SIMPLE | w |  | ALL | fk_Workflow_Initiator,fk_Workflow_PurposeType,idx_Workflow_Document,idx_Workflow_Status,idx_Workflow_Status_Expiration,idx_Workflow_Status_StartDate_ID |  |  |  | 9490 | 11.11 | Using where; Using filesort |
| 1 | SIMPLE | purpose |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowPurposeTypeID | 1 | 100.0 |  |
| 1 | SIMPLE | workflow_status |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowStatusID | 1 | 10.0 | Using where |
| 1 | SIMPLE | initiator |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.InitiatorUserID | 1 | 100.0 |  |
| 1 | SIMPLE | d |  | eq_ref | PRIMARY,idx_Document_Owner | PRIMARY | 8 | p11_scratch_test.w.DocumentID | 1 | 100.0 |  |
| 1 | SIMPLE | owner_user |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.d.OwnerUserID | 1 | 100.0 |  |


**EXPLAIN ANALYZE**

```
-> Limit: 51 row(s)  (cost=2919 rows=51) (actual time=3.96..3.96 rows=0 loops=1)
    -> Nested loop inner join  (cost=2919 rows=949) (actual time=3.96..3.96 rows=0 loops=1)
        -> Nested loop inner join  (cost=2797 rows=949) (actual time=3.96..3.96 rows=0 loops=1)
            -> Nested loop inner join  (cost=2676 rows=949) (actual time=3.96..3.96 rows=0 loops=1)
                -> Nested loop inner join  (cost=2555 rows=949) (actual time=3.96..3.96 rows=0 loops=1)
                    -> Nested loop inner join  (cost=1342 rows=9490) (actual time=3.96..3.96 rows=0 loops=1)
                        -> Sort: StartDateTime DESC, WorkflowID DESC  (cost=130 rows=9490) (actual time=3.96..3.96 rows=0 loops=1)
                            -> Filter: ((w.CompletionDateTime >= <cache>(curdate())) and (w.CompletionDateTime < <cache>((curdate() + interval 1 day))))  (cost=130 rows=9490) (actual time=3.96..3.96 rows=0 loops=1)
                                -> Table scan on w  (cost=130 rows=9490) (actual time=0.0282..3.41 rows=10005 loops=1)
                        -> Single-row index lookup on purpose using PRIMARY (ReferenceDataID=w.WorkflowPurposeTypeID)  (cost=0.25 rows=1) (never executed)
                    -> Filter: (workflow_status.`Code` = 'COMPLETED')  (cost=0.25 rows=0.1) (never executed)
                        -> Single-row index lookup on workflow_status using PRIMARY (ReferenceDataID=w.WorkflowStatusID)  (cost=0.25 rows=1) (never executed)
                -> Single-row index lookup on initiator using PRIMARY (UserID=w.InitiatorUserID)  (cost=0.251 rows=1) (never executed)
            -> Single-row index lookup on d using PRIMARY (DocumentID=w.DocumentID)  (cost=0.251 rows=1) (never executed)
        -> Single-row index lookup on owner_user using PRIMARY (UserID=d.OwnerUserID)  (cost=0.251 rows=1) (never executed)

```

### Drill-down: Overdue Active

_Dashboard tile drill-down_

```sql
SELECT WorkflowID, DocumentID, DocumentTitle, OwnerUserID, OwnerName, InitiatorUserID, InitiatorName, WorkflowPurposeCode, WorkflowPurposeName, WorkflowStatusCode, WorkflowStatusName, StartDateTime, ExpirationDateTime, CompletionDateTime, CancellationDateTime FROM vw_WorkflowGrid WHERE WorkflowStatusCode = %s AND (ExpirationDateTime < CURRENT_TIMESTAMP) ORDER BY StartDateTime DESC, WorkflowID DESC LIMIT %s
```
Parameters: `['ACTIVE', 51]`

**EXPLAIN**

| id | select_type | table | partitions | type | possible_keys | key | key_len | ref | rows | filtered | Extra |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | SIMPLE | w |  | ALL | fk_Workflow_Initiator,fk_Workflow_PurposeType,idx_Workflow_Document,idx_Workflow_Status,idx_Workflow_Status_Expiration,idx_Workflow_Status_StartDate_ID |  |  |  | 9490 | 33.33 | Using where; Using filesort |
| 1 | SIMPLE | purpose |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowPurposeTypeID | 1 | 100.0 |  |
| 1 | SIMPLE | workflow_status |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowStatusID | 1 | 10.0 | Using where |
| 1 | SIMPLE | initiator |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.InitiatorUserID | 1 | 100.0 |  |
| 1 | SIMPLE | d |  | eq_ref | PRIMARY,idx_Document_Owner | PRIMARY | 8 | p11_scratch_test.w.DocumentID | 1 | 100.0 |  |
| 1 | SIMPLE | owner_user |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.d.OwnerUserID | 1 | 100.0 |  |


**EXPLAIN ANALYZE**

```
-> Limit: 51 row(s)  (cost=4342 rows=51) (actual time=12.5..13.1 rows=51 loops=1)
    -> Nested loop inner join  (cost=4342 rows=949) (actual time=12.5..13.1 rows=51 loops=1)
        -> Nested loop inner join  (cost=4168 rows=949) (actual time=12.4..12.9 rows=51 loops=1)
            -> Nested loop inner join  (cost=3994 rows=949) (actual time=12.4..12.7 rows=51 loops=1)
                -> Nested loop inner join  (cost=3820 rows=949) (actual time=12.4..12.5 rows=51 loops=1)
                    -> Nested loop inner join  (cost=2080 rows=9490) (actual time=12.4..12.5 rows=51 loops=1)
                        -> Sort: StartDateTime DESC, WorkflowID DESC  (cost=341 rows=9490) (actual time=12.4..12.4 rows=51 loops=1)
                            -> Filter: (w.ExpirationDateTime < <cache>(now()))  (cost=341 rows=9490) (actual time=0.0425..6.42 rows=9553 loops=1)
                                -> Table scan on w  (cost=341 rows=9490) (actual time=0.0366..5.52 rows=10005 loops=1)
                        -> Single-row index lookup on purpose using PRIMARY (ReferenceDataID=w.WorkflowPurposeTypeID)  (cost=0.25 rows=1) (actual time=0.0017..0.00174 rows=1 loops=51)
                    -> Filter: (workflow_status.`Code` = 'ACTIVE')  (cost=0.25 rows=0.1) (actual time=741e-6..865e-6 rows=1 loops=51)
                        -> Single-row index lookup on workflow_status using PRIMARY (ReferenceDataID=w.WorkflowStatusID)  (cost=0.25 rows=1) (actual time=258e-6..295e-6 rows=1 loops=51)
                -> Single-row index lookup on initiator using PRIMARY (UserID=w.InitiatorUserID)  (cost=0.25 rows=1) (actual time=0.00245..0.00249 rows=1 loops=51)
            -> Single-row index lookup on d using PRIMARY (DocumentID=w.DocumentID)  (cost=0.25 rows=1) (actual time=0.00486..0.0049 rows=1 loops=51)
        -> Single-row index lookup on owner_user using PRIMARY (UserID=d.OwnerUserID)  (cost=0.25 rows=1) (actual time=0.00253..0.00257 rows=1 loops=51)

```

### Count: all workflows

_Grid total (run once per filter change)_

```sql
SELECT COUNT(*) AS Total FROM vw_WorkflowGrid
```
Parameters: `[]`

**EXPLAIN**

| id | select_type | table | partitions | type | possible_keys | key | key_len | ref | rows | filtered | Extra |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | SIMPLE | w |  | ALL | fk_Workflow_Initiator,fk_Workflow_PurposeType,idx_Workflow_Document,idx_Workflow_Status,idx_Workflow_Status_Expiration,idx_Workflow_Status_StartDate_ID |  |  |  | 9490 | 100.0 |  |
| 1 | SIMPLE | purpose |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowPurposeTypeID | 1 | 100.0 | Using index |
| 1 | SIMPLE | workflow_status |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowStatusID | 1 | 100.0 | Using index |
| 1 | SIMPLE | initiator |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.InitiatorUserID | 1 | 100.0 | Using index |
| 1 | SIMPLE | d |  | eq_ref | PRIMARY,idx_Document_Owner | PRIMARY | 8 | p11_scratch_test.w.DocumentID | 1 | 100.0 |  |
| 1 | SIMPLE | owner_user |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.d.OwnerUserID | 1 | 100.0 | Using index |


**EXPLAIN ANALYZE**

```
-> Aggregate: count(0)  (cost=18530 rows=1) (actual time=43.5..43.5 rows=1 loops=1)
    -> Nested loop inner join  (cost=17581 rows=9490) (actual time=0.27..42.9 rows=10005 loops=1)
        -> Nested loop inner join  (cost=14259 rows=9490) (actual time=0.267..33.5 rows=10005 loops=1)
            -> Nested loop inner join  (cost=10938 rows=9490) (actual time=0.264..24.5 rows=10005 loops=1)
                -> Nested loop inner join  (cost=7616 rows=9490) (actual time=0.26..14.6 rows=10005 loops=1)
                    -> Nested loop inner join  (cost=4295 rows=9490) (actual time=0.258..9.5 rows=10005 loops=1)
                        -> Table scan on w  (cost=973 rows=9490) (actual time=0.249..2.96 rows=10005 loops=1)
                        -> Single-row covering index lookup on purpose using PRIMARY (ReferenceDataID=w.WorkflowPurposeTypeID)  (cost=0.25 rows=1) (actual time=496e-6..515e-6 rows=1 loops=10005)
                    -> Single-row covering index lookup on workflow_status using PRIMARY (ReferenceDataID=w.WorkflowStatusID)  (cost=0.25 rows=1) (actual time=378e-6..397e-6 rows=1 loops=10005)
                -> Single-row covering index lookup on initiator using PRIMARY (UserID=w.InitiatorUserID)  (cost=0.25 rows=1) (actual time=845e-6..864e-6 rows=1 loops=10005)
            -> Single-row index lookup on d using PRIMARY (DocumentID=w.DocumentID)  (cost=0.25 rows=1) (actual time=758e-6..777e-6 rows=1 loops=10005)
        -> Single-row covering index lookup on owner_user using PRIMARY (UserID=d.OwnerUserID)  (cost=0.25 rows=1) (actual time=776e-6..796e-6 rows=1 loops=10005)

```

### Count: status = ACTIVE

_Grid total with a filter_

```sql
SELECT COUNT(*) AS Total FROM vw_WorkflowGrid WHERE WorkflowStatusCode = %s
```
Parameters: `['ACTIVE']`

**EXPLAIN**

| id | select_type | table | partitions | type | possible_keys | key | key_len | ref | rows | filtered | Extra |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | SIMPLE | w |  | ALL | fk_Workflow_Initiator,fk_Workflow_PurposeType,idx_Workflow_Document,idx_Workflow_Status,idx_Workflow_Status_Expiration,idx_Workflow_Status_StartDate_ID |  |  |  | 9490 | 100.0 |  |
| 1 | SIMPLE | purpose |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowPurposeTypeID | 1 | 100.0 | Using index |
| 1 | SIMPLE | workflow_status |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowStatusID | 1 | 10.0 | Using where |
| 1 | SIMPLE | initiator |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.InitiatorUserID | 1 | 100.0 | Using index |
| 1 | SIMPLE | d |  | eq_ref | PRIMARY,idx_Document_Owner | PRIMARY | 8 | p11_scratch_test.w.DocumentID | 1 | 100.0 |  |
| 1 | SIMPLE | owner_user |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.d.OwnerUserID | 1 | 100.0 | Using index |


**EXPLAIN ANALYZE**

```
-> Aggregate: count(0)  (cost=8708 rows=1) (actual time=15.8..15.8 rows=1 loops=1)
    -> Nested loop inner join  (cost=8613 rows=949) (actual time=0.153..15.8 rows=602 loops=1)
        -> Nested loop inner join  (cost=8281 rows=949) (actual time=0.152..15.2 rows=602 loops=1)
            -> Nested loop inner join  (cost=7948 rows=949) (actual time=0.151..14.6 rows=602 loops=1)
                -> Nested loop inner join  (cost=7616 rows=949) (actual time=0.148..14.1 rows=602 loops=1)
                    -> Nested loop inner join  (cost=4295 rows=9490) (actual time=0.144..8.16 rows=10005 loops=1)
                        -> Table scan on w  (cost=973 rows=9490) (actual time=0.139..2.55 rows=10005 loops=1)
                        -> Single-row covering index lookup on purpose using PRIMARY (ReferenceDataID=w.WorkflowPurposeTypeID)  (cost=0.25 rows=1) (actual time=432e-6..448e-6 rows=1 loops=10005)
                    -> Filter: (workflow_status.`Code` = 'ACTIVE')  (cost=0.25 rows=0.1) (actual time=522e-6..525e-6 rows=0.0602 loops=10005)
                        -> Single-row index lookup on workflow_status using PRIMARY (ReferenceDataID=w.WorkflowStatusID)  (cost=0.25 rows=1) (actual time=375e-6..393e-6 rows=1 loops=10005)
                -> Single-row covering index lookup on initiator using PRIMARY (UserID=w.InitiatorUserID)  (cost=0.25 rows=1) (actual time=748e-6..764e-6 rows=1 loops=602)
            -> Single-row index lookup on d using PRIMARY (DocumentID=w.DocumentID)  (cost=0.25 rows=1) (actual time=859e-6..875e-6 rows=1 loops=602)
        -> Single-row covering index lookup on owner_user using PRIMARY (UserID=d.OwnerUserID)  (cost=0.25 rows=1) (actual time=728e-6..745e-6 rows=1 loops=602)

```

### Dashboard: daily metrics

_All dashboard tiles in one query_

```sql
SELECT * FROM vw_WorkflowDashboardMetrics
```
Parameters: `[]`

**EXPLAIN**

| id | select_type | table | partitions | type | possible_keys | key | key_len | ref | rows | filtered | Extra |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | PRIMARY | <derived2> |  | ALL |  |  |  |  | 6 | 100.0 |  |
| 2 | DERIVED | status_rd |  | const | PRIMARY,uq_ReferenceData_Domain_Code | uq_ReferenceData_Domain_Code | 404 | const,const | 1 | 100.0 | Using index |
| 2 | DERIVED | w |  | ref | idx_Workflow_Status,idx_Workflow_Status_Expiration,idx_Workflow_Status_StartDate_ID | idx_Workflow_Status | 8 | const | 602 | 100.0 | Using index |
| 3 | UNION | w |  | range | idx_Workflow_StartDate_ID,idx_Workflow_Status_StartDate_ID | idx_Workflow_StartDate_ID | 6 |  | 1 | 100.0 | Using where; Using index |
| 4 | UNION | status_rd |  | const | PRIMARY,uq_ReferenceData_Domain_Code | uq_ReferenceData_Domain_Code | 404 | const,const | 1 | 100.0 | Using index |
| 4 | UNION | w |  | ref | idx_Workflow_Status,idx_Workflow_Status_Expiration,idx_Workflow_Status_StartDate_ID | idx_Workflow_Status | 8 | const | 4745 | 11.11 | Using where |
| 5 | UNION | status_rd |  | const | PRIMARY,uq_ReferenceData_Domain_Code | uq_ReferenceData_Domain_Code | 404 | const,const | 1 | 100.0 | Using index |
| 5 | UNION | w |  | range | idx_Workflow_Status,idx_Workflow_Status_Expiration,idx_Workflow_Status_StartDate_ID | idx_Workflow_Status_Expiration | 14 |  | 150 | 100.0 | Using where; Using index |
| 6 | UNION | status_rd |  | const | PRIMARY,uq_ReferenceData_Domain_Code | uq_ReferenceData_Domain_Code | 404 | const,const | 1 | 100.0 | Using index |
| 6 | UNION | w |  | ref | idx_Workflow_Status,idx_Workflow_Status_Expiration,idx_Workflow_Status_StartDate_ID | idx_Workflow_Status | 8 | const | 4745 | 100.0 | Using index |
| 7 | UNION | status_rd |  | const | PRIMARY,uq_ReferenceData_Domain_Code | uq_ReferenceData_Domain_Code | 404 | const,const | 1 | 100.0 | Using index |
| 7 | UNION | w |  | ref | idx_Workflow_Status,idx_Workflow_Status_Expiration,idx_Workflow_Status_StartDate_ID | idx_Workflow_Status | 8 | const | 889 | 100.0 | Using index |


**EXPLAIN ANALYZE**

```
-> Table scan on vw_WorkflowDashboardMetrics  (cost=1476..1478 rows=6) (actual time=8.04..8.04 rows=6 loops=1)
    -> Union all materialize  (cost=1476..1476 rows=6) (actual time=8.04..8.04 rows=6 loops=1)
        -> Aggregate: count(0)  (cost=121 rows=1) (actual time=0.19..0.19 rows=1 loops=1)
            -> Covering index lookup on w using idx_Workflow_Status (WorkflowStatusID='13')  (cost=60.7 rows=602) (actual time=0.0212..0.163 rows=602 loops=1)
        -> Aggregate: count(0)  (cost=0.56 rows=1) (actual time=0.00987..0.00998 rows=1 loops=1)
            -> Filter: ((w.StartDateTime >= <cache>(curdate())) and (w.StartDateTime < <cache>((curdate() + interval 1 day))))  (cost=0.46 rows=1) (actual time=0.00861..0.00861 rows=0 loops=1)
                -> Covering index range scan on w using idx_Workflow_StartDate_ID over ('2026-12-08 00:00:00' < StartDateTime <= '2026-12-07 00:00:00')  (cost=0.46 rows=1) (actual time=0.00776..0.00776 rows=0 loops=1)
        -> Aggregate: count(0)  (cost=178 rows=1) (actual time=6.13..6.13 rows=1 loops=1)
            -> Filter: ((w.CompletionDateTime >= <cache>(curdate())) and (w.CompletionDateTime < <cache>((curdate() + interval 1 day))))  (cost=125 rows=527) (actual time=6.13..6.13 rows=0 loops=1)
                -> Index lookup on w using idx_Workflow_Status (WorkflowStatusID='14')  (cost=125 rows=4745) (actual time=0.553..5.77 rows=7195 loops=1)
        -> Aggregate: count(0)  (cost=45.4 rows=1) (actual time=0.0644..0.0644 rows=1 loops=1)
            -> Filter: ((w.WorkflowStatusID = '13') and (w.ExpirationDateTime is not null) and (w.ExpirationDateTime < <cache>(now())))  (cost=30.4 rows=150) (actual time=0.0134..0.058 rows=150 loops=1)
                -> Covering index range scan on w using idx_Workflow_Status_Expiration over (WorkflowStatusID = 13 AND NULL < ExpirationDateTime < '2026-12-07 01:15:28')  (cost=30.4 rows=150) (actual time=0.0109..0.0418 rows=150 loops=1)
        -> Aggregate: count(0)  (cost=952 rows=1) (actual time=1.47..1.47 rows=1 loops=1)
            -> Covering index lookup on w using idx_Workflow_Status (WorkflowStatusID='14')  (cost=477 rows=4745) (actual time=0.0411..1.12 rows=7195 loops=1)
        -> Aggregate: count(0)  (cost=178 rows=1) (actual time=0.148..0.148 rows=1 loops=1)
            -> Covering index lookup on w using idx_Workflow_Status (WorkflowStatusID='15')  (cost=89.6 rows=889) (actual time=0.0147..0.121 rows=889 loops=1)

```
