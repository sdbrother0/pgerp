**English** · [Русский](README.ru.md)

# PgERP

A data-driven UI platform in the SmartDB style: business logic and the description of the user interface live in
PostgreSQL. The Java server is a thin gateway, and the browser is a universal form renderer that executes instructions
sent by the database. Forms, menus, permissions and handlers are created in the built-in editor (or by an AI agent over
MCP) and released as solution packages — without changing Java.

![An invoice with lines: a master-detail document built in the editor](docs/img/invoices/en/14-app-card.png)

**Stack:** Java 25 · Spring Boot 4 · PostgreSQL 19 / PL/pgSQL · Flyway · WebSocket · JasperReports · HTML + ES modules

## Quick start

With Docker — the prebuilt application image and PostgreSQL 19, no sources needed:

```bash
curl -O https://raw.githubusercontent.com/sdbrother0/pgerp/main/compose.yaml
docker compose pull
docker compose up -d
```

The `ghcr.io/sdbrother0/pgerp` image is pulled from GitHub Container Registry. To pin a version instead of the latest —
`ERP_VERSION=0.4.4 docker compose up -d`; to update — `docker compose pull && docker compose up -d`. To build the image
from sources (in a clone of the repository) — `docker compose up -d --build`.

A database created with PostgreSQL 18 must be moved before switching to the new `compose.yaml` — see "Upgrading PostgreSQL"
in [Deployment](ARCHITECTURE.md#deployment).

Versions, release notes and the jar: [GitHub Releases](https://github.com/sdbrother0/pgerp/releases).

Open http://localhost:8099 and sign in as **admin / admin** (the password must be changed at first sign-in). The
administrator then chooses which solutions to install: CRM, billing (invoices with lines, a draft and PDF printing) and examples are included.

The application is reachable from this computer only. To open it to the network, change the admin password first, then
run `ERP_BIND=0.0.0.0 docker compose up -d` (or put `ERP_BIND=0.0.0.0` into `.env`).

To start from a clean slate — remove the containers together with the database (the `db-data` volume; all data is
lost) and start again:

```bash
docker compose down -v
docker compose pull
docker compose up -d
```

Without Docker — PostgreSQL with an `erp` database and Java 25:

```bash
psql -h localhost -U postgres -c "create database erp"
ERP_DB_PASSWORD=<password> ./mvnw spring-boot:run
```

Settings (database address, port, path behind a reverse proxy, MCP) are environment variables — see
[Deployment](ARCHITECTURE.md#deployment).

## Documentation

- [ARCHITECTURE.md](ARCHITECTURE.md) — the platform core: layers, the database–browser contract, solution development,
  MCP server, authentication, translations, themes, migrations and solution packages, deployment
- [docs/tutorial-hello.md](docs/tutorial-hello.md) — the first step: Hello World, a form with a name field and a button
- [docs/tutorial-todo.md](docs/tutorial-todo.md) — step by step: a to-do list application from scratch in the editor
- [docs/tutorial-invoices.md](docs/tutorial-invoices.md) — step by step: invoices for goods and services, a document with lines (master-detail), connecting MCP

## License

Copyright 2026 Sergei Demin. Licensed under the [Apache License 2.0](LICENSE).
