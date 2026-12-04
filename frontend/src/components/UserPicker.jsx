import { useEffect, useState } from "react";
import { getUser } from "../api";

/**
 * Simulated sign-in. Authentication is out of scope for the project,
 * so the GUI acts as whichever UserID is entered here; every action
 * is still authorised by the database for that user.
 */
export default function UserPicker({ userId, onChange }) {
  const [draft, setDraft] = useState(userId ? String(userId) : "");
  const [user, setUser] = useState(null);
  const [error, setError] = useState("");

  useEffect(() => { setDraft(userId ? String(userId) : ""); }, [userId]);

  useEffect(() => {
    let alive = true;
    setUser(null);
    setError("");
    if (!userId) return undefined;
    getUser(userId)
      .then((u) => { if (alive) setUser(u); })
      .catch((e) => { if (alive) setError(e.message); });
    return () => { alive = false; };
  }, [userId]);

  // Applied as you type, so the ID in the box and the name shown under
  // it always refer to the same user.
  function change(text) {
    setDraft(text);
    const id = Number.parseInt(text, 10);
    onChange(Number.isInteger(id) && id > 0 ? id : null);
  }

  return (
    <form className="user-picker" onSubmit={(e) => e.preventDefault()}>
      <label htmlFor="acting-user">Acting as user ID</label>
      <div className="user-picker-row">
        <input
          id="acting-user"
          type="number"
          min="1"
          value={draft}
          onChange={(e) => change(e.target.value)}
          placeholder="e.g. 1"
        />
      </div>
      <small className={error ? "field-error" : "muted"}>
        {error
          ? error
          : user
            ? `${user.name}${user.roles.length ? ` - ${user.roles.join(", ")}` : ""}${user.accountStatus !== "ACTIVE" ? ` (${user.accountStatus})` : ""}`
            : "No user selected"}
      </small>
    </form>
  );
}
