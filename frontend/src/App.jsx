import { useState } from "react";
import AuditTrail from "./components/AuditTrail";
import Dashboard from "./components/Dashboard";
import UserPicker from "./components/UserPicker";

const USER_KEY = "portal.actingUserId";

const VIEWS = {
  operations: {
    title: "Workflow Operations Dashboard",
    subtitle: "Monitor daily workflow activity and drill directly into the matching records.",
  },
  audit: {
    title: "Audit Trail",
    subtitle: "Search every recorded change to documents and workflows, see one record's full timeline, and view it as of any past moment.",
  },
};

function storedUserId() {
  const id = Number.parseInt(window.localStorage.getItem(USER_KEY) || "", 10);
  return Number.isInteger(id) && id > 0 ? id : null;
}

export default function App() {
  const [currentUserId, setCurrentUserId] = useState(storedUserId);
  const [view, setView] = useState("operations");

  function changeUser(id) {
    setCurrentUserId(id);
    if (id) window.localStorage.setItem(USER_KEY, String(id));
    else window.localStorage.removeItem(USER_KEY);
  }

  return (
    <main className="app-shell">
      <header className="app-header">
        <div>
          <p className="eyebrow">Digital Document Workflow & E-Signing Portal</p>
          <h1>{VIEWS[view].title}</h1>
          <p className="subtitle">{VIEWS[view].subtitle}</p>
          <nav className="view-tabs" aria-label="Screens">
            <button
              type="button"
              className={`view-tab ${view === "operations" ? "view-tab--active" : ""}`}
              onClick={() => setView("operations")}
            >
              Operations
            </button>
            <button
              type="button"
              className={`view-tab ${view === "audit" ? "view-tab--active" : ""}`}
              onClick={() => setView("audit")}
            >
              Audit Trail
            </button>
          </nav>
        </div>
        <UserPicker userId={currentUserId} onChange={changeUser} />
      </header>
      {view === "operations"
        ? <Dashboard currentUserId={currentUserId} onActAs={changeUser} />
        : <AuditTrail />}
    </main>
  );
}
