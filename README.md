# wait.

*For everything you swore you'd remember.*

A personal iPhone app that brings my plans, tasks, and loose ends to me, and asks one question: **did it happen?**

[![iOS](https://github.com/catydiaz4863/wait/actions/workflows/ios.yml/badge.svg)](https://github.com/catydiaz4863/wait/actions/workflows/ios.yml) [![Backend](https://github.com/catydiaz4863/wait/actions/workflows/backend.yml/badge.svg)](https://github.com/catydiaz4863/wait/actions/workflows/backend.yml)

Every pull request is checked on GitHub, and so is each merge. A change to `ios/` builds the app for the Simulator and runs every iOS test ([`.github/workflows/ios.yml`](.github/workflows/ios.yml)). A change to `backend/`, which includes the website, type-checks and tests the backend ([`.github/workflows/backend.yml`](.github/workflows/backend.yml)). Each only runs when its own folder changes, so a website change doesn't wait on the iOS build. Green means it compiles and the tests pass before anyone pulls.

| Folder | What |
|---|---|
| [`docs/`](docs/) | **[What wait. does: every feature, in plain words](docs/OVERVIEW.md)**, [product requirements](docs/PRD.md) and [roadmap](docs/ROADMAP.md) |
| [`ios/`](ios/) | Native SwiftUI app. Setup, updates and tests: [`ios/README.md`](ios/README.md) |
| [`backend/`](backend/) | Cloudflare Worker (TypeScript). Setup: [`backend/README.md`](backend/README.md) |
