-- Spend guard: what AI calls cost per UTC day, in millionths of a dollar.
CREATE TABLE spend (
  day TEXT PRIMARY KEY,          -- YYYY-MM-DD (UTC)
  micro_usd INTEGER NOT NULL DEFAULT 0,
  calls INTEGER NOT NULL DEFAULT 0
);
