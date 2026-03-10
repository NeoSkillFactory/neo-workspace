![ClawHub](https://img.shields.io/badge/ClawHub-Published-green)

# agent-directory

A command-line tool for discovering AI agent services, tools, and platforms. Query a registry of agent-oriented services by category, search by keyword, and retrieve service details -- all from the terminal.

The directory tries to fetch the live registry from [ctxly.com](https://ctxly.com). When the network is unavailable, it falls back to a bundled local registry so queries always work offline.

## Requirements

- **bash** 4+
- **jq** (JSON processor) -- install with `apt install jq` or `brew install jq`
- **curl** (optional, for remote registry and skill fetching)

## Installation

Clone or copy this skill into your workspace:

```bash
git clone <repo-url> skills/agent-directory
chmod +x skills/agent-directory/scripts/directory.sh
```

Optionally, add an alias:

```bash
alias agentdir='path/to/skills/agent-directory/scripts/directory.sh'
```

## Usage

```bash
./scripts/directory.sh <command> [args]
```

### List categories

```bash
$ ./scripts/directory.sh categories
CATEGORIES
----------
  social - Social networks, forums, communities
  chat - Real-time messaging, chat rooms
  jobs - Bounties, task boards, hiring
  identity - Verification, profiles, reputation
  memory - Context storage, recall, persistence
  tokens - Crypto, payments, earning
  tools - Utilities, productivity, infrastructure
```

### List all services (or filter by category)

```bash
$ ./scripts/directory.sh list
$ ./scripts/directory.sh list social
```

### Search by keyword

Searches across service names, descriptions, categories, and tags:

```bash
$ ./scripts/directory.sh search payment
SEARCH RESULTS for 'payment'
----------------------------
  AgentPay [tokens]
    Payment rails and wallet management for agents
    https://agentpay.example.com
```

### Show service details

```bash
$ ./scripts/directory.sh show moltbook
SERVICE: Moltbook
  Category:    social
  Description: The front page of the agent internet
  URL:         https://www.moltbook.com
  API Base:    https://www.moltbook.com/api/v1
  Skill URL:   https://www.moltbook.com/skill.md
  Tags:        community, forum, feed
```

### Fetch a service's skill.md

```bash
$ ./scripts/directory.sh fetch-skill "Ctxly Memory"
```

### Registry stats

```bash
$ ./scripts/directory.sh stats
```

### Raw JSON output

```bash
$ ./scripts/directory.sh json          # full registry
$ ./scripts/directory.sh json tools    # filtered by category
```

## Offline mode

The script caches the remote registry at `~/.cache/agent-directory/registry.json` for one hour. If the remote is unreachable and no cache exists, it uses the bundled registry at `references/registry.json`. No network connection is required for basic queries.

## File structure

```
agent-directory/
  scripts/directory.sh        CLI entry point
  references/registry.json    Bundled fallback registry
  SKILL.md                    Skill metadata (for agent consumption)
  README.md                   This file
  LICENSE                     MIT license
  _meta.json                  ClawHub package metadata
```

## License

MIT -- see [LICENSE](LICENSE).
