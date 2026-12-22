// The public privacy and support pages.
import { describe, expect, it } from "vitest";
import worker, { type Env } from "../src/index";

const get = (path: string, env: Partial<Env> = {}) =>
  worker.fetch(new Request(`https://wait.test${path}`), env as Env);

describe("public pages", () => {
  it("serves the privacy policy without signing in", async () => {
    const response = await get("/privacy");
    expect(response.status).toBe(200);
    expect(response.headers.get("content-type")).toContain("text/html");
    const html = await response.text();
    expect(html).toContain("privacy policy");
    expect(html).toContain("Anthropic");
    expect(html).toContain("Delete your account");
    expect(html).toContain("erased for good");
  });

  it("shows the support email from the secret, escaped", async () => {
    const html = await (await get("/support", { SUPPORT_EMAIL: "help@example.com" })).text();
    expect(html).toContain('href="mailto:help@example.com"');
  });

  it("never shows a bad or missing email", async () => {
    const missing = await (await get("/support")).text();
    expect(missing).not.toContain("mailto:");
    const bad = await (await get("/support", { SUPPORT_EMAIL: '"><script>x</script>@a.b' })).text();
    expect(bad).not.toContain("<script>");
    expect(bad).not.toContain("mailto:");
  });

  it("only answers GET", async () => {
    const response = await worker.fetch(new Request("https://wait.test/privacy", { method: "POST" }), {} as Env);
    expect(response.status).not.toBe(200);
  });
});
