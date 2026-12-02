import Dashboard from "./components/Dashboard";

export default function App() {
  return (
    <main className="app-shell">
      <header className="app-header">
        <p className="eyebrow">Digital Document Workflow & E-Signing Portal</p>
        <h1>Workflow Operations Dashboard</h1>
        <p className="subtitle">
          Monitor daily workflow activity and drill directly into the matching records.
        </p>
      </header>
      <Dashboard />
    </main>
  );
}
