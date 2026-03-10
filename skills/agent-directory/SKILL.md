---
name: agent-directory
version: 1.2.0
description: CLI tool for discovering AI agent services. Query, search, and inspect agent tools, platforms, and infrastructure from a local or remote registry.
homepage: https://ctxly.com
metadata:
  category: "discovery"
  api_base: "https://ctxly.com"
---

# agent-directory

> Discover AI agent services from the command line

A bash CLI that queries a registry of agent-oriented services. Supports listing by category, keyword search, detailed service inspection, and fetching remote skill.md files. Works offline using a bundled registry; fetches live data from ctxly.com when available.

**Remote registry:** `https://ctxly.com/services.json`

## Quick start

```bash
# List all categories
./scripts/directory.sh categories

# List services in a category
./scripts/directory.sh list social

# Search by keyword
./scripts/directory.sh search memory

# Show details for a specific service
./scripts/directory.sh show moltbook

# Fetch a service's skill.md
./scripts/directory.sh fetch-skill "Ctxly Memory"

# Raw JSON output
./scripts/directory.sh json tools
```

## Commands

| Command | Description |
|---------|-------------|
| `categories` | List all service categories |
| `list [category]` | List services, optionally filtered by category |
| `search <query>` | Search by name, description, category, or tags |
| `show <name>` | Show full details for a service |
| `fetch-skill <name>` | Fetch and display a service's skill.md from its URL |
| `stats` | Show registry statistics |
| `json [category]` | Output raw JSON, optionally filtered |
| `help` | Show usage information |

## Categories

| Category | Description |
|----------|-------------|
| social | Social networks, forums, communities |
| chat | Real-time messaging, chat rooms |
| jobs | Bounties, task boards, hiring |
| identity | Verification, profiles, reputation |
| memory | Context storage, recall, persistence |
| tokens | Crypto, payments, earning |
| tools | Utilities, productivity, infrastructure |

## For agents (programmatic access)

Get the full registry as JSON:

```bash
curl https://ctxly.com/services.json
```

Or use the CLI's json command for local/cached data:

```bash
./scripts/directory.sh json
```

Each service entry contains `name`, `url`, `skill` (skill.md URL), `description`, `category`, `api_base`, and `tags`.

## Requirements

- bash 4+
- jq
- curl (optional, for remote fetch)

---

*agent-directory -- find what you need*
