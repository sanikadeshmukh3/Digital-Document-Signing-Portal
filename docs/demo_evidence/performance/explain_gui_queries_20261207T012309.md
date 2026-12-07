# Phase 7: GUI query performance evidence

- Generated: 2026-12-07 01:23:09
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
| Grid: first page | 2.06 | 51 | index / idx_Workflow_StartDate_ID | 51 |
| Grid: page at row 5,002 (keyset cursor) | 1.90 | 51 | range / idx_Workflow_StartDate_ID | 5,004 |
| Grid: page at row 5,002 (OFFSET, NOT used by the app) | 28.32 | 51 | ALL / NO INDEX | 9,490 |
| Grid: status = ACTIVE | 2.15 | 51 | ref / idx_Workflow_Status_StartDate_ID | 602 |
| Grid: status = COMPLETED | 3.18 | 51 | ref / idx_Workflow_Status_StartDate_ID | 4,745 |
| Grid: ownerId = 114 | 9.80 | 51 | ref / idx_Workflow_Document | 1 |
| Grid: title contains 'Contract' | 13.51 | 51 | ref / idx_Workflow_Document | 1 |
| Drill-down: Completed Today | 0.82 | 0 | range / idx_Workflow_Status_Completion | 1 |
| Drill-down: Overdue Active | 2.67 | 51 | range / idx_Workflow_Status_Expiration | 150 |
| Count: all workflows | 34.80 | 1 | ALL / NO INDEX | 9,490 |
| Count: status = ACTIVE | 3.46 | 1 | ref / idx_Workflow_Status | 602 |
| Dashboard: daily metrics | 1.91 | 6 | ref / idx_Workflow_Status; range / idx_Workflow_StartDate_ID; range / idx_Workflow_Status_Completion; range / idx_Workflow_Status_Expiration; ref / idx_Workflow_Status; ref / idx_Workflow_Status | 6,388 |


## With vs. without the grid indexes

Indexes made INVISIBLE for the second column: `idx_Workflow_StartDate_ID`, `idx_Workflow_Status_StartDate_ID`, `idx_Workflow_Status_Completion`. They were made visible again afterwards.

| Query | With indexes (ms) | Without (ms) | Speed-up | Est. Workflow rows with | Est. Workflow rows without | Access without |
|---|---|---|---|---|---|---|
| Grid: first page | 2.06 | 10.53 | 5.1x | 51 | 9,490 | ALL / NO INDEX |
| Grid: page at row 5,002 (keyset cursor) | 1.90 | 8.81 | 4.6x | 5,004 | 9,490 | ALL / NO INDEX |
| Grid: page at row 5,002 (OFFSET, NOT used by the app) | 28.32 | 28.29 | 1.0x | 9,490 | 9,490 | ALL / NO INDEX |
| Grid: status = ACTIVE | 2.15 | 2.24 | 1.0x | 602 | 602 | ref / idx_Workflow_Status |
| Grid: status = COMPLETED | 3.18 | 12.12 | 3.8x | 4,745 | 4,745 | ref / idx_Workflow_Status |
| Grid: ownerId = 114 | 9.80 | 6.68 | 0.7x | 1 | 1 | ref / idx_Workflow_Document |
| Grid: title contains 'Contract' | 13.51 | 12.65 | 0.9x | 1 | 1 | ref / idx_Workflow_Document |
| Drill-down: Completed Today | 0.82 | 9.19 | 11.2x | 1 | 4,745 | ref / idx_Workflow_Status |
| Drill-down: Overdue Active | 2.67 | 1.84 | 0.7x | 150 | 150 | range / idx_Workflow_Status_Expiration |
| Count: all workflows | 34.80 | 30.58 | 0.9x | 9,490 | 9,490 | ALL / NO INDEX |
| Count: status = ACTIVE | 3.46 | 2.42 | 0.7x | 602 | 602 | ref / idx_Workflow_Status |
| Dashboard: daily metrics | 1.91 | 10.23 | 5.3x | 6,388 | 20,621 | ref / idx_Workflow_Status; ALL / NO INDEX; ref / idx_Workflow_Status; range / idx_Workflow_Status_Expiration; ref / idx_Workflow_Status; ref / idx_Workflow_Status |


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
| 1 | SIMPLE | w |  | index | fk_Workflow_Initiator,fk_Workflow_PurposeType,idx_Workflow_Document,idx_Workflow_Status,idx_Workflow_Status_Expiration,idx_Workflow_Status_StartDate_ID,idx_Workflow_Status_Completion | idx_Workflow_StartDate_ID | 14 |  | 51 | 100.0 |  |
| 1 | SIMPLE | purpose |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowPurposeTypeID | 1 | 100.0 |  |
| 1 | SIMPLE | workflow_status |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowStatusID | 1 | 100.0 |  |
| 1 | SIMPLE | initiator |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.InitiatorUserID | 1 | 100.0 |  |
| 1 | SIMPLE | d |  | eq_ref | PRIMARY,idx_Document_Owner | PRIMARY | 8 | p11_scratch_test.w.DocumentID | 1 | 100.0 |  |
| 1 | SIMPLE | owner_user |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.d.OwnerUserID | 1 | 100.0 |  |


**EXPLAIN ANALYZE**

