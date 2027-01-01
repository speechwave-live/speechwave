# speechwave — Overview

> **Navigation aid.** This article shows WHERE things live (routes, models, files). Read actual source files before implementing new features or making changes.

**speechwave** is a elixir project built with phoenix, using ecto for data persistence, organized as a monorepo.

**Workspaces:** `assets` (`assets`), `speechwave-load-test` (`scripts/load_test`)

## Scale

18 API routes · 11 database models · 1 library files · 1 middleware layers · 9 environment variables

## Subsystems

- **[Auth](./auth.md)** — 3 routes — touches: auth
- **[Audience_load](./audience_load.md)** — 3 routes
- **[Router.ex](./router.ex.md)** — 10 routes — touches: auth
- **[Infra](./infra.md)** — 2 routes — touches: auth

**Database:** ecto, 11 models — see [database.md](./database.md)

## High-Impact Files

Changes to these files have the widest blast radius across the codebase:

- `lib/speechwave/accounts_fixtures.ex` — imported by **33** files
- `lib/speechwave_web/conn_case.ex` — imported by **28** files
- `lib/speechwave/accounts.ex` — imported by **23** files
- `lib/speechwave/talks_fixtures.ex` — imported by **21** files
- `lib/speechwave/repo.ex` — imported by **18** files
- `lib/speechwave/accounts/scope.ex` — imported by **17** files

## Required Environment Variables

- `NODE_ENV` — `assets/js/app.js`

---
_Back to [index.md](./index.md) · Generated 2027-01-01_