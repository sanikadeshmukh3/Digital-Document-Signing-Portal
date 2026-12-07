#!/usr/bin/env python3
# ============================================================
# File: database/04_seed/scale/generate_scale_data.py
# Project: Document Workflow and E-signing Portal
#
# Loads bulk workflow data on top of the curated demo seed so the
# database can be exercised at a realistic size. By default it adds
# roughly 190 workflows; pass --bundles to load more (e.g. 10000).
# The curated scenario data from 020_sample_data.sql is left untouched.
#
# Realism (needed for warehouse / reporting work):
#   - Workflows are spread over ~2 years before the anchor date,
#     with volume growing over time.
#   - Five organisations with different volumes, speeds and
#     rejection rates, so group-by-organisation reports differ.
#   - All four workflow purposes (full, review-only, approval-only,
#     signature-only) and five outcomes (COMPLETED, ACTIVE, REJECTED,
#     CANCELLED, EXPIRED). ACTIVE workflows are recent, as in a real
#     system; older ones have reached a terminal state.
#   - Randomised step durations (log-normal), some finishing after
#     their due date.
#   - One audit event per real business event (initiation, each
#     completed step, decision, signature, terminal transition), each
#     with its true EventDateTime. Audit rows are inserted in time
#     order, so AuditLogID increases with event time.
#   - A fixed random seed (--seed) and anchor date (--anchor-date)
#     make the data reproducible: same seed + anchor = same data.
#
# How it stays safe:
#   - All generated rows live in a reserved namespace, and the
#     script only ever deletes rows in that namespace, so the
#     hand-written demo data and reference data are never affected.
#   - Every generated row is built to satisfy the schema as-is:
#     participants get the right (UserID, RoleID) in UserRole first,
#     there is at most one signature/decision per participant, the
#     datetime checks hold by construction, emails stay unique in
#     the @scale.example namespace, and versions are inserted
#     directly as LOCKED (like the real seed) so no trigger fires.
#   - Dry runs and uncommitted generation can be safely repeated.
#   - Once generated Signature or ApprovalDecision rows have been
#     committed, regeneration requires rebuilding the target database
#     because those historical action records are intentionally
#     protected from deletion.
#   - The entire generation run is one transaction, so a failure
#     before commit rolls back all generated work.
#   - The generator is controlled fixture/scale-data construction.
#     It inserts internally consistent workflow states directly rather
#     than exercising runtime workflow-transition procedures.
#     Runtime application transitions remain subject to database
#     workflow enforcement.
#
# Generated rows are recognised by these markers:
#   - User.Email                    ends with '@scale.example'
#   - Document.Title                starts with 'SCALE-DOC-'
#   - AuditLog.TransactionReference starts with 'SCALEGEN-'
# Everything else (versions, workflows, steps, participants,
# decisions, signatures) is reached by foreign key from those rows.
#
# Usage:
#   1. Make sure build/.env exists (copied from config.example.env)
#      with DB_HOST / DB_PORT / DB_ADMIN_USER / DB_ADMIN_PASSWORD.
#   2. python database/04_seed/scale/generate_scale_data.py \
#          --database document_portal [--bundles 10000] [--dry-run]
#          [--seed 42] [--anchor-date 2026-12-07]
#
# The target database must already be built and seeded
# (reference data + 020_sample_data.sql applied).
# ============================================================

import argparse
import math
import os
import random
import sys
from collections import Counter
from datetime import date, datetime, time, timedelta
from pathlib import Path

import mysql.connector
from dotenv import load_dotenv


# ------------------------------------------------------------
# Namespace markers. Changing these changes what the generator
# considers "its own" data. Keep them distinctive.
# ------------------------------------------------------------
EMAIL_DOMAIN = "scale.example"
DOC_TITLE_PREFIX = "SCALE-DOC-"
AUDIT_TXN_PREFIX = "SCALEGEN-"

# A bundle = one workflow and all of its rows.
DEFAULT_BUNDLES = 190
DEFAULT_SEED = 42

# ------------------------------------------------------------
# Time shape
# ------------------------------------------------------------
HISTORY_DAYS = 730        # oldest workflow starts ~2 years before anchor
HISTORY_GAP_DAYS = 45     # terminal workflows start at least this long ago
ACTIVE_WINDOW_DAYS = 40   # ACTIVE workflows started within this window
EXPIRATION_DAYS = 30      # every workflow expires 30 days after start
ACTIVE_SHARE = 0.06       # share of bundles that are still in progress

# ------------------------------------------------------------
# Organisations (fictional).
#   share      : fraction of workflows owned by this organisation
#   speed      : multiplier on step durations (>1 = slower)
#   reject_mul : multiplier on the rejection probability
# ------------------------------------------------------------
ORGANIZATIONS = [
    # name,               share, speed, reject_mul
    ("Initech",            0.28,  1.00,  1.0),
    ("Acme Corporation",   0.24,  1.30,  1.4),
    ("Globex",             0.20,  0.80,  0.7),
    ("Northwind Traders",  0.16,  1.50,  1.2),
    ("Contoso",            0.12,  0.70,  0.6),
]

# Generated users per organisation. Each user holds exactly the
# role its workflow action needs.
POOL_PER_ORG = {
    "Document Owner": 4,
    "Reviewer": 6,
    "Approver": 5,
    "Signer": 5,
}

# Workflow purpose -> share, ordered step types.
PURPOSES = [
    ("FULL_REVIEW_APPROVAL_SIGNATURE", 0.55, ("REVIEW", "APPROVAL", "SIGNATURE")),
    ("REVIEW",                         0.15, ("REVIEW",)),
    ("APPROVAL",                       0.15, ("APPROVAL",)),
    ("SIGNATURE",                      0.15, ("SIGNATURE",)),
]

ROLE_FOR_STEP = {
    "REVIEW": "Reviewer",
    "APPROVAL": "Approver",
    "SIGNATURE": "Signer",
}

# Step duration (log-normal):
#   median hours, sigma, min hours, max hours, due after N days
STEP_TIMING = {
    "REVIEW":    (8.0,  0.8, 1.0, 72.0,  2),
    "APPROVAL":  (18.0, 0.8, 2.0, 120.0, 3),
    "SIGNATURE": (5.0,  0.9, 0.5, 48.0,  2),
}

# Outcome mix for workflows that have finished (non-ACTIVE).
# REJECTED is only possible when the workflow has an APPROVAL step;
# otherwise its weight goes to COMPLETED.
HISTORICAL_OUTCOMES = [
    ("COMPLETED", 0.74),
    ("REJECTED",  0.12),
    ("CANCELLED", 0.09),
    ("EXPIRED",   0.05),
]

CLASSIFICATIONS = [
    ("INTERNAL",     0.55),
    ("CONFIDENTIAL", 0.30),
    ("RESTRICTED",   0.15),
]

DOCUMENT_KINDS = [
    "Vendor Contract", "Employment Agreement", "Non-Disclosure Agreement",
    "Purchase Order", "Policy Update", "Grant Application",
    "Change Request", "Data Sharing Agreement", "Statement of Work",
    "Lease Agreement", "Expense Approval", "Compliance Attestation",
]

CANCELLATION_REASONS = [
    "Superseded by a newer document version.",
    "Business requirement withdrawn.",
    "Counterparty no longer proceeding.",
    "Sent to the wrong participants.",
    "Duplicate request.",
]

REJECTION_REASONS = [
    "Pricing terms not approved.",
    "Missing required legal clause.",
    "Budget not available this quarter.",
    "Incorrect counterparty details.",
    "Requires additional compliance review.",
]

FIRST_NAMES = [
    "Ava", "Liam", "Maya", "Noah", "Zara", "Ethan", "Leah", "Omar",
    "Chloe", "Ravi", "Nina", "Lucas", "Ines", "Kai", "Elena", "Theo",
    "Amara", "Jonah", "Mei", "Diego", "Freya", "Samir", "Hana", "Owen",
]
LAST_NAMES = [
    "Patel", "Nguyen", "Garcia", "Kim", "Okafor", "Rossi", "Silva",
    "Cohen", "Haddad", "Novak", "Larsen", "Tanaka", "Moreau", "Singh",
    "Walsh", "Mendes", "Fischer", "Abara", "Kowalski", "Reyes",
]


class ScaleDataExistsError(Exception):
    """Raised when committed, immutable scale rows already exist.

    Signature and ApprovalDecision rows are append-only (protected by
    triggers), so they cannot be deleted to make room for a fresh run.
    The only clean slate is a database rebuild.
    """

    def __init__(self, count):
        self.count = count
        super().__init__(
            f"{count} committed, immutable scale rows "
            "(Signature/ApprovalDecision) already exist"
        )


def _weighted(rng, pairs):
    """Pick the first element of one (value, weight, ...) tuple."""
    return rng.choices(pairs, weights=[p[1] for p in pairs], k=1)[0]


def _minute(dt):
    return dt.replace(second=0, microsecond=0)