```
-> Limit: 51 row(s)  (cost=11888 rows=51) (actual time=0.0775..0.319 rows=51 loops=1)
    -> Nested loop inner join  (cost=11888 rows=51) (actual time=0.0769..0.316 rows=51 loops=1)
        -> Nested loop inner join  (cost=9511 rows=51) (actual time=0.0749..0.274 rows=51 loops=1)
            -> Nested loop inner join  (cost=7133 rows=51) (actual time=0.073..0.22 rows=51 loops=1)
                -> Nested loop inner join  (cost=4755 rows=51) (actual time=0.0699..0.174 rows=51 loops=1)
                    -> Nested loop inner join  (cost=2378 rows=51) (actual time=0.0683..0.162 rows=51 loops=1)
                        -> Index scan on w using idx_Workflow_StartDate_ID  (cost=0.158 rows=51) (actual time=0.0209..0.081 rows=51 loops=1)
                        -> Single-row index lookup on purpose using PRIMARY (ReferenceDataID=w.WorkflowPurposeTypeID)  (cost=0.25 rows=1) (actual time=643e-6..658e-6 rows=1 loops=51)
                    -> Single-row index lookup on workflow_status using PRIMARY (ReferenceDataID=w.WorkflowStatusID)  (cost=0.25 rows=1) (actual time=110e-6..125e-6 rows=1 loops=51)
                -> Single-row index lookup on initiator using PRIMARY (UserID=w.InitiatorUserID)  (cost=0.25 rows=1) (actual time=806e-6..820e-6 rows=1 loops=51)
            -> Single-row index lookup on d using PRIMARY (DocumentID=w.DocumentID)  (cost=0.25 rows=1) (actual time=931e-6..946e-6 rows=1 loops=51)
        -> Single-row index lookup on owner_user using PRIMARY (UserID=d.OwnerUserID)  (cost=0.25 rows=1) (actual time=691e-6..707e-6 rows=1 loops=51)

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
| 1 | SIMPLE | w |  | range | PRIMARY,fk_Workflow_Initiator,fk_Workflow_PurposeType,idx_Workflow_Document,idx_Workflow_Status,idx_Workflow_Status_Expiration,idx_Workflow_StartDate_ID,idx_Workflow_Status_StartDate_ID,idx_Workflow_Status_Completion | idx_Workflow_StartDate_ID | 14 |  | 5004 | 100.0 | Using index condition |
| 1 | SIMPLE | purpose |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowPurposeTypeID | 1 | 100.0 |  |
| 1 | SIMPLE | workflow_status |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowStatusID | 1 | 100.0 |  |
| 1 | SIMPLE | initiator |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.InitiatorUserID | 1 | 100.0 |  |
| 1 | SIMPLE | d |  | eq_ref | PRIMARY,idx_Document_Owner | PRIMARY | 8 | p11_scratch_test.w.DocumentID | 1 | 100.0 |  |
| 1 | SIMPLE | owner_user |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.d.OwnerUserID | 1 | 100.0 |  |


**EXPLAIN ANALYZE**

```
-> Limit: 51 row(s)  (cost=9730 rows=51) (actual time=0.0806..0.297 rows=51 loops=1)
    -> Nested loop inner join  (cost=9730 rows=5004) (actual time=0.08..0.293 rows=51 loops=1)
        -> Nested loop inner join  (cost=7979 rows=5004) (actual time=0.0783..0.231 rows=51 loops=1)
            -> Nested loop inner join  (cost=6227 rows=5004) (actual time=0.0768..0.187 rows=51 loops=1)
                -> Nested loop inner join  (cost=4476 rows=5004) (actual time=0.0746..0.14 rows=51 loops=1)
                    -> Nested loop inner join  (cost=2725 rows=5004) (actual time=0.073..0.114 rows=51 loops=1)
                        -> Index range scan on w using idx_Workflow_StartDate_ID over (StartDateTime = '2026-04-24 08:07:00' AND 12339 < WorkflowID) OR ('2026-04-24 08:07:00' < StartDateTime <= NULL), with index condition: ((w.StartDateTime < TIMESTAMP'2026-04-24 08:07:00') or ((w.StartDateTime = TIMESTAMP'2026-04-24 08:07:00') and (w.WorkflowID < 12339)) or (w.StartDateTime is null))  (cost=973 rows=5004) (actual time=0.0688..0.077 rows=51 loops=1)
                        -> Single-row index lookup on purpose using PRIMARY (ReferenceDataID=w.WorkflowPurposeTypeID)  (cost=0.25 rows=1) (actual time=558e-6..574e-6 rows=1 loops=51)
                    -> Single-row index lookup on workflow_status using PRIMARY (ReferenceDataID=w.WorkflowStatusID)  (cost=0.25 rows=1) (actual time=395e-6..411e-6 rows=1 loops=51)
                -> Single-row index lookup on initiator using PRIMARY (UserID=w.InitiatorUserID)  (cost=0.25 rows=1) (actual time=808e-6..824e-6 rows=1 loops=51)
            -> Single-row index lookup on d using PRIMARY (DocumentID=w.DocumentID)  (cost=0.25 rows=1) (actual time=730e-6..746e-6 rows=1 loops=51)
        -> Single-row index lookup on owner_user using PRIMARY (UserID=d.OwnerUserID)  (cost=0.25 rows=1) (actual time=0.00108..0.0011 rows=1 loops=51)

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
| 1 | SIMPLE | w |  | ALL | fk_Workflow_Initiator,fk_Workflow_PurposeType,idx_Workflow_Document,idx_Workflow_Status,idx_Workflow_Status_Expiration,idx_Workflow_Status_StartDate_ID,idx_Workflow_Status_Completion |  |  |  | 9490 | 100.0 | Using filesort |
| 1 | SIMPLE | purpose |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowPurposeTypeID | 1 | 100.0 |  |
| 1 | SIMPLE | workflow_status |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowStatusID | 1 | 100.0 |  |
| 1 | SIMPLE | initiator |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.InitiatorUserID | 1 | 100.0 |  |
| 1 | SIMPLE | d |  | eq_ref | PRIMARY,idx_Document_Owner | PRIMARY | 8 | p11_scratch_test.w.DocumentID | 1 | 100.0 |  |
| 1 | SIMPLE | owner_user |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.d.OwnerUserID | 1 | 100.0 |  |


**EXPLAIN ANALYZE**

