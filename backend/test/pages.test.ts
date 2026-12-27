// The public privacy and support pages.
import { describe, expect, it } from "vitest";
import worker, { type Env } from "../src/index";
import { makeD1 } from "./d1";
import { sendSupportMessage } from "../src/pages";
import type { PushMessage } from "../src/push";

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

  describe("contact form", () => {
    const good = { first_name: "Ana", last_name: "Ruiz", email: " Ana@Example.com ", topic: "An idea", message: "Dark mode please" };
    const send = (db: D1Database, fields: Record<string, string>, pushes: { ids: string[]; m: PushMessage }[] = []) =>
      sendSupportMessage(
        new Request("https://wait.test/support", { method: "POST", body: new URLSearchParams(fields) }),
        { DB: db },
        async (_env, ids, m) => { pushes.push({ ids, m }); },
      );
    const saved = async (db: D1Database) =>
      (await db.prepare("SELECT first_name, email, topic, message FROM support_message").all()).results;

    it("shows the form, hours and reply time", async () => {
      const html = await (await get("/support")).text();
      expect(html).toContain('<form class="contact" method="post" action="/support">');
      expect(html).toContain("9 AM to 5 PM Central");
      expect(html).toContain("Within 48 hours");
    });

    it("saves a message and tells the owner", async () => {
      const db = makeD1();
      await db.prepare("INSERT INTO account (id, apple_sub, created_at, name) VALUES ('owner', 's', '2026-01-01', 'Cat')").run();
      const pushes: { ids: string[]; m: PushMessage }[] = [];
      const response = await send(db, good, pushes);
      expect(response.status).toBe(200);
      expect(await response.text()).toContain("Thanks, we got it.");
      expect(await saved(db)).toEqual([{ first_name: "Ana", email: "ana@example.com", topic: "An idea", message: "Dark mode please" }]);
      expect(pushes).toEqual([{ ids: ["owner"], m: { title: "Support: An idea", body: "Ana wrote in. Check the support messages." } }]);
    });

    it("keeps what they typed when something is missing, escaped", async () => {
      const db = makeD1();
      const response = await send(db, { ...good, email: "nope", message: "<b>hi</b>" });
      expect(response.status).toBe(400);
      const html = await response.text();
      expect(html).toContain("look right. Check it for a typo");
      expect(html).toContain("&#60;b&#62;hi&#60;/b&#62;");
      expect(html).not.toContain("<b>hi</b>");
      expect(await saved(db)).toEqual([]);
    });

    it("drops bots and slows down floods", async () => {
      const db = makeD1();
      expect((await send(db, { ...good, website: "spam.biz" })).status).toBe(200);
      expect(await saved(db)).toEqual([]);
      for (let i = 0; i < 5; i++) expect((await send(db, good)).status).toBe(200);
      expect((await send(db, good)).status).toBe(400);
      expect((await saved(db)).length).toBe(5);
    });

    it("is routed from POST /support", async () => {
      const db = makeD1();
      const response = await worker.fetch(
        new Request("https://wait.test/support", { method: "POST", body: new URLSearchParams({ ...good, website: "x" }) }),
        { DB: db } as Env,
      );
      expect(response.status).toBe(200);
    });
  });

  it("mentions the waitlist in the privacy policy", async () => {
    const html = await (await get("/privacy")).text();
    expect(html).toContain("Android waitlist");
    expect(html).toContain("Messages to support");
  });
});