class ScaleGenerator:
    def __init__(self, conn, database, bundles, seed, anchor):
        self.conn = conn
        self.database = database
        self.bundles = bundles
        self.rng = random.Random(seed)
        self.anchor = anchor  # datetime; no generated event is after it
        self.cur = conn.cursor()
        self._ref_cache = {}
        self._role_cache = {}
        self.audit_rows = []
        self.stats = Counter()

    # --------------------------------------------------------
    # Reference / role lookups (by natural key, cached)
    # --------------------------------------------------------
    def ref_id(self, domain, code):
        key = (domain, code)
        if key not in self._ref_cache:
            self.cur.execute(
                """
                SELECT ReferenceDataID FROM ReferenceData
                WHERE DomainName = %s AND Code = %s AND IsActive = TRUE
                """,
                (domain, code),
            )
            row = self.cur.fetchone()
            if row is None:
                raise RuntimeError(
                    f"Missing reference data {domain}/{code}. "
                    "Is the database seeded (010_reference_data.sql)?"
                )
            self._ref_cache[key] = row[0]
        return self._ref_cache[key]

    def role_id(self, role_name):
        if role_name not in self._role_cache:
            self.cur.execute(
                "SELECT RoleID FROM Role WHERE RoleName = %s",
                (role_name,),
            )
            row = self.cur.fetchone()
            if row is None:
                raise RuntimeError(
                    f"Missing Role '{role_name}'. Is 020_sample_data.sql applied?"
                )
            self._role_cache[role_name] = row[0]
        return self._role_cache[role_name]

    # --------------------------------------------------------
    # Count committed, immutable scale rows (Signature /
    # ApprovalDecision). These CANNOT be deleted: the append-only
    # triggers trg_Signature_PreventDelete / trg_ApprovalDecision_
    # PreventDelete forbid it by design. If any exist, a destructive
    # re-run is impossible without a database rebuild, so the caller
    # must be told rather than hitting the trigger wall mid-run.
    # --------------------------------------------------------
    def count_immutable_scale_rows(self):
        self.cur.execute(
            f"""
            SELECT
              (SELECT COUNT(*) FROM Signature s
               JOIN WorkflowParticipant wp ON wp.WorkflowParticipantID = s.WorkflowParticipantID
               JOIN WorkflowStep ws ON ws.WorkflowStepID = wp.WorkflowStepID
               JOIN Workflow w ON w.WorkflowID = ws.WorkflowID
               JOIN Document d ON d.DocumentID = w.DocumentID
               WHERE d.Title LIKE '{DOC_TITLE_PREFIX}%')
            + (SELECT COUNT(*) FROM ApprovalDecision ad
               JOIN WorkflowParticipant wp ON wp.WorkflowParticipantID = ad.WorkflowParticipantID
               JOIN WorkflowStep ws ON ws.WorkflowStepID = wp.WorkflowStepID
               JOIN Workflow w ON w.WorkflowID = ws.WorkflowID
               JOIN Document d ON d.DocumentID = w.DocumentID
               WHERE d.Title LIKE '{DOC_TITLE_PREFIX}%')
            """
        )
        return self.cur.fetchone()[0]

    # --------------------------------------------------------
    # Idempotency: delete previously generated rows only.
    # FK-safe order: leaf action rows -> participants -> steps ->
    # workflows -> versions -> documents -> audit -> userrole ->
    # users. Everything is anchored to the reserved namespace.
    #
    # PRECONDITION: the caller (run()) has already confirmed there
    # are NO committed Signature / ApprovalDecision scale rows, so
    # the two deletes below only ever match zero immutable rows and
    # never trip the append-only triggers.
    # --------------------------------------------------------
    def purge_previous(self):
        self.cur.execute(
            f"""
            DELETE s FROM Signature s
            JOIN WorkflowParticipant wp ON wp.WorkflowParticipantID = s.WorkflowParticipantID
            JOIN WorkflowStep ws ON ws.WorkflowStepID = wp.WorkflowStepID
            JOIN Workflow w ON w.WorkflowID = ws.WorkflowID
            JOIN Document d ON d.DocumentID = w.DocumentID
            WHERE d.Title LIKE '{DOC_TITLE_PREFIX}%'
            """
        )
        self.cur.execute(
            f"""
            DELETE ad FROM ApprovalDecision ad
            JOIN WorkflowParticipant wp ON wp.WorkflowParticipantID = ad.WorkflowParticipantID
            JOIN WorkflowStep ws ON ws.WorkflowStepID = wp.WorkflowStepID
            JOIN Workflow w ON w.WorkflowID = ws.WorkflowID
            JOIN Document d ON d.DocumentID = w.DocumentID
            WHERE d.Title LIKE '{DOC_TITLE_PREFIX}%'
            """
        )
        self.cur.execute(
            f"""
            DELETE wp FROM WorkflowParticipant wp
            JOIN WorkflowStep ws ON ws.WorkflowStepID = wp.WorkflowStepID
            JOIN Workflow w ON w.WorkflowID = ws.WorkflowID
            JOIN Document d ON d.DocumentID = w.DocumentID
            WHERE d.Title LIKE '{DOC_TITLE_PREFIX}%'
            """
        )
        self.cur.execute(
            f"""
            DELETE ws FROM WorkflowStep ws
            JOIN Workflow w ON w.WorkflowID = ws.WorkflowID
            JOIN Document d ON d.DocumentID = w.DocumentID
            WHERE d.Title LIKE '{DOC_TITLE_PREFIX}%'
            """
        )
        self.cur.execute(
            f"""
            DELETE w FROM Workflow w
            JOIN Document d ON d.DocumentID = w.DocumentID
            WHERE d.Title LIKE '{DOC_TITLE_PREFIX}%'
            """
        )
        # Generated audit rows (by transaction-reference prefix).
        self.cur.execute(
            f"DELETE FROM AuditLog WHERE TransactionReference LIKE '{AUDIT_TXN_PREFIX}%'"
        )
        # Versions of generated documents. These are LOCKED; the
        # finalized-delete trigger blocks deleting a LOCKED row, so
        # flip them to CURRENT first (a benign, in-namespace change),
        # then delete.
        self.cur.execute(
            f"""
            UPDATE DocumentVersion dv
            JOIN Document d ON d.DocumentID = dv.DocumentID
            SET dv.CurrentVersionStatusID = %s, dv.LockedDateTime = NULL
            WHERE d.Title LIKE '{DOC_TITLE_PREFIX}%'
            """,
            (self.ref_id("DOCUMENT_VERSION_STATUS", "CURRENT"),),
        )
        self.cur.execute(
            f"""
            DELETE dv FROM DocumentVersion dv
            JOIN Document d ON d.DocumentID = dv.DocumentID
            WHERE d.Title LIKE '{DOC_TITLE_PREFIX}%'
            """
        )
        self.cur.execute(
            f"DELETE FROM Document WHERE Title LIKE '{DOC_TITLE_PREFIX}%'"
        )
        self.cur.execute(
            f"""
            DELETE ur FROM UserRole ur
            JOIN `User` u ON u.UserID = ur.UserID
            WHERE u.Email LIKE '%@{EMAIL_DOMAIN}'
            """
        )
        self.cur.execute(
            f"DELETE FROM `User` WHERE Email LIKE '%@{EMAIL_DOMAIN}'"
        )

    # --------------------------------------------------------
    # One-time generated user pool: per organisation, per role.
    # Returns dict: org_name -> role_name -> list of (user_id, role_id).
    # --------------------------------------------------------
    def create_user_pool(self):
        active = self.ref_id("ACCOUNT_STATUS", "ACTIVE")
        pool = {}
        n = 0
        for org_name, *_ in ORGANIZATIONS:
            pool[org_name] = {}
            for role_name, count in POOL_PER_ORG.items():
                rid = self.role_id(role_name)
                pool[org_name][role_name] = []
                for _ in range(count):
                    n += 1
                    email = f"scaleuser{n:04d}@{EMAIL_DOMAIN}"
                    self.cur.execute(
                        """
                        INSERT INTO `User`
                            (FirstName, LastName, Email,
                             OrganizationalAffiliation, AccountStatusID)
                        VALUES (%s, %s, %s, %s, %s)
                        """,
                        (self.rng.choice(FIRST_NAMES),
                         self.rng.choice(LAST_NAMES),
                         email, org_name, active),
                    )
                    uid = self.cur.lastrowid
                    self.cur.execute(
                        "INSERT INTO UserRole (UserID, RoleID) VALUES (%s, %s)",
                        (uid, rid),
                    )
                    pool[org_name][role_name].append((uid, rid))
        return pool, n

    # --------------------------------------------------------
    # Timing helpers
    # --------------------------------------------------------
    def _step_hours(self, step_type, speed):
        median, sigma, lo, hi, _ = STEP_TIMING[step_type]
        hours = self.rng.lognormvariate(math.log(median), sigma)
        return min(max(hours, lo), hi) * speed

    def _business_time(self, day):
        """A start time during working hours on `day`."""
        return datetime.combine(day, time(self.rng.randint(8, 17),
                                          self.rng.randint(0, 59)))

    def _historical_start(self):
        # Triangular with mode at the newest end: volume grows over time.
        span = HISTORY_DAYS - HISTORY_GAP_DAYS
        offset = self.rng.triangular(0, span, span)
        day = (self.anchor - timedelta(days=HISTORY_DAYS - offset)).date()
        return self._business_time(day)

    def _active_start(self):
        start = self.anchor - timedelta(days=self.rng.uniform(0.5, ACTIVE_WINDOW_DAYS))
        return _minute(start)

    def _audit(self, idx, when, actor, event_type, record_type, record_id,
               prior=None, new=None, reason="Generated scale data."):
        self.audit_rows.append(
            (when, idx, actor, event_type, record_type, record_id,
             prior, new, reason)
        )

    # --------------------------------------------------------
    # Generate one workflow bundle.
    # --------------------------------------------------------
    def create_bundle(self, idx, pool, is_active):
        rng = self.rng

        org_name, _, speed, reject_mul = _weighted(rng, ORGANIZATIONS)
        purpose_code, _, step_types = _weighted(rng, PURPOSES)
        classification = _weighted(rng, CLASSIFICATIONS)[0]
        kind = rng.choice(DOCUMENT_KINDS)

        org_pool = pool[org_name]
        owner_uid, _ = rng.choice(org_pool["Document Owner"])
        actors = [rng.choice(org_pool[ROLE_FOR_STEP[t]]) for t in step_types]

        # ---- outcome and start time ----
        if is_active:
            outcome = "ACTIVE"
            start = self._active_start()
        else:
            weights = []
            for code, weight in HISTORICAL_OUTCOMES:
                if code == "REJECTED":
                    weight = weight * reject_mul if "APPROVAL" in step_types else 0.0
                weights.append(weight)
            outcome = rng.choices(
                [c for c, _ in HISTORICAL_OUTCOMES], weights=weights, k=1
            )[0]
            start = self._historical_start()
        expiration = start + timedelta(days=EXPIRATION_DAYS)

        # ---- simulate the step timeline ----
        timeline = []  # (activation, natural completion, due) per step
        t = start
        for step_type in step_types:
            act = t
            comp = _minute(act + timedelta(hours=self._step_hours(step_type, speed)))
            if comp <= act:
                comp = act + timedelta(minutes=1)
            due = act + timedelta(days=STEP_TIMING[step_type][4])
            timeline.append((act, comp, due))
            t = comp

        # k = index of the step where the workflow stopped; len = all done.
        n_steps = len(step_types)
        if outcome == "COMPLETED":
            k = n_steps
        elif outcome == "REJECTED":
            k = step_types.index("APPROVAL")
        elif outcome in ("CANCELLED", "EXPIRED"):
            k = rng.randrange(n_steps)
        else:  # ACTIVE: in progress at the anchor time
            k = next((i for i, (_, c, _) in enumerate(timeline) if c > self.anchor),
                     n_steps - 1)  # all would be done: last step is stalled

        cancel_at = None
        if outcome == "CANCELLED":
            act_k, comp_k, _ = timeline[k]
            cancel_at = _minute(act_k + (comp_k - act_k) * rng.uniform(0.2, 0.9))
            if cancel_at <= act_k:
                cancel_at = act_k + timedelta(minutes=1)

        # ---- Document + version ----
        self.cur.execute(
            """
            INSERT INTO Document
                (Title, BusinessDescription, OwnerUserID,
                 ClassificationID, LifecycleStatusID)
            VALUES (%s, %s, %s, %s, %s)
            """,
            (f"{DOC_TITLE_PREFIX}{idx:05d} {kind}",
             f"Generated {kind.lower()} for {org_name}.",
             owner_uid,
             self.ref_id("DOCUMENT_CLASSIFICATION", classification),
             self.ref_id("DOCUMENT_STATUS", "ACTIVE")),
        )
        doc_id = self.cur.lastrowid

        self.cur.execute(
            """
            INSERT INTO DocumentVersion
                (DocumentID, VersionNumber, EffectiveInformation,
                 CreatedDateTime, CreatedByUserID,
                 CurrentVersionStatusID, LockedDateTime)
            VALUES (%s, 1, %s, %s, %s, %s, %s)
            """,
            (doc_id, "Generated scale-test version.", start, owner_uid,
             self.ref_id("DOCUMENT_VERSION_STATUS", "LOCKED"), start),
        )
        self.cur.execute(
            "SELECT DocumentVersionID FROM DocumentVersion "
            "WHERE DocumentID = %s AND VersionNumber = 1",
            (doc_id,),
        )
        ver_id = self.cur.fetchone()[0]

        # ---- Workflow (timestamps as the real engine sets them) ----
        completion = None
        if outcome == "COMPLETED":
            completion = timeline[-1][1]
        elif outcome == "EXPIRED":
            completion = expiration
        cancellation_reason = rng.choice(CANCELLATION_REASONS) if outcome == "CANCELLED" else None

        self.cur.execute(
            """
            INSERT INTO Workflow
                (DocumentID, DocumentVersionID, InitiatorUserID,
                 WorkflowPurposeTypeID, WorkflowStatusID,
                 StartDateTime, CompletionDateTime,
                 CancellationDateTime, CancellationReason,
                 ExpirationDateTime)
            VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s)
            """,
            (doc_id, ver_id, owner_uid,
             self.ref_id("WORKFLOW_PURPOSE_TYPE", purpose_code),
             self.ref_id("WORKFLOW_STATUS", outcome),
             start, completion, cancel_at, cancellation_reason, expiration),
        )
        wf_id = self.cur.lastrowid
        rows = 3  # document, version, workflow

        self._audit(idx, start, owner_uid, "WORKFLOW_INITIATED", "Workflow",
                    wf_id, "DRAFT", "ACTIVE")

        # ---- steps, participants, decisions, signatures ----
        last_actor = owner_uid
        for i, step_type in enumerate(step_types):
            act, comp, due = timeline[i]
            uid, rid = actors[i]

            if i < k:
                state = "COMPLETED"
            elif i == k and outcome == "ACTIVE":
                state = "ACTIVE"
            elif i == k and outcome == "REJECTED":
                state = "REJECTED"
            elif i == k:  # CANCELLED / EXPIRED while this step was open
                state = "INTERRUPTED"
            elif outcome == "ACTIVE":
                state = "PENDING"
            else:
                state = "NEVER_STARTED"

            # (step status, participant status, activation, step completion,
            #  participant completion, due)
            if state == "COMPLETED":
                spec = ("COMPLETED", "COMPLETED", act, comp, comp, due)
            elif state == "ACTIVE":
                spec = ("ACTIVE", "ACTIVE", act, None, None, due)
            elif state == "REJECTED":
                spec = ("CANCELLED", "REJECTED", act, None, comp, due)
            elif state == "INTERRUPTED":
                spec = ("CANCELLED", "CANCELLED", act, None, None, due)
            elif state == "PENDING":
                spec = ("PENDING", "PENDING", None, None, None, None)
            else:
                spec = ("CANCELLED", "CANCELLED", None, None, None, None)
            step_status, part_status, s_act, s_comp, p_comp, s_due = spec

            self.cur.execute(
                """
                INSERT INTO WorkflowStep
                    (WorkflowID, SequenceNumber, StepTypeID,
                     RequiredPolicy, StepStatusID,
                     ActivationDateTime, CompletionDateTime, DueDateTime)
                VALUES (%s, %s, %s, 'ALL_REQUIRED', %s, %s, %s, %s)
                """,
                (wf_id, i + 1, self.ref_id("STEP_TYPE", step_type),
                 self.ref_id("STEP_STATUS", step_status), s_act, s_comp, s_due),
            )
            step_id = self.cur.lastrowid

            self.cur.execute(
                """
                INSERT INTO WorkflowParticipant
                    (WorkflowStepID, UserID, RoleID, AssignedActionID,
                     AssignmentStatusID, RequiredFlag,
                     ActivationDateTime, CompletionDateTime, DueDateTime)
                VALUES (%s, %s, %s, %s, %s, TRUE, %s, %s, %s)
                """,
                (step_id, uid, rid, self.ref_id("ASSIGNED_ACTION", step_type),
                 self.ref_id("PARTICIPANT_STATUS", part_status),
                 s_act, p_comp, s_due),
            )
            part_id = self.cur.lastrowid
            rows += 2

            if state == "COMPLETED":
                last_actor = uid
                if step_type == "REVIEW":
                    self._audit(idx, comp, uid, "REVIEW_COMPLETED",
                                "WorkflowParticipant", part_id, "ACTIVE", "COMPLETED")
                elif step_type == "APPROVAL":
                    self.cur.execute(
                        """
                        INSERT INTO ApprovalDecision
                            (WorkflowParticipantID, DecisionValueID,
                             DecisionDateTime, Comments, RejectionReason)
                        VALUES (%s, %s, %s, %s, NULL)
                        """,
                        (part_id, self.ref_id("APPROVAL_DECISION", "APPROVED"),
                         comp, "Generated approval."),
                    )
                    rows += 1
                    self._audit(idx, comp, uid, "APPROVAL_RECORDED",
                                "ApprovalDecision", self.cur.lastrowid, None, "APPROVED")
                else:  # SIGNATURE
                    self.cur.execute(
                        """
                        INSERT INTO Signature
                            (WorkflowParticipantID, DocumentVersionID,
                             SigningDateTime, SignatureStatusID,
                             SignatureMethod, SignatureReference)
                        VALUES (%s, %s, %s, %s, %s, %s)
                        """,
                        (part_id, ver_id, comp,
                         self.ref_id("SIGNATURE_STATUS", "SIGNED"),
                         "TYPED_NAME", f"SCALE-SIG-{idx:05d}"),
                    )
                    rows += 1
                    self._audit(idx, comp, uid, "SIGNATURE_RECORDED",
                                "Signature", self.cur.lastrowid, None, "SIGNED")

                # The workflow moved on to its next step.
                if i < n_steps - 1:
                    self._audit(idx, comp, uid, "WORKFLOW_PROGRESS", "Workflow",
                                wf_id, f"STEP {i + 1}", f"STEP {i + 2}")

            elif state == "REJECTED":
                reason = rng.choice(REJECTION_REASONS)
                self.cur.execute(
                    """
                    INSERT INTO ApprovalDecision
                        (WorkflowParticipantID, DecisionValueID,
                         DecisionDateTime, Comments, RejectionReason)
                    VALUES (%s, %s, %s, %s, %s)
                    """,
                    (part_id, self.ref_id("APPROVAL_DECISION", "REJECTED"),
                     comp, "Generated rejection.", reason),
                )
                rows += 1
                self._audit(idx, comp, uid, "APPROVAL_REJECTED",
                            "ApprovalDecision", self.cur.lastrowid, None, "REJECTED", reason)
                self._audit(idx, comp, uid, "WORKFLOW_REJECTED", "Workflow",
                            wf_id, "ACTIVE", "REJECTED", reason)

        # ---- terminal workflow event ----
        if outcome == "COMPLETED":
            self._audit(idx, completion, last_actor, "WORKFLOW_COMPLETED",
                        "Workflow", wf_id, "ACTIVE", "COMPLETED")
        elif outcome == "CANCELLED":
            self._audit(idx, cancel_at, owner_uid, "WORKFLOW_CANCELLED",
                        "Workflow", wf_id, "ACTIVE", "CANCELLED", cancellation_reason)
        elif outcome == "EXPIRED":
            # System-driven: no human actor.
            self._audit(idx, expiration, None, "WORKFLOW_EXPIRED",
                        "Workflow", wf_id, "ACTIVE", "EXPIRED",
                        "Expiration time reached.")

        self.stats[f"outcome:{outcome}"] += 1
        self.stats[f"purpose:{purpose_code}"] += 1
        self.stats[f"org:{org_name}"] += 1
        return rows

    # --------------------------------------------------------
    # Audit rows are written last, sorted by event time, so that
    # AuditLogID order follows time order (as in a live system).
    # --------------------------------------------------------
    def flush_audit(self, chunk=2000):
        self.audit_rows.sort(key=lambda r: (r[0], r[1]))
        seq = Counter()
        params = []
        for when, idx, actor, event_type, record_type, record_id, prior, new, reason in self.audit_rows:
            seq[idx] += 1
            params.append((
                actor, when, event_type, record_type, record_id,
                f"{AUDIT_TXN_PREFIX}{idx:05d}-{seq[idx]:02d}",
                prior, new, reason,
            ))
        sql = """
            INSERT INTO AuditLog
                (ActorUserID, EventDateTime, EventType, AffectedRecordType,
                 AffectedRecordID, TransactionReference,
                 PriorValueContext, NewValueContext, ChangeReason)
            VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s)
        """
        for start in range(0, len(params), chunk):
            self.cur.executemany(sql, params[start:start + chunk])
        return len(params)

    def run(self, progress_every=1000):
        # Rerun safety: committed Signature / ApprovalDecision scale rows
        # are immutable (append-only triggers), so a destructive re-run
        # cannot purge them. Refuse with a clear message instead of
        # failing mid-transaction on the trigger.
        immutable = self.count_immutable_scale_rows()
        if immutable > 0:
            raise ScaleDataExistsError(immutable)

        self.purge_previous()
        pool, users = self.create_user_pool()
        pool_rows = users * 2  # user + userrole each
        total = pool_rows

        n_active = round(self.bundles * ACTIVE_SHARE)
        plan = [True] * n_active + [False] * (self.bundles - n_active)
        self.rng.shuffle(plan)

        for idx, is_active in enumerate(plan, start=1):
            total += self.create_bundle(idx, pool, is_active)
            if progress_every and idx % progress_every == 0:
                print(f"  ... {idx}/{self.bundles} bundles", file=sys.stderr)

        audit = self.flush_audit()
        total += audit
        self.stats["audit_rows"] = audit
        return total, pool_rows