```
-> Limit/Offset: 51/5002 row(s)  (cost=17581 rows=51) (actual time=34.1..34.4 rows=51 loops=1)
    -> Nested loop inner join  (cost=17581 rows=9490) (actual time=9.72..34.2 rows=5053 loops=1)
        -> Nested loop inner join  (cost=14259 rows=9490) (actual time=9.72..29.1 rows=5053 loops=1)
            -> Nested loop inner join  (cost=10938 rows=9490) (actual time=9.71..22.5 rows=5053 loops=1)
                -> Nested loop inner join  (cost=7616 rows=9490) (actual time=9.7..17 rows=5053 loops=1)
                    -> Nested loop inner join  (cost=4295 rows=9490) (actual time=9.69..14.5 rows=5053 loops=1)
                        -> Sort: StartDateTime DESC, WorkflowID DESC  (cost=973 rows=9490) (actual time=9.66..10.4 rows=5053 loops=1)
                            -> Table scan on w  (cost=973 rows=9490) (actual time=0.0429..3.95 rows=10005 loops=1)
                        -> Single-row index lookup on purpose using PRIMARY (ReferenceDataID=w.WorkflowPurposeTypeID)  (cost=0.25 rows=1) (actual time=671e-6..687e-6 rows=1 loops=5053)
                    -> Single-row index lookup on workflow_status using PRIMARY (ReferenceDataID=w.WorkflowStatusID)  (cost=0.25 rows=1) (actual time=377e-6..394e-6 rows=1 loops=5053)
                -> Single-row index lookup on initiator using PRIMARY (UserID=w.InitiatorUserID)  (cost=0.25 rows=1) (actual time=927e-6..944e-6 rows=1 loops=5053)
            -> Single-row index lookup on d using PRIMARY (DocumentID=w.DocumentID)  (cost=0.25 rows=1) (actual time=0.00114..0.00116 rows=1 loops=5053)
        -> Single-row index lookup on owner_user using PRIMARY (UserID=d.OwnerUserID)  (cost=0.25 rows=1) (actual time=864e-6..882e-6 rows=1 loops=5053)

```

### Grid: status = ACTIVE

_Status filter / Active Workflows drill-down_

```sql
SELECT WorkflowID, DocumentID, DocumentTitle, OwnerUserID, OwnerName, InitiatorUserID, InitiatorName, WorkflowPurposeCode, WorkflowPurposeName, WorkflowStatusCode, WorkflowStatusName, StartDateTime, ExpirationDateTime, CompletionDateTime, CancellationDateTime FROM vw_WorkflowGrid WHERE WorkflowStatusID = (SELECT ReferenceDataID FROM ReferenceData WHERE DomainName = 'WORKFLOW_STATUS' AND Code = %s) ORDER BY StartDateTime DESC, WorkflowID DESC LIMIT %s
```
Parameters: `['ACTIVE', 51]`

**EXPLAIN**

| id | select_type | table | partitions | type | possible_keys | key | key_len | ref | rows | filtered | Extra |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | PRIMARY | workflow_status |  | const | PRIMARY | PRIMARY | 8 | const | 1 | 100.0 |  |
| 1 | PRIMARY | w |  | ref | fk_Workflow_Initiator,fk_Workflow_PurposeType,idx_Workflow_Document,idx_Workflow_Status,idx_Workflow_Status_Expiration,idx_Workflow_Status_StartDate_ID,idx_Workflow_Status_Completion | idx_Workflow_Status_StartDate_ID | 8 | const | 602 | 100.0 | Using where |
| 1 | PRIMARY | purpose |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowPurposeTypeID | 1 | 100.0 |  |
| 1 | PRIMARY | initiator |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.InitiatorUserID | 1 | 100.0 |  |
| 1 | PRIMARY | d |  | eq_ref | PRIMARY,idx_Document_Owner | PRIMARY | 8 | p11_scratch_test.w.DocumentID | 1 | 100.0 |  |
| 1 | PRIMARY | owner_user |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.d.OwnerUserID | 1 | 100.0 |  |
| 2 | SUBQUERY | ReferenceData |  | const | uq_ReferenceData_Domain_Code | uq_ReferenceData_Domain_Code | 404 | const,const | 1 | 100.0 | Using index |


**EXPLAIN ANALYZE**

```
-> Limit: 51 row(s)  (cost=976 rows=51) (actual time=0.127..0.553 rows=51 loops=1)
    -> Nested loop inner join  (cost=976 rows=602) (actual time=0.126..0.548 rows=51 loops=1)
        -> Nested loop inner join  (cost=765 rows=602) (actual time=0.123..0.466 rows=51 loops=1)
            -> Nested loop inner join  (cost=554 rows=602) (actual time=0.12..0.316 rows=51 loops=1)
                -> Nested loop inner join  (cost=344 rows=602) (actual time=0.117..0.228 rows=51 loops=1)
                    -> Filter: (w.WorkflowStatusID = (select #2))  (cost=133 rows=602) (actual time=0.112..0.133 rows=51 loops=1)
                        -> Index lookup on w using idx_Workflow_Status_StartDate_ID (WorkflowStatusID=(select #2))  (cost=133 rows=602) (actual time=0.11..0.124 rows=51 loops=1)
                        -> Select #2 (subquery in condition; run only once)
                            -> Rows fetched before execution  (cost=0..0 rows=1) (actual time=94e-6..158e-6 rows=1 loops=1)
                    -> Single-row index lookup on purpose using PRIMARY (ReferenceDataID=w.WorkflowPurposeTypeID)  (cost=0.25 rows=1) (actual time=0.0016..0.00162 rows=1 loops=51)
                -> Single-row index lookup on initiator using PRIMARY (UserID=w.InitiatorUserID)  (cost=0.25 rows=1) (actual time=0.00153..0.00155 rows=1 loops=51)
            -> Single-row index lookup on d using PRIMARY (DocumentID=w.DocumentID)  (cost=0.25 rows=1) (actual time=0.00277..0.00279 rows=1 loops=51)
        -> Single-row index lookup on owner_user using PRIMARY (UserID=d.OwnerUserID)  (cost=0.25 rows=1) (actual time=0.0014..0.00142 rows=1 loops=51)

```

### Grid: status = COMPLETED

_Status filter (large result set)_

```sql
SELECT WorkflowID, DocumentID, DocumentTitle, OwnerUserID, OwnerName, InitiatorUserID, InitiatorName, WorkflowPurposeCode, WorkflowPurposeName, WorkflowStatusCode, WorkflowStatusName, StartDateTime, ExpirationDateTime, CompletionDateTime, CancellationDateTime FROM vw_WorkflowGrid WHERE WorkflowStatusID = (SELECT ReferenceDataID FROM ReferenceData WHERE DomainName = 'WORKFLOW_STATUS' AND Code = %s) ORDER BY StartDateTime DESC, WorkflowID DESC LIMIT %s
```
Parameters: `['COMPLETED', 51]`

**EXPLAIN**

