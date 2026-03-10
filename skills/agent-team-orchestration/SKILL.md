---
name: agent-team-orchestration
description: "Orchestrate multi-agent teams with defined roles, task lifecycles, handoff protocols, and review workflows. Use when: (1) Setting up a team of 2+ agents with different specializations, (2) Defining task routing and lifecycle (inbox → assigned → in_progress → review → done/failed), (3) Creating handoff protocols between agents, (4) Establishing review and quality gates, (5) Managing async communication and artifact sharing between agents."
---

# Agent Team Orchestration

Production playbook and CLI tools for running multi-agent teams with clear roles, structured task flow, and quality gates.

## Implementation

This skill includes two working CLI scripts:

- **`scripts/orchestrate.sh`** — Task lifecycle management (create, assign, track, review, complete)
- **`scripts/team.sh`** — Team member registry (add, remove, list agents with roles and models)

Both scripts use local JSON files for storage (in `data/`), require `jq`, and support the `ORCH_DATA_DIR` environment variable to customize the data location.

## Quick Start: Minimal 2-Agent Team

A builder and a reviewer. The simplest useful team.

### 1. Define the Team

```bash
./scripts/team.sh add orchestrator-1 --role orchestrator --desc "Routes tasks, tracks state"
./scripts/team.sh add builder-1 --role builder --model "claude-sonnet" --desc "Executes work"
```

### 2. Create and Route a Task

```bash
./scripts/orchestrate.sh create "Build auth module" --desc "JWT auth with refresh tokens"
./scripts/orchestrate.sh assign 1 builder-1
./scripts/orchestrate.sh status 1 in_progress --comment "Builder starting auth work"
```

### 3. Complete the Cycle

```bash
./scripts/orchestrate.sh comment 1 "[Builder] Handoff: Auth at /shared/artifacts/auth/. Run npm test to verify."
./scripts/orchestrate.sh status 1 review --comment "Submitted for review"
./scripts/orchestrate.sh status 1 done --comment "[Reviewer] Approved: All checks pass"
```

### 4. Check Status

```bash
./scripts/orchestrate.sh list                    # All tasks
./scripts/orchestrate.sh list --state in_progress # Only active work
./scripts/orchestrate.sh show 1                  # Full history of task #1
./scripts/team.sh list                           # All team members
```

## Core Concepts

### Roles

Every agent has one primary role. Overlap causes confusion.

| Role | Purpose | Model guidance |
|------|---------|---------------|
| **Orchestrator** | Route work, track state, make priority calls | High-reasoning model (handles judgment) |
| **Builder** | Produce artifacts — code, docs, configs | Can use cost-effective models for mechanical work |
| **Reviewer** | Verify quality, push back on gaps | High-reasoning model (catches what builders miss) |
| **Ops** | Cron jobs, standups, health checks, dispatching | Cheapest model that's reliable |
| **Specialist** | Domain-specific expertise | Varies by domain |

> *Read [references/team-setup.md](references/team-setup.md) when defining a new team or adding agents.*

### Task States

Every task moves through a defined lifecycle:

```
inbox -> assigned -> in_progress -> review -> done
                                          \-> failed
```

**Rules:**
- Orchestrator owns state transitions — don't rely on agents to update their own status
- Every transition gets a comment (who, what, why)
- Failed is a valid end state — capture why and move on

> *Read [references/task-lifecycle.md](references/task-lifecycle.md) when designing task flows or debugging stuck tasks.*

### Handoffs

When work passes between agents, the handoff message includes:

1. **What was done** — summary of changes/output
2. **Where artifacts are** — exact file paths
3. **How to verify** — test commands or acceptance criteria
4. **Known issues** — anything incomplete or risky
5. **What's next** — clear next action for the receiving agent

Bad handoff: *"Done, check the files."*
Good handoff: *"Built auth module at `/shared/artifacts/auth/`. Run `npm test auth` to verify. Known issue: rate limiting not implemented yet. Next: reviewer checks error handling edge cases."*

### Reviews

Cross-role reviews prevent quality drift:

- **Builders review specs** — "Is this feasible? What's missing?"
- **Reviewers check builds** — "Does this match the spec? Edge cases?"
- **Orchestrator reviews priorities** — "Is this the right work right now?"

Skip the review step and quality degrades within 3-5 tasks. Every time.

> *Read [references/communication.md](references/communication.md) when setting up agent communication channels.*
> *Read [references/patterns.md](references/patterns.md) for proven multi-step workflows.*

## Reference Files

| File | Read when... |
|------|-------------|
| [team-setup.md](references/team-setup.md) | Defining agents, roles, models, workspaces |
| [task-lifecycle.md](references/task-lifecycle.md) | Designing task states, transitions, comments |
| [communication.md](references/communication.md) | Setting up async/sync communication, artifact paths |
| [patterns.md](references/patterns.md) | Implementing specific workflows (spec->build->test, parallel research, escalation) |

## Common Pitfalls

### Spawning without clear artifact output paths
Agent produces great work, but you can't find it. Always specify the exact output path in the spawn prompt. Use a shared artifacts directory with predictable structure.

### No review step = quality drift
"It's a small change, skip review." Do this three times and you have compounding errors. Every artifact gets at least one set of eyes that didn't produce it.

### Agents not commenting on task progress
Silent agents create coordination blind spots. Require comments at: start, blocker, handoff, completion. If an agent goes silent, assume it's stuck.

### Not verifying agent capabilities before assigning
Assigning browser-based testing to an agent without browser access. Assigning image work to a text-only model. Check capabilities before routing.

### Orchestrator doing execution work
The orchestrator routes and tracks — it doesn't build. The moment you start "just quickly doing this one thing," you've lost oversight of the rest of the team.

## Limitations

- Storage is local JSON files — not designed for concurrent writes from multiple processes
- No built-in scheduling or cron integration — use external schedulers to trigger the scripts
- No network communication between agents — coordination is through shared filesystem
- Task IDs are auto-incrementing integers, not UUIDs

## When NOT to Use This Skill

- **Single-agent setups** — Just follow standard AGENTS.md conventions. Team orchestration adds overhead that solo agents don't need.
- **One-off task delegation** — Use `sessions_spawn` directly. This skill is for sustained workflows with multiple handoffs.
- **Simple question routing** — If you're just forwarding a question to a specialist, that's a message, not a workflow.

This skill is for **sustained team workflows** — recurring collaboration patterns where agents depend on each other's output over multiple tasks.
