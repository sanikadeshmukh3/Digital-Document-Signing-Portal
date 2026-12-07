# Scale Data Generator

Reproducible bulk-data generator that adds realistic workflow volume on top
of the curated demonstration dataset, without touching the hand-written
scenario data (Scenarios A–F) in `../020_sample_data.sql`.

This folder is **not** part of the ordered build manifest. The build
(`010_reference_data.sql` → `020_sample_data.sql`) still produces the clean,
deterministic demo dataset. You run this generator *afterward*, when you want
bulk volume for scale, performance and warehouse/reporting work.

## What it creates

A one-time pool of 100 generated users (5 organisations × 20 users, each
holding exactly the role its workflow action requires), then one **bundle**
per workflow. Data is shaped for analytics, not just volume:

| Dimension | How it varies |
| --- | --- |
| Time | Workflows spread over ~2 years before the anchor date, volume growing each quarter |
| Organisation | Initech, Acme Corporation, Globex, Northwind Traders, Contoso (fictional), with different volumes, speeds and rejection rates |
| Purpose | Full review/approval/signature (55%), review-only, approval-only, signature-only |
| Outcome | COMPLETED, REJECTED, CANCELLED, EXPIRED (historical) and ACTIVE (recent, some overdue) |
| Step duration | Log-normal random durations per step type; some finish after their due date |
| Documents | Titles like `SCALE-DOC-00042 Vendor Contract`; mixed classifications |

Every business event gets its own `AuditLog` row with its **true event time**
(initiation, each completed step, approval/rejection, signature, workflow
progress, terminal transition). Audit rows are inserted in time order, so
`AuditLogID` increases with `EventDateTime`, which is what the warehouse
watermark relies on.

Approximate volume for `--bundles 10000`:

| Table | Approx rows |
| --- | --- |
| User + UserRole | 200 |
| Document / DocumentVersion / Workflow | 10,000 each |
| WorkflowStep / WorkflowParticipant | ~21,000 each |
| ApprovalDecision | ~6,300 |
| Signature | ~5,000 |
| AuditLog | ~47,000 |
| **Total** | **~130,000** |

## Reproducibility

`--seed` (default 42) and `--anchor-date` (default today) fully determine the
data: the same seed and anchor date produce the same rows. Generated history
ends at the anchor date; nothing is generated in the future.

## Safety / integrity guarantees

- **Preserves curated data.** Everything created lives in a reserved
  namespace (`@scale.example` emails, `SCALE-DOC-` titles, `SCALEGEN-` audit
  references). The generator only ever deletes rows in that namespace.
- **Respects all constraints**: role↔action match + the composite
  `WorkflowParticipant → UserRole` FK, the per-step participant uniqueness,
  one-signature / one-decision-per-participant, every DATETIME CHECK, and the
  data-validation invariants (no open participants in a terminal workflow,
  rejection reasons, cancellation reasons). Workflow timestamps are set the
  way the engine sets them (`CompletionDateTime` for COMPLETED/EXPIRED,
  `CancellationDateTime` + reason for CANCELLED).
- **No schema changes, no weakened constraints.** Generated versions are
  inserted directly as `LOCKED` (exactly as the curated seed does), so the
  immutability triggers are never violated.
- **One transaction.** The whole run either fully applies or rolls back.
- **Run once per database.** Committed signatures and approval decisions are
  append-only, so a second run is refused. To regenerate (for example with
  more bundles), rebuild the database first.

## Usage

Requires `build/.env` (copied from `build/config.example.env`) with the MySQL
admin connection settings, and a database that has already been built and
seeded.

```bash
# from the repo root
pip install -r requirements.txt

# preview only (generates in a transaction, prints counts, rolls back)
python database/04_seed/scale/generate_scale_data.py --database document_portal --bundles 10000 --dry-run

# apply
python database/04_seed/scale/generate_scale_data.py --database document_portal --bundles 10000

# reproduce an earlier dataset exactly
python database/04_seed/scale/generate_scale_data.py --database document_portal --bundles 10000 --seed 42 --anchor-date 2026-12-07
```

Replace `document_portal` with your actual target database name.

After loading, measure the GUI queries with
`database/07_scale_tests/explain_gui_queries.py`.