| id | select_type | table | partitions | type | possible_keys | key | key_len | ref | rows | filtered | Extra |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | PRIMARY | workflow_status |  | const | PRIMARY | PRIMARY | 8 | const | 1 | 100.0 |  |
| 1 | PRIMARY | w |  | ref | fk_Workflow_Initiator,fk_Workflow_PurposeType,idx_Workflow_Document,idx_Workflow_Status,idx_Workflow_Status_Expiration,idx_Workflow_Status_StartDate_ID,idx_Workflow_Status_Completion | idx_Workflow_Status_StartDate_ID | 8 | const | 4745 | 100.0 | Using where |
| 1 | PRIMARY | purpose |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowPurposeTypeID | 1 | 100.0 |  |
| 1 | PRIMARY | initiator |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.InitiatorUserID | 1 | 100.0 |  |
| 1 | PRIMARY | d |  | eq_ref | PRIMARY,idx_Document_Owner | PRIMARY | 8 | p11_scratch_test.w.DocumentID | 1 | 100.0 |  |
| 1 | PRIMARY | owner_user |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.d.OwnerUserID | 1 | 100.0 |  |
| 2 | SUBQUERY | ReferenceData |  | const | uq_ReferenceData_Domain_Code | uq_ReferenceData_Domain_Code | 404 | const,const | 1 | 100.0 | Using index |


**EXPLAIN ANALYZE**

```
-> Limit: 51 row(s)  (cost=7190 rows=51) (actual time=0.164..0.499 rows=51 loops=1)
    -> Nested loop inner join  (cost=7190 rows=4745) (actual time=0.163..0.494 rows=51 loops=1)
        -> Nested loop inner join  (cost=5530 rows=4745) (actual time=0.158..0.416 rows=51 loops=1)
            -> Nested loop inner join  (cost=3869 rows=4745) (actual time=0.154..0.316 rows=51 loops=1)
                -> Nested loop inner join  (cost=2208 rows=4745) (actual time=0.148..0.232 rows=51 loops=1)
                    -> Filter: (w.WorkflowStatusID = (select #2))  (cost=547 rows=4745) (actual time=0.141..0.161 rows=51 loops=1)
                        -> Index lookup on w using idx_Workflow_Status_StartDate_ID (WorkflowStatusID=(select #2))  (cost=547 rows=4745) (actual time=0.14..0.154 rows=51 loops=1)
                        -> Select #2 (subquery in condition; run only once)
                            -> Rows fetched before execution  (cost=0..0 rows=1) (actual time=95e-6..146e-6 rows=1 loops=1)
                    -> Single-row index lookup on purpose using PRIMARY (ReferenceDataID=w.WorkflowPurposeTypeID)  (cost=0.25 rows=1) (actual time=0.00118..0.0012 rows=1 loops=51)
                -> Single-row index lookup on initiator using PRIMARY (UserID=w.InitiatorUserID)  (cost=0.25 rows=1) (actual time=0.00147..0.00149 rows=1 loops=51)
            -> Single-row index lookup on d using PRIMARY (DocumentID=w.DocumentID)  (cost=0.25 rows=1) (actual time=0.0018..0.00183 rows=1 loops=51)
        -> Single-row index lookup on owner_user using PRIMARY (UserID=d.OwnerUserID)  (cost=0.25 rows=1) (actual time=0.0013..0.00132 rows=1 loops=51)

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
| 1 | SIMPLE | w |  | ref | fk_Workflow_Initiator,fk_Workflow_PurposeType,idx_Workflow_Document,idx_Workflow_Status,idx_Workflow_Status_Expiration,idx_Workflow_Status_StartDate_ID,idx_Workflow_Status_Completion | idx_Workflow_Document | 8 | p11_scratch_test.d.DocumentID | 1 | 100.0 |  |
| 1 | SIMPLE | purpose |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowPurposeTypeID | 1 | 100.0 |  |
| 1 | SIMPLE | workflow_status |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowStatusID | 1 | 100.0 |  |
| 1 | SIMPLE | initiator |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.InitiatorUserID | 1 | 100.0 |  |


**EXPLAIN ANALYZE**

```
-> Limit: 51 row(s)  (actual time=4.71..4.72 rows=51 loops=1)
    -> Sort: vw_WorkflowGrid.StartDateTime DESC, vw_WorkflowGrid.WorkflowID DESC, limit input to 51 row(s) per chunk  (actual time=4.7..4.71 rows=51 loops=1)
        -> Stream results  (cost=1136 rows=709) (actual time=0.0857..4.49 rows=709 loops=1)
            -> Nested loop inner join  (cost=1136 rows=709) (actual time=0.0808..3.71 rows=709 loops=1)
                -> Nested loop inner join  (cost=888 rows=709) (actual time=0.0784..3.55 rows=709 loops=1)
                    -> Nested loop inner join  (cost=640 rows=709) (actual time=0.0771..3.19 rows=709 loops=1)
                        -> Nested loop inner join  (cost=392 rows=709) (actual time=0.074..2.73 rows=709 loops=1)
                            -> Index lookup on d using idx_Document_Owner (OwnerUserID=114)  (cost=144 rows=709) (actual time=0.067..0.715 rows=709 loops=1)
                            -> Index lookup on w using idx_Workflow_Document (DocumentID=d.DocumentID)  (cost=0.25 rows=1) (actual time=0.00207..0.00273 rows=1 loops=709)
                        -> Single-row index lookup on purpose using PRIMARY (ReferenceDataID=w.WorkflowPurposeTypeID)  (cost=0.25 rows=1) (actual time=516e-6..532e-6 rows=1 loops=709)
                    -> Single-row index lookup on workflow_status using PRIMARY (ReferenceDataID=w.WorkflowStatusID)  (cost=0.25 rows=1) (actual time=374e-6..390e-6 rows=1 loops=709)
                -> Single-row index lookup on initiator using PRIMARY (UserID=w.InitiatorUserID)  (cost=0.25 rows=1) (actual time=85e-6..102e-6 rows=1 loops=709)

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
| 1 | SIMPLE | d |  | ALL | PRIMARY,idx_Document_Owner |  |  |  | 10001 | 11.11 | Using where; Using temporary; Using filesort |
| 1 | SIMPLE | owner_user |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.d.OwnerUserID | 1 | 100.0 |  |
| 1 | SIMPLE | w |  | ref | fk_Workflow_Initiator,fk_Workflow_PurposeType,idx_Workflow_Document,idx_Workflow_Status,idx_Workflow_Status_Expiration,idx_Workflow_Status_StartDate_ID,idx_Workflow_Status_Completion | idx_Workflow_Document | 8 | p11_scratch_test.d.DocumentID | 1 | 100.0 |  |
| 1 | SIMPLE | purpose |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowPurposeTypeID | 1 | 100.0 |  |
| 1 | SIMPLE | workflow_status |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowStatusID | 1 | 100.0 |  |
| 1 | SIMPLE | initiator |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.InitiatorUserID | 1 | 100.0 |  |


