// The public privacy and support pages.
import { describe, expect, it } from "vitest";
import worker, { type Env } from "../src/index";
import { makeD1 } from "./d1";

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

  describe("Android waitlist", () => {
    const post = (db: D1Database, fields: Record<string, string>) =>
      worker.fetch(
        new Request("https://wait.test/waitlist", { method: "POST", body: new URLSearchParams(fields) }),
        { DB: db } as Env,
      );
    const emails = async (db: D1Database) =>
      (await db.prepare("SELECT email FROM android_waitlist").all<{ email: string }>()).results.map((r) => r.email);

    it("keeps a good email once, lower-cased", async () => {
      const db = makeD1();
      expect((await post(db, { email: " Ana@Example.com " })).status).toBe(200);
      expect((await post(db, { email: "ana@example.com" })).status).toBe(200);
      expect(await emails(db)).toEqual(["ana@example.com"]);
    });

    it("turns away a bad email and keeps nothing", async () => {
      const db = makeD1();
      const response = await post(db, { email: "<script>@x" });
      expect(response.status).toBe(400);
      expect(await response.text()).not.toContain("<script>");
      expect(await emails(db)).toEqual([]);
    });

    it("quietly drops bots that fill the hidden field", async () => {
      const db = makeD1();
      expect((await post(db, { email: "bot@example.com", website: "spam.biz" })).status).toBe(200);
      expect(await emails(db)).toEqual([]);
    });
  });

  it("mentions the waitlist in the privacy policy", async () => {
    expect(await (await get("/privacy")).text()).toContain("Android waitlist");
  });
});
