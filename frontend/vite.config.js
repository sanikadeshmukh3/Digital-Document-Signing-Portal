import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";

export default defineConfig({
  plugins: [react()],
  server: {
    port: 5173,
    // WSL running a project under /mnt/c does not receive file-change
    // events for edits made from Windows, so poll instead.
    watch: { usePolling: true, interval: 300 },
  },
});
