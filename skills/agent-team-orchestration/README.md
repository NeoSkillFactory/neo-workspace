![ClawHub](https://img.shields.io/badge/ClawHub-Published-green)

# Agent Team Orchestration

A CLI toolkit for orchestrating multi-agent teams with structured task lifecycles, role-based team management, and full audit history. Built for environments where multiple AI agents collaborate on shared work.

## Requirements

- Bash 4+
- [jq](https://stedolan.github.io/jq/) (JSON processor)

## Quick Start

```bash
# Set up a team
./scripts/team.sh add orchestrator-1 --role orchestrator --model "claude-opus" --desc "Routes tasks and tracks state"
./scripts/team.sh add builder-1 --role builder --model "claude-sonnet" --desc "Implements features"
./scripts/team.sh add reviewer-1 --role reviewer --model "claude-opus" --desc "Reviews deliverables"

# Create and route a task
./scripts/orchestrate.sh create "Build auth module" --desc "JWT-based authentication with refresh tokens"
./scripts/orchestrate.sh assign 1 builder-1
./scripts/orchestrate.sh status 1 in_progress --comment "Builder starting work on auth module"
./scripts/orchestrate.sh comment 1 "[Builder] Handoff: Auth module complete at /shared/artifacts/auth/"
./scripts/orchestrate.sh status 1 review --comment "Ready for review"
./scripts/orchestrate.sh status 1 done --comment "[Reviewer] Approved: All tests passing"
```

## Task Orchestration

`scripts/orchestrate.sh` manages the full task lifecycle.

### Task States

```
inbox -> assigned -> in_progress -> review -> done
                                          \-> failed
```

Every state transition is recorded with a timestamp and comment in the task history.

### Commands

| Command | Description |
|---------|-------------|
| `create <title> [--desc <text>]` | Create a task (starts in `inbox`) |
| `assign <id> <agent>` | Assign a task to an agent (moves to `assigned`) |
| `status <id> <state> [--comment <text>]` | Change task state |
| `list [--state <state>] [--agent <name>]` | List tasks with optional filters |
| `show <id>` | Show task details and full history |
| `comment <id> <text>` | Add a comment without changing state |
| `delete <id>` | Remove a task |

### Examples

```bash
# List all tasks in review
./scripts/orchestrate.sh list --state review

# List all tasks assigned to builder-1
./scripts/orchestrate.sh list --agent builder-1

# View full task history
./scripts/orchestrate.sh show 1

# Mark a task as failed with a reason
./scripts/orchestrate.sh status 3 failed --comment "Deprioritized: superseded by new requirements"
```

## Team Management

`scripts/team.sh` tracks team members, their roles, and model assignments.

### Roles

| Role | Purpose |
|------|---------|
| `orchestrator` | Routes work, tracks state, makes priority calls |
| `builder` | Produces artifacts (code, docs, configs) |
| `reviewer` | Verifies quality, catches gaps |
| `ops` | Scheduled tasks, health checks, mechanical work |
| `specialist` | Domain-specific expertise |

### Commands

| Command | Description |
|---------|-------------|
| `add <name> --role <role> [--model <m>] [--desc <text>]` | Add a team member |
| `remove <name>` | Remove a team member |
| `list [--role <role>]` | List members, optionally filtered by role |
| `show <name>` | Show member details |
| `update <name> [--role <r>] [--model <m>] [--desc <t>]` | Update member info |

### Examples

```bash
# List all builders on the team
./scripts/team.sh list --role builder

# Change an agent's role
./scripts/team.sh update builder-1 --role reviewer

# Show agent details
./scripts/team.sh show orchestrator-1
```

## Data Storage

Both scripts store data as JSON files in the `data/` directory (auto-created on first run). Override the location with the `ORCH_DATA_DIR` environment variable:

```bash
export ORCH_DATA_DIR=/path/to/shared/data
./scripts/orchestrate.sh list
```

Files:
- `data/tasks.json` - All tasks with state and history
- `data/team.json` - Team member registry

## Design

This toolkit implements the task lifecycle and team structure described in the reference documents under `references/`. The core design principles:

- **Orchestrator owns state transitions.** Agents do not update their own task status; the orchestrator does.
- **Every transition gets a comment.** Silent state changes create coordination blind spots.
- **One agent, one primary role.** Overlap causes confusion.
- **Failed is a valid end state.** Capture the reason and move on.

See `SKILL.md` for the full playbook and `references/` for detailed guidance on team setup, task lifecycle, communication, and workflow patterns.

## License

MIT - See [LICENSE](LICENSE) for details.