def load_db_config():
    env_path = Path(__file__).resolve().parents[3] / "build" / ".env"
    load_dotenv(dotenv_path=env_path)
    host = os.getenv("DB_HOST", "127.0.0.1")
    port = int(os.getenv("DB_PORT", "3306"))
    user = os.getenv("DB_ADMIN_USER")
    password = os.getenv("DB_ADMIN_PASSWORD")
    if not user or not password:
        print(
            f"ERROR: DB_ADMIN_USER / DB_ADMIN_PASSWORD not found. "
            f"Expected build/.env at: {env_path}",
            file=sys.stderr,
        )
        sys.exit(1)
    return host, port, user, password


def print_summary(gen, total, pool_rows, bundles):
    s = gen.stats
    print(f"  rows: ~{total} ({pool_rows} user/role rows, "
          f"{s['audit_rows']} audit rows, {bundles} workflows)")
    for prefix in ("outcome", "purpose", "org"):
        parts = sorted((k.split(":", 1)[1], v) for k, v in s.items()
                       if k.startswith(prefix + ":"))
        print(f"  {prefix:8}: " + ", ".join(f"{k}={v}" for k, v in parts))


def main():
    parser = argparse.ArgumentParser(
        description="Generate reproducible, realistic scale-test workflow data."
    )
    parser.add_argument(
        "--database", required=True,
        help="Target database name (already built and seeded).",
    )
    parser.add_argument(
        "--bundles", type=int, default=DEFAULT_BUNDLES,
        help=f"Number of workflows to generate (default {DEFAULT_BUNDLES}).",
    )
    parser.add_argument(
        "--seed", type=int, default=DEFAULT_SEED,
        help=f"Random seed (default {DEFAULT_SEED}). Same seed + anchor = same data.",
    )
    parser.add_argument(
        "--anchor-date", type=date.fromisoformat, default=None,
        help="Generated history ends at this date (YYYY-MM-DD; default today). "
             "Must not be in the future.",
    )
    parser.add_argument(
        "--dry-run", action="store_true",
        help="Generate inside a transaction, report counts, then ROLL BACK.",
    )
    args = parser.parse_args()

    anchor_day = args.anchor_date or date.today()
    if anchor_day > date.today():
        print("ERROR: --anchor-date may not be in the future.", file=sys.stderr)
        sys.exit(1)
    anchor = datetime.combine(anchor_day, time(0, 0))

    host, port, user, password = load_db_config()

    conn = mysql.connector.connect(
        host=host, port=port, user=user, password=password,
        database=args.database, autocommit=False,
    )
    try:
        gen = ScaleGenerator(conn, args.database, args.bundles, args.seed, anchor)
        try:
            total, pool_rows = gen.run()
        except ScaleDataExistsError as exists:
            conn.rollback()
            print(
                "REFUSED: this database already contains "
                f"{exists.count} committed, immutable scale rows "
                "(Signature/ApprovalDecision).\n"
                "These are append-only (protected by triggers) and cannot "
                "be deleted to make room for a fresh run.\n"
                "To regenerate from a clean slate, rebuild the database "
                "(re-run the build so the schema+seed are recreated), then "
                "run this generator once.\n"
                "No changes were made.",
                file=sys.stderr,
            )
            sys.exit(2)

        if args.dry_run:
            conn.rollback()
            print(f"[DRY RUN] seed={args.seed} anchor={anchor_day}. Rolled back.")
        else:
            conn.commit()
            print(f"SUCCESS: seed={args.seed} anchor={anchor_day}. Committed.")
        print_summary(gen, total, pool_rows, args.bundles)
    except Exception as exc:
        conn.rollback()
        print(f"ERROR: generation failed and was rolled back: {exc}",
              file=sys.stderr)
        sys.exit(1)
    finally:
        conn.close()


if __name__ == "__main__":
    main()
