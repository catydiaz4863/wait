# wait. — backend

A Cloudflare Worker in TypeScript, plus a D1 database. It's a private backup and sync server for the app.

| Route | Auth | What it does |
|---|---|---|
| `GET /health` | no | `{"app":"wait.","ok":true}` |
| `POST /v1/sync` | token | Push changes, pull everything newer than a cursor. The newest edit wins. |
| `GET /v1/export` | token | Every item and event as JSON |

## Setup (once)

```bash
cd backend
```
```bash
npm install
```
```bash
npx wrangler login
```

### Database (M3)

1. Create the database:
   ```bash
   npx wrangler d1 create wait-db
   ```
   If it offers to add the binding to `wrangler.jsonc`, say **no**. Instead, copy the `database_id` it prints into `wrangler.jsonc` in place of `REPLACE_WITH_YOUR_DATABASE_ID`.
2. Create the tables:
   ```bash
   npx wrangler d1 migrations apply wait-db --remote
   ```
3. Make a token and keep it somewhere safe, like your password manager:
   ```bash
   openssl rand -hex 32
   ```
4. Give it to the Worker by pasting it when asked:
   ```bash
   npx wrangler secret put API_TOKEN
   ```

## Deploy

```bash
npm run deploy
```

Wrangler prints a URL like `https://wait-backend.<your-subdomain>.workers.dev`. Paste that URL and the token into the app under **Settings (gear) → Cloud backup**.

Without the token, every `/v1/` route answers 401, and it does the same if the token is shorter than 32 characters.

## Local testing

```bash
echo 'API_TOKEN="test-token-0123456789abcdef0123456789abcdef"' > .dev.vars
```
```bash
npx wrangler d1 migrations apply wait-db --local
```
```bash
npm run dev
```

- `npm run typecheck`: TypeScript check

## Schema changes

Add a new numbered file in `migrations/`, never edit one that's been applied. Then run `npx wrangler d1 migrations apply wait-db --remote`.
