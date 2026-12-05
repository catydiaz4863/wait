# wait. — backend

Cloudflare Worker in TypeScript. For M0 it only answers `GET /health`.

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

## Deploy

```bash
npm run deploy
```

Wrangler prints a URL like `https://wait-backend.<your-subdomain>.workers.dev`. Open `/health` on it and you should see `{"app":"wait.","ok":true}`.

## Other commands

- `npm run dev`: run locally at http://localhost:8787
- `npm run typecheck`: TypeScript check
