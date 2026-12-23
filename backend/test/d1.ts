/// <reference types="node" />
// A small stand-in for Cloudflare D1 over Node's built-in SQLite, with every
// migration applied, so routes can be tested against real SQL.
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { DatabaseSync } from "node:sqlite";

type Value = string | number | null;

class Statement {
  constructor(private db: DatabaseSync, readonly sql: string, readonly args: Value[] = []) {}
  bind(...args: unknown[]): Statement {
    return new Statement(this.db, this.sql, args.map((a) => (a === undefined ? null : (a as Value))));
  }
  async first<T>(column?: string): Promise<T | null> {
    const row = this.db.prepare(this.sql).get(...this.args) as Record<string, unknown> | undefined;
    if (!row) return null;
    return (column ? row[column] : row) as T;
  }
  async all<T>(): Promise<{ results: T[] }> {
    return { results: this.db.prepare(this.sql).all(...this.args) as T[] };
  }
  async run() {
    return this.exec();
  }
  exec() {
    const result = this.db.prepare(this.sql).run(...this.args);
    return { results: [], meta: { changes: Number(result.changes) } };
  }
}

export function makeD1(): D1Database {
  const db = new DatabaseSync(":memory:");
  // Works under vitest and as a plain script (scripts/model-check.ts).
  const folder = fileURLToPath(new URL("../migrations", import.meta.url).href);
  for (const file of readdirSync(folder).filter((f) => f.endsWith(".sql")).sort()) {
    db.exec(readFileSync(join(folder, file), "utf8"));
  }
  return {
    prepare: (sql: string) => new Statement(db, sql),
    batch: async (statements: Statement[]) => {
      db.exec("BEGIN");
      try {
        const results = statements.map((s) => s.exec());
        db.exec("COMMIT");
        return results;
      } catch (error) {
        db.exec("ROLLBACK");
        throw error;
      }
    },
  } as unknown as D1Database;
}
