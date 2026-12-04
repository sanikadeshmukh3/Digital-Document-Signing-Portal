import { useState } from "react";
import Dashboard from "./components/Dashboard";
import UserPicker from "./components/UserPicker";

const USER_KEY = "portal.actingUserId";

function storedUserId() {
  const id = Number.parseInt(window.localStorage.getItem(USER_KEY) || "", 10);
  return Number.isInteger(id) && id > 0 ? id : null;
}

export default function App() {
  const [currentUserId, setCurrentUserId] = useState(storedUserId);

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
          <h1>Workflow Operations Dashboard</h1>
          <p className="subtitle">
            Monitor daily workflow activity and drill directly into the matching records.
          </p>
        </div>
        <UserPicker userId={currentUserId} onChange={changeUser} />
      </header>
      <Dashboard currentUserId={currentUserId} onActAs={changeUser} />
    </main>
  );
}
