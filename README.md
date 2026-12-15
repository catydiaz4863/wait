# wait.

*For everything you swore you'd remember.*

A personal iPhone app that brings my plans, tasks, and loose ends to me, and asks one question: **did it happen?**

[![CI](https://github.com/catydiaz4863/wait/actions/workflows/ci.yml/badge.svg)](https://github.com/catydiaz4863/wait/actions/workflows/ci.yml)

Every push is checked on GitHub: the app is built for the Simulator and every iOS test runs, and the backend is type-checked and tested ([`.github/workflows/ci.yml`](.github/workflows/ci.yml)). Green means it compiles and the tests pass before anyone pulls.

| Folder | What |
|---|---|
| [`docs/`](docs/) | **[What wait. does: every feature, in plain words](docs/OVERVIEW.md)**, [product requirements](docs/PRD.md) and [roadmap](docs/ROADMAP.md) |
| [`ios/`](ios/) | Native SwiftUI app. Setup, updates and tests: [`ios/README.md`](ios/README.md) |
| [`backend/`](backend/) | Cloudflare Worker (TypeScript). Setup: [`backend/README.md`](backend/README.md) |
