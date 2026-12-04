# Dashboard base frame

Minimal Vite/React shell wired to the existing FastAPI dashboard/grid endpoints.

## Run

```bash
npm install
cp .env.example .env
npm run dev
```

Keep FastAPI running separately:

```bash
uvicorn app.main:app --reload
```

Open http://127.0.0.1:5173

## FastAPI CORS

Add once after creating `app = FastAPI(...)`:

```python
from fastapi.middleware.cors import CORSMiddleware

app.add_middleware(
    CORSMiddleware,
    allow_origins=["http://127.0.0.1:5173", "http://localhost:5173"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)
```

Current frame:
- `/api/dashboard/daily` metric cards
- metric click applies returned `drilldown`
- `/api/workflows` keyset-paged grid
- `/api/workflows/count` separate total
- status/purpose/title/owner/start-date filters
- load-more using `nextCursor`
- loading/error/empty states

## Metadata-driven actions and forms

Nothing below hard-codes a list of values, a form layout or an action rule.

| GUI piece | Driven by |
|---|---|
| Status / Purpose filter options | `GET /api/indicators/WORKFLOW_STATUS`, `WORKFLOW_PURPOSE_TYPE` |
| "Acting as user ID" (header) | `GET /api/users/:id` (simulated sign-in; stored in localStorage) |
| Workflow action buttons in the detail drawer | `GET /api/workflows/:id/actions?userId=` → `sp_get_allowed_workflow_transitions` (label, order, reason box + label, confirm step all from `WorkflowStatusTransition`) |
| Running an action | `POST /api/workflows/:id/actions/:transitionCode` (service re-checks the same metadata, then calls the protected procedure) |
| "My assignments" | `GET /api/workflows/:id/assignments?userId=` |
| Approval / signature forms | `MetadataForm` → `GET /api/screens/:screenCode` + `/api/indicators/:name` for drop-downs |
| Form validation messages | `POST /api/screens/:screenCode/validate` → `fn_validate_screen_field` |

Components: `IndicatorSelect` (generic drop-down), `MetadataForm` (generic form),
`WorkflowActionsPanel`, `UserPicker`.

### Demo: new option without a code change

```sql
INSERT INTO ReferenceData (DomainName, Code, DisplayName, Description, DisplayOrder)
VALUES ('SIGNATURE_METHOD', 'DRAWN', 'Drawn Signature', 'Signer draws a signature.', 20);
```

Refresh the browser and open a signature assignment: "Drawn Signature" is in the
Signature Method drop-down and passes validation. No React, JavaScript or
endpoint change.

### Demo: actions follow the acting user

1. Open an ACTIVE workflow from the grid.
2. Click "act as" next to its owner: **Cancel Workflow** appears with a
   required *Cancellation Reason* box and a confirm step.
3. Click "act as" next to an approver with an active assignment: the
   **Record Approval Decision** form and **Reject Approval** appear instead.
