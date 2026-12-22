// Gone means gone (51): deletes are erased for good a week later; nothing else is.
import { beforeEach, describe, expect, it } from "vitest";
import { eraseDeleted, eraseStatements } from "../src/sweep";
import { makeD1 } from "./d1";

let DB: D1Database;
const now = new Date("2026-12-22T10:30:00.000Z");
const daysAgo = (n: number) => new Date(now.getTime() - n * 86_400_000).toISOString();
const count = async (sql: string) => (await DB.prepare(sql).first<{ n: number }>())!.n;

beforeEach(() => {
  DB = makeD1();
});

describe("erasing deletes", () => {
  it("erases what was deleted over a week ago, keeps the rest", async () => {
    const record = (id: string, deleted: string | null) =>
      DB.prepare("INSERT INTO record (kind, id, data, updated_at, deleted_at, rev, account_id) VALUES ('listEntry', ?1, '{}', ?2, ?3, 1, 'cat')")
        .bind(id, daysAgo(30), deleted).run();
    await record("old-delete", daysAgo(8));
    await record("new-delete", daysAgo(2));
    await record("kept", null);
    const item = (id: string, deleted: string | null) =>
      DB.prepare("INSERT INTO item (id, data, updated_at, deleted_at, rev) VALUES (?1, '{}', ?2, ?3, 1)").bind(id, daysAgo(30), deleted).run();
    await item("old-item", daysAgo(10));
    await item("live-item", null);
    await DB.prepare("INSERT INTO item_event (id, item_id, data, rev) VALUES ('e1', 'old-item', '{}', 1), ('e2', 'live-item', '{}', 1)").run();

    await DB.prepare("INSERT INTO share_group (id, kind, created_by, created_at, rev, deleted_at) VALUES ('gone', 'list', 'cat', ?1, 1, ?2), ('going', 'list', 'cat', ?1, 1, NULL)")
      .bind(daysAgo(40), daysAgo(9)).run();
    await DB.prepare("INSERT INTO share_member (group_id, account_id, status, invited_by, updated_at, rev) VALUES ('gone', 'angel', 'going', 'cat', ?1, 1), ('going', 'angel', 'going', 'cat', ?1, 1)")
      .bind(daysAgo(40)).run();
    const row = (id: string, group: string, deleted: string | null) =>
      DB.prepare("INSERT INTO share_row (kind, id, group_id, data, updated_at, deleted_at, rev) VALUES ('listEntry', ?1, ?2, '{}', ?3, ?4, 1)")
        .bind(id, group, daysAgo(30), deleted).run();
    await row("in-gone", "gone", null);
    await row("eggs-deleted", "going", daysAgo(8));
    await row("milk", "going", null);

    // Only at half past: nothing happens the rest of the hour.
    await eraseDeleted({ DB }, new Date("2026-12-22T10:31:00.000Z"));
    expect(await count("SELECT COUNT(*) AS n FROM record")).toBe(3);

    await eraseDeleted({ DB }, now);
    expect((await DB.prepare("SELECT id FROM record ORDER BY id").all<{ id: string }>()).results.map((r) => r.id)).toEqual(["kept", "new-delete"]);
    expect((await DB.prepare("SELECT id FROM item").all<{ id: string }>()).results.map((r) => r.id)).toEqual(["live-item"]);
    expect((await DB.prepare("SELECT id FROM item_event").all<{ id: string }>()).results.map((r) => r.id)).toEqual(["e2"]);
    expect((await DB.prepare("SELECT id FROM share_group").all<{ id: string }>()).results.map((r) => r.id)).toEqual(["going"]);
    expect(await count("SELECT COUNT(*) AS n FROM share_member WHERE group_id = 'gone'")).toBe(0);
    expect((await DB.prepare("SELECT id FROM share_row").all<{ id: string }>()).results.map((r) => r.id)).toEqual(["milk"]);
    expect(eraseStatements({ DB }, now).length).toBeGreaterThan(0);
  });
});
