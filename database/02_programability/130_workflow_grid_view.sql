-- ============================================================
-- File:
-- database/02_programability/130_workflow_grid_view.sql
--
-- Purpose:
--   Provide a one-row-per-workflow operational read model
--   for the server-side paged grid.
--
-- Important:
--   This view does NOT perform pagination.
--
--   The application service applies:
--       WHERE filters
--       keyset cursor
--       ORDER BY
--       LIMIT
--
--   Keeping pagination outside the view allows one grid
--   contract to support filtering and dashboard drill-down.
-- ============================================================


CREATE OR REPLACE VIEW vw_WorkflowGrid AS

SELECT
    -- --------------------------------------------------------
    -- Stable business/grid identifiers
    -- --------------------------------------------------------

    w.WorkflowID,

    w.DocumentID,

    w.DocumentVersionID,


    -- --------------------------------------------------------
    -- Document information
    -- --------------------------------------------------------

    d.Title
        AS DocumentTitle,

    d.OwnerUserID,

    CONCAT(
        owner_user.FirstName,
        ' ',
        owner_user.LastName
    ) AS OwnerName,


    -- --------------------------------------------------------
    -- Initiator
    -- --------------------------------------------------------

    w.InitiatorUserID,

    CONCAT(
        initiator.FirstName,
        ' ',
        initiator.LastName
    ) AS InitiatorName,


    -- --------------------------------------------------------
    -- Purpose
    --
    -- Include both ID and code/display form.
    --
    -- ID is useful for efficient service filtering.
    -- Code/display values are useful for the GUI.
    -- --------------------------------------------------------

    w.WorkflowPurposeTypeID,

    purpose.Code
        AS WorkflowPurposeCode,

    purpose.DisplayName
        AS WorkflowPurposeName,


    -- --------------------------------------------------------
    -- Status
    -- --------------------------------------------------------

    w.WorkflowStatusID,

    workflow_status.Code
        AS WorkflowStatusCode,

    workflow_status.DisplayName
        AS WorkflowStatusName,


    -- --------------------------------------------------------
    -- Lifecycle timestamps
    -- --------------------------------------------------------

    w.StartDateTime,

    w.ExpirationDateTime,

    w.CompletionDateTime,

    w.CancellationDateTime,

    w.CancellationReason


FROM Workflow w


JOIN Document d
    ON d.DocumentID = w.DocumentID


JOIN `User` owner_user
    ON owner_user.UserID = d.OwnerUserID


JOIN `User` initiator
    ON initiator.UserID = w.InitiatorUserID


JOIN ReferenceData purpose
    ON purpose.ReferenceDataID =
       w.WorkflowPurposeTypeID


JOIN ReferenceData workflow_status
    ON workflow_status.ReferenceDataID =
       w.WorkflowStatusID;