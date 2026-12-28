// Gone means gone (51): what someone deleted is erased for good about a week later, on
// the server as on the phone. The week lets their other phones and friends' phones hear
// about the delete first. Runs once an hour from the cron.

import { ACTIVITY_DAYS } from "./activity";

/** How long a delete is kept so other phones hear about it. */
export const ERASE_DAYS = 7;
const DAY = 24 * 60 * 60 * 1000;

type SweepEnv = { DB: D1Database };

export function eraseStatements(env: SweepEnv, now: Date): D1PreparedStatement[] {
  const cutoff = new Date(now.getTime() - ERASE_DAYS * DAY).toISOString();
  const goneGroups = "SELECT id FROM share_group WHERE deleted_at IS NOT NULL AND deleted_at < ?1";
  return [
    env.DB.prepare(`DELETE FROM item_event WHERE item_id IN (SELECT id FROM item WHERE deleted_at IS NOT NULL AND deleted_at < ?1)`).bind(cutoff),
    env.DB.prepare("DELETE FROM item WHERE deleted_at IS NOT NULL AND deleted_at < ?1").bind(cutoff),
    env.DB.prepare("DELETE FROM record WHERE deleted_at IS NOT NULL AND deleted_at < ?1").bind(cutoff),
    // Shared lists and events cancelled a week ago: everything about them.
    ...["share_row", "share_member", "share_nudge", "share_heading"].map((table) =>
      env.DB.prepare(`DELETE FROM ${table} WHERE group_id IN (${goneGroups})`).bind(cutoff)),
    env.DB.prepare(`DELETE FROM share_group WHERE id IN (${goneGroups})`).bind(cutoff),
    // Things deleted from a shared list that's still going.
    env.DB.prepare("DELETE FROM share_row WHERE deleted_at IS NOT NULL AND deleted_at < ?1").bind(cutoff),
    // The bell's history keeps 30 days (activity.ts).
    env.DB.prepare("DELETE FROM activity WHERE at < ?1")
      .bind(new Date(now.getTime() - ACTIVITY_DAYS * DAY).toISOString()),
  ];
}

export async function eraseDeleted(env: SweepEnv, now = new Date()): Promise<void> {
  if (now.getUTCMinutes() !== 30) return;
  await env.DB.batch(eraseStatements(env, now));
}
