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
- status/title/owner/start-date filters
- load-more using `nextCursor`
- loading/error/empty states