**EXPLAIN ANALYZE**

```
-> Limit: 51 row(s)  (actual time=14.4..14.4 rows=51 loops=1)
    -> Sort: vw_WorkflowGrid.StartDateTime DESC, vw_WorkflowGrid.WorkflowID DESC, limit input to 51 row(s) per chunk  (actual time=14.4..14.4 rows=51 loops=1)
        -> Stream results  (cost=2969 rows=1111) (actual time=0.0769..14 rows=829 loops=1)
            -> Nested loop inner join  (cost=2969 rows=1111) (actual time=0.0706..12.9 rows=829 loops=1)
                -> Nested loop inner join  (cost=2580 rows=1111) (actual time=0.0683..12 rows=829 loops=1)
                    -> Nested loop inner join  (cost=2191 rows=1111) (actual time=0.0667..11.5 rows=829 loops=1)
                        -> Nested loop inner join  (cost=1802 rows=1111) (actual time=0.0632..10.9 rows=829 loops=1)
                            -> Nested loop inner join  (cost=1413 rows=1111) (actual time=0.0531..7.42 rows=829 loops=1)
                                -> Filter: (d.Title like '%Contract%' escape '\\')  (cost=1024 rows=1111) (actual time=0.0432..6.45 rows=829 loops=1)
                                    -> Table scan on d  (cost=1024 rows=10001) (actual time=0.0329..3.19 rows=10004 loops=1)
                                -> Single-row index lookup on owner_user using PRIMARY (UserID=d.OwnerUserID)  (cost=0.25 rows=1) (actual time=995e-6..0.00101 rows=1 loops=829)
                            -> Index lookup on w using idx_Workflow_Document (DocumentID=d.DocumentID)  (cost=0.25 rows=1) (actual time=0.00359..0.00404 rows=1 loops=829)
                        -> Single-row index lookup on purpose using PRIMARY (ReferenceDataID=w.WorkflowPurposeTypeID)  (cost=0.25 rows=1) (actual time=620e-6..637e-6 rows=1 loops=829)
                    -> Single-row index lookup on workflow_status using PRIMARY (ReferenceDataID=w.WorkflowStatusID)  (cost=0.25 rows=1) (actual time=440e-6..457e-6 rows=1 loops=829)
                -> Single-row index lookup on initiator using PRIMARY (UserID=w.InitiatorUserID)  (cost=0.25 rows=1) (actual time=838e-6..857e-6 rows=1 loops=829)

```

### Drill-down: Completed Today

_Dashboard tile drill-down_

```sql
SELECT WorkflowID, DocumentID, DocumentTitle, OwnerUserID, OwnerName, InitiatorUserID, InitiatorName, WorkflowPurposeCode, WorkflowPurposeName, WorkflowStatusCode, WorkflowStatusName, StartDateTime, ExpirationDateTime, CompletionDateTime, CancellationDateTime FROM vw_WorkflowGrid WHERE WorkflowStatusID = (SELECT ReferenceDataID FROM ReferenceData WHERE DomainName = 'WORKFLOW_STATUS' AND Code = %s) AND (CompletionDateTime >= CURRENT_DATE AND CompletionDateTime < CURRENT_DATE + INTERVAL 1 DAY) ORDER BY StartDateTime DESC, WorkflowID DESC LIMIT %s
```
Parameters: `['COMPLETED', 51]`

**EXPLAIN**

| id | select_type | table | partitions | type | possible_keys | key | key_len | ref | rows | filtered | Extra |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | PRIMARY | workflow_status |  | const | PRIMARY | PRIMARY | 8 | const | 1 | 100.0 | Using filesort |
| 1 | PRIMARY | w |  | range | fk_Workflow_Initiator,fk_Workflow_PurposeType,idx_Workflow_Document,idx_Workflow_Status,idx_Workflow_Status_Expiration,idx_Workflow_Status_StartDate_ID,idx_Workflow_Status_Completion | idx_Workflow_Status_Completion | 14 |  | 1 | 100.0 | Using index condition; Using where |
| 1 | PRIMARY | purpose |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowPurposeTypeID | 1 | 100.0 |  |
| 1 | PRIMARY | initiator |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.InitiatorUserID | 1 | 100.0 |  |
| 1 | PRIMARY | d |  | eq_ref | PRIMARY,idx_Document_Owner | PRIMARY | 8 | p11_scratch_test.w.DocumentID | 1 | 100.0 |  |
| 1 | PRIMARY | owner_user |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.d.OwnerUserID | 1 | 100.0 |  |
| 2 | SUBQUERY | ReferenceData |  | const | uq_ReferenceData_Domain_Code | uq_ReferenceData_Domain_Code | 404 | const,const | 1 | 100.0 | Using index |


**EXPLAIN ANALYZE**

```
-> Limit: 51 row(s)  (cost=2.11 rows=1) (actual time=0.0125..0.0125 rows=0 loops=1)
    -> Nested loop inner join  (cost=2.11 rows=1) (actual time=0.0121..0.0121 rows=0 loops=1)
        -> Nested loop inner join  (cost=1.76 rows=1) (actual time=0.0119..0.0119 rows=0 loops=1)
            -> Nested loop inner join  (cost=1.41 rows=1) (actual time=0.0118..0.0118 rows=0 loops=1)
                -> Nested loop inner join  (cost=1.06 rows=1) (actual time=0.0117..0.0117 rows=0 loops=1)
                    -> Sort: StartDateTime DESC, WorkflowID DESC  (cost=0.71 rows=1) (actual time=0.0111..0.0111 rows=0 loops=1)
                        -> Filter: (w.WorkflowStatusID = (select #2))  (cost=0.71 rows=1) (actual time=0.00781..0.00781 rows=0 loops=1)
                            -> Index range scan on w using idx_Workflow_Status_Completion over (WorkflowStatusID = 14 AND '2026-12-07 00:00:00' <= CompletionDateTime < '2026-12-08 00:00:00'), with index condition: ((w.CompletionDateTime >= <cache>(curdate())) and (w.CompletionDateTime < <cache>((curdate() + interval 1 day))))  (cost=0.71 rows=1) (actual time=0.00733..0.00733 rows=0 loops=1)
                            -> Select #2 (subquery in condition; run only once)
                                -> Rows fetched before execution  (cost=0..0 rows=1) (actual time=77e-6..130e-6 rows=1 loops=1)
                    -> Single-row index lookup on purpose using PRIMARY (ReferenceDataID=w.WorkflowPurposeTypeID)  (cost=0.35 rows=1) (never executed)
                -> Single-row index lookup on initiator using PRIMARY (UserID=w.InitiatorUserID)  (cost=0.35 rows=1) (never executed)
            -> Single-row index lookup on d using PRIMARY (DocumentID=w.DocumentID)  (cost=0.35 rows=1) (never executed)
        -> Single-row index lookup on owner_user using PRIMARY (UserID=d.OwnerUserID)  (cost=0.35 rows=1) (never executed)

```

### Drill-down: Overdue Active

_Dashboard tile drill-down_

```sql
SELECT WorkflowID, DocumentID, DocumentTitle, OwnerUserID, OwnerName, InitiatorUserID, InitiatorName, WorkflowPurposeCode, WorkflowPurposeName, WorkflowStatusCode, WorkflowStatusName, StartDateTime, ExpirationDateTime, CompletionDateTime, CancellationDateTime FROM vw_WorkflowGrid WHERE WorkflowStatusID = (SELECT ReferenceDataID FROM ReferenceData WHERE DomainName = 'WORKFLOW_STATUS' AND Code = %s) AND (ExpirationDateTime < CURRENT_TIMESTAMP) ORDER BY StartDateTime DESC, WorkflowID DESC LIMIT %s
```
Parameters: `['ACTIVE', 51]`

**EXPLAIN**

| id | select_type | table | partitions | type | possible_keys | key | key_len | ref | rows | filtered | Extra |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | PRIMARY | workflow_status |  | const | PRIMARY | PRIMARY | 8 | const | 1 | 100.0 | Using filesort |
| 1 | PRIMARY | w |  | range | fk_Workflow_Initiator,fk_Workflow_PurposeType,idx_Workflow_Document,idx_Workflow_Status,idx_Workflow_Status_Expiration,idx_Workflow_Status_StartDate_ID,idx_Workflow_Status_Completion | idx_Workflow_Status_Expiration | 14 |  | 150 | 100.0 | Using index condition; Using where |
| 1 | PRIMARY | purpose |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowPurposeTypeID | 1 | 100.0 |  |
| 1 | PRIMARY | initiator |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.InitiatorUserID | 1 | 100.0 |  |
| 1 | PRIMARY | d |  | eq_ref | PRIMARY,idx_Document_Owner | PRIMARY | 8 | p11_scratch_test.w.DocumentID | 1 | 100.0 |  |
| 1 | PRIMARY | owner_user |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.d.OwnerUserID | 1 | 100.0 |  |
| 2 | SUBQUERY | ReferenceData |  | const | uq_ReferenceData_Domain_Code | uq_ReferenceData_Domain_Code | 404 | const,const | 1 | 100.0 | Using index |


**EXPLAIN ANALYZE**

