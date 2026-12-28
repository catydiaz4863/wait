import { fileURLToPath } from "node:url";
import { defineConfig } from "vitest/config";

// The Worker's runtime modules (cloudflare:workers) don't exist under Node:
// tests get a small stand-in (test/cloudflare-workers.ts).
export default defineConfig({
  resolve: {
    alias: { "cloudflare:workers": fileURLToPath(new URL("./test/cloudflare-workers.ts", import.meta.url)) },
  },
});