```
-> Limit: 51 row(s)  (cost=278 rows=51) (actual time=0.43..0.703 rows=51 loops=1)
    -> Nested loop inner join  (cost=278 rows=150) (actual time=0.429..0.697 rows=51 loops=1)
        -> Nested loop inner join  (cost=225 rows=150) (actual time=0.426..0.635 rows=51 loops=1)
            -> Nested loop inner join  (cost=173 rows=150) (actual time=0.422..0.547 rows=51 loops=1)
                -> Nested loop inner join  (cost=120 rows=150) (actual time=0.417..0.474 rows=51 loops=1)
                    -> Sort: StartDateTime DESC, WorkflowID DESC  (cost=67.8 rows=150) (actual time=0.41..0.417 rows=51 loops=1)
                        -> Filter: (w.WorkflowStatusID = (select #2))  (cost=67.8 rows=150) (actual time=0.0666..0.36 rows=150 loops=1)
                            -> Index range scan on w using idx_Workflow_Status_Expiration over (WorkflowStatusID = 13 AND NULL < ExpirationDateTime < '2026-12-07 01:23:08'), with index condition: (w.ExpirationDateTime < <cache>(now()))  (cost=67.8 rows=150) (actual time=0.0654..0.344 rows=150 loops=1)
                            -> Select #2 (subquery in condition; run only once)
                                -> Rows fetched before execution  (cost=0..0 rows=1) (actual time=94e-6..171e-6 rows=1 loops=1)
                    -> Single-row index lookup on purpose using PRIMARY (ReferenceDataID=w.WorkflowPurposeTypeID)  (cost=0.251 rows=1) (actual time=906e-6..930e-6 rows=1 loops=51)
                -> Single-row index lookup on initiator using PRIMARY (UserID=w.InitiatorUserID)  (cost=0.251 rows=1) (actual time=0.00124..0.00126 rows=1 loops=51)
            -> Single-row index lookup on d using PRIMARY (DocumentID=w.DocumentID)  (cost=0.251 rows=1) (actual time=0.00154..0.00157 rows=1 loops=51)
        -> Single-row index lookup on owner_user using PRIMARY (UserID=d.OwnerUserID)  (cost=0.251 rows=1) (actual time=0.00101..0.00103 rows=1 loops=51)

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
| 1 | SIMPLE | w |  | ALL | fk_Workflow_Initiator,fk_Workflow_PurposeType,idx_Workflow_Document,idx_Workflow_Status,idx_Workflow_Status_Expiration,idx_Workflow_Status_StartDate_ID,idx_Workflow_Status_Completion |  |  |  | 9490 | 100.0 |  |
| 1 | SIMPLE | purpose |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowPurposeTypeID | 1 | 100.0 | Using index |
| 1 | SIMPLE | workflow_status |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowStatusID | 1 | 100.0 | Using index |
| 1 | SIMPLE | initiator |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.InitiatorUserID | 1 | 100.0 | Using index |
| 1 | SIMPLE | d |  | eq_ref | PRIMARY,idx_Document_Owner | PRIMARY | 8 | p11_scratch_test.w.DocumentID | 1 | 100.0 |  |
| 1 | SIMPLE | owner_user |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.d.OwnerUserID | 1 | 100.0 | Using index |


**EXPLAIN ANALYZE**

```
-> Aggregate: count(0)  (cost=18530 rows=1) (actual time=36.6..36.6 rows=1 loops=1)
    -> Nested loop inner join  (cost=17581 rows=9490) (actual time=0.183..35.9 rows=10005 loops=1)
        -> Nested loop inner join  (cost=14259 rows=9490) (actual time=0.181..28 rows=10005 loops=1)
            -> Nested loop inner join  (cost=10938 rows=9490) (actual time=0.18..20.2 rows=10005 loops=1)
                -> Nested loop inner join  (cost=7616 rows=9490) (actual time=0.177..12.4 rows=10005 loops=1)
                    -> Nested loop inner join  (cost=4295 rows=9490) (actual time=0.176..8.06 rows=10005 loops=1)
                        -> Table scan on w  (cost=973 rows=9490) (actual time=0.17..2.67 rows=10005 loops=1)
                        -> Single-row covering index lookup on purpose using PRIMARY (ReferenceDataID=w.WorkflowPurposeTypeID)  (cost=0.25 rows=1) (actual time=412e-6..428e-6 rows=1 loops=10005)
                    -> Single-row covering index lookup on workflow_status using PRIMARY (ReferenceDataID=w.WorkflowStatusID)  (cost=0.25 rows=1) (actual time=318e-6..334e-6 rows=1 loops=10005)
                -> Single-row covering index lookup on initiator using PRIMARY (UserID=w.InitiatorUserID)  (cost=0.25 rows=1) (actual time=667e-6..685e-6 rows=1 loops=10005)
            -> Single-row index lookup on d using PRIMARY (DocumentID=w.DocumentID)  (cost=0.25 rows=1) (actual time=657e-6..673e-6 rows=1 loops=10005)
        -> Single-row covering index lookup on owner_user using PRIMARY (UserID=d.OwnerUserID)  (cost=0.25 rows=1) (actual time=656e-6..672e-6 rows=1 loops=10005)

```

### Count: status = ACTIVE

_Grid total with a filter_

```sql
SELECT COUNT(*) AS Total FROM vw_WorkflowGrid WHERE WorkflowStatusID = (SELECT ReferenceDataID FROM ReferenceData WHERE DomainName = 'WORKFLOW_STATUS' AND Code = %s)
```
Parameters: `['ACTIVE']`

**EXPLAIN**

| id | select_type | table | partitions | type | possible_keys | key | key_len | ref | rows | filtered | Extra |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | PRIMARY | workflow_status |  | const | PRIMARY | PRIMARY | 8 | const | 1 | 100.0 | Using index |
| 1 | PRIMARY | w |  | ref | fk_Workflow_Initiator,fk_Workflow_PurposeType,idx_Workflow_Document,idx_Workflow_Status,idx_Workflow_Status_Expiration,idx_Workflow_Status_StartDate_ID,idx_Workflow_Status_Completion | idx_Workflow_Status | 8 | const | 602 | 100.0 | Using where |
| 1 | PRIMARY | purpose |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.WorkflowPurposeTypeID | 1 | 100.0 | Using index |
| 1 | PRIMARY | initiator |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.w.InitiatorUserID | 1 | 100.0 | Using index |
| 1 | PRIMARY | d |  | eq_ref | PRIMARY,idx_Document_Owner | PRIMARY | 8 | p11_scratch_test.w.DocumentID | 1 | 100.0 |  |
| 1 | PRIMARY | owner_user |  | eq_ref | PRIMARY | PRIMARY | 8 | p11_scratch_test.d.OwnerUserID | 1 | 100.0 | Using index |
| 2 | SUBQUERY | ReferenceData |  | const | uq_ReferenceData_Domain_Code | uq_ReferenceData_Domain_Code | 404 | const,const | 1 | 100.0 | Using index |


**EXPLAIN ANALYZE**

```
-> Aggregate: count(0)  (cost=1036 rows=1) (actual time=2.72..2.72 rows=1 loops=1)
    -> Nested loop inner join  (cost=976 rows=602) (actual time=0.189..2.68 rows=602 loops=1)
        -> Nested loop inner join  (cost=765 rows=602) (actual time=0.187..2.18 rows=602 loops=1)
            -> Nested loop inner join  (cost=554 rows=602) (actual time=0.185..1.61 rows=602 loops=1)
                -> Nested loop inner join  (cost=344 rows=602) (actual time=0.182..1.06 rows=602 loops=1)
                    -> Filter: (w.WorkflowStatusID = (select #2))  (cost=133 rows=602) (actual time=0.176..0.716 rows=602 loops=1)
                        -> Index lookup on w using idx_Workflow_Status (WorkflowStatusID=(select #2))  (cost=133 rows=602) (actual time=0.174..0.668 rows=602 loops=1)
                        -> Select #2 (subquery in condition; run only once)
                            -> Rows fetched before execution  (cost=0..0 rows=1) (actual time=92e-6..138e-6 rows=1 loops=1)
                    -> Single-row covering index lookup on purpose using PRIMARY (ReferenceDataID=w.WorkflowPurposeTypeID)  (cost=0.25 rows=1) (actual time=441e-6..457e-6 rows=1 loops=602)
                -> Single-row covering index lookup on initiator using PRIMARY (UserID=w.InitiatorUserID)  (cost=0.25 rows=1) (actual time=769e-6..785e-6 rows=1 loops=602)
            -> Single-row index lookup on d using PRIMARY (DocumentID=w.DocumentID)  (cost=0.25 rows=1) (actual time=839e-6..855e-6 rows=1 loops=602)
        -> Single-row covering index lookup on owner_user using PRIMARY (UserID=d.OwnerUserID)  (cost=0.25 rows=1) (actual time=706e-6..722e-6 rows=1 loops=602)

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
| 2 | DERIVED | w |  | ref | idx_Workflow_Status,idx_Workflow_Status_Expiration,idx_Workflow_Status_StartDate_ID,idx_Workflow_Status_Completion | idx_Workflow_Status | 8 | const | 602 | 100.0 | Using index |
| 3 | UNION | w |  | range | idx_Workflow_StartDate_ID,idx_Workflow_Status_StartDate_ID | idx_Workflow_StartDate_ID | 6 |  | 1 | 100.0 | Using where; Using index |
| 4 | UNION | status_rd |  | const | PRIMARY,uq_ReferenceData_Domain_Code | uq_ReferenceData_Domain_Code | 404 | const,const | 1 | 100.0 | Using index |
| 4 | UNION | w |  | range | idx_Workflow_Status,idx_Workflow_Status_Expiration,idx_Workflow_Status_StartDate_ID,idx_Workflow_Status_Completion | idx_Workflow_Status_Completion | 14 |  | 1 | 100.0 | Using where; Using index |
| 5 | UNION | status_rd |  | const | PRIMARY,uq_ReferenceData_Domain_Code | uq_ReferenceData_Domain_Code | 404 | const,const | 1 | 100.0 | Using index |
| 5 | UNION | w |  | range | idx_Workflow_Status,idx_Workflow_Status_Expiration,idx_Workflow_Status_StartDate_ID,idx_Workflow_Status_Completion | idx_Workflow_Status_Expiration | 14 |  | 150 | 100.0 | Using where; Using index |
| 6 | UNION | status_rd |  | const | PRIMARY,uq_ReferenceData_Domain_Code | uq_ReferenceData_Domain_Code | 404 | const,const | 1 | 100.0 | Using index |
| 6 | UNION | w |  | ref | idx_Workflow_Status,idx_Workflow_Status_Expiration,idx_Workflow_Status_StartDate_ID,idx_Workflow_Status_Completion | idx_Workflow_Status | 8 | const | 4745 | 100.0 | Using index |
| 7 | UNION | status_rd |  | const | PRIMARY,uq_ReferenceData_Domain_Code | uq_ReferenceData_Domain_Code | 404 | const,const | 1 | 100.0 | Using index |
| 7 | UNION | w |  | ref | idx_Workflow_Status,idx_Workflow_Status_Expiration,idx_Workflow_Status_StartDate_ID,idx_Workflow_Status_Completion | idx_Workflow_Status | 8 | const | 889 | 100.0 | Using index |


**EXPLAIN ANALYZE**

```
-> Table scan on vw_WorkflowDashboardMetrics  (cost=1299..1301 rows=6) (actual time=1.74..1.74 rows=6 loops=1)
    -> Union all materialize  (cost=1299..1299 rows=6) (actual time=1.74..1.74 rows=6 loops=1)
        -> Aggregate: count(0)  (cost=121 rows=1) (actual time=0.0952..0.0953 rows=1 loops=1)
            -> Covering index lookup on w using idx_Workflow_Status (WorkflowStatusID='13')  (cost=60.7 rows=602) (actual time=0.009..0.0768 rows=602 loops=1)
        -> Aggregate: count(0)  (cost=0.56 rows=1) (actual time=0.00389..0.00395 rows=1 loops=1)
            -> Filter: ((w.StartDateTime >= <cache>(curdate())) and (w.StartDateTime < <cache>((curdate() + interval 1 day))))  (cost=0.46 rows=1) (actual time=0.00316..0.00316 rows=0 loops=1)
                -> Covering index range scan on w using idx_Workflow_StartDate_ID over ('2026-12-08 00:00:00' < StartDateTime <= '2026-12-07 00:00:00')  (cost=0.46 rows=1) (actual time=0.00271..0.00271 rows=0 loops=1)
        -> Aggregate: count(0)  (cost=1.27 rows=1) (actual time=0.00261..0.00267 rows=1 loops=1)
            -> Filter: ((w.WorkflowStatusID = '14') and (w.CompletionDateTime >= <cache>(curdate())) and (w.CompletionDateTime < <cache>((curdate() + interval 1 day))))  (cost=1.17 rows=1) (actual time=0.0024..0.0024 rows=0 loops=1)
                -> Covering index range scan on w using idx_Workflow_Status_Completion over (WorkflowStatusID = 14 AND '2026-12-07 00:00:00' <= CompletionDateTime < '2026-12-08 00:00:00')  (cost=1.17 rows=1) (actual time=0.00232..0.00232 rows=0 loops=1)
        -> Aggregate: count(0)  (cost=45.4 rows=1) (actual time=0.0501..0.0501 rows=1 loops=1)
            -> Filter: ((w.WorkflowStatusID = '13') and (w.ExpirationDateTime is not null) and (w.ExpirationDateTime < <cache>(now())))  (cost=30.4 rows=150) (actual time=0.0058..0.0448 rows=150 loops=1)
                -> Covering index range scan on w using idx_Workflow_Status_Expiration over (WorkflowStatusID = 13 AND NULL < ExpirationDateTime < '2026-12-07 01:23:08')  (cost=30.4 rows=150) (actual time=0.0046..0.0312 rows=150 loops=1)
        -> Aggregate: count(0)  (cost=952 rows=1) (actual time=1.43..1.43 rows=1 loops=1)
            -> Covering index lookup on w using idx_Workflow_Status (WorkflowStatusID='14')  (cost=477 rows=4745) (actual time=0.0357..1.2 rows=7195 loops=1)
        -> Aggregate: count(0)  (cost=178 rows=1) (actual time=0.141..0.141 rows=1 loops=1)
            -> Covering index lookup on w using idx_Workflow_Status (WorkflowStatusID='15')  (cost=89.6 rows=889) (actual time=0.0121..0.114 rows=889 loops=1)

```
