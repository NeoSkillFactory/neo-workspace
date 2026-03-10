![ClawHub](https://img.shields.io/badge/ClawHub-Published-green)

# Skill Factory

A 7-stage multi-agent pipeline that takes a raw skill idea and produces a complete, market-ready skill package. Each stage runs as an isolated CLI agent call with file-based state -- no nested sessions, no parallelism.

## Pipeline Stages

```
idea → market → planner → arch → builder → auditor → docs → pricer → done
```

| Stage   | What it does                                      | Output         |
|---------|---------------------------------------------------|----------------|
| market  | Validates the idea against real market demand      | market.md      |
| planner | Translates idea + research into a product plan     | plan.md        |
| arch    | Designs internal architecture and file structure   | arch.md        |
| builder | Implements the full skill (scripts, references)    | skill/         |
| auditor | Runs a structured quality audit (PASS/WARN/FAIL)  | audit.md       |
| docs    | Reviews documentation quality with rewrites        | docs_review.md |
| pricer  | Determines pricing, positioning, launch strategy   | pricing.md     |

## Getting Started

### 1. Initialize a workspace

```bash
python3 scripts/init_pipeline.py "A skill for managing Stripe subscriptions" \
  --workspace /tmp/sf-stripe
```

This creates the workspace directory with a structured `idea.md` template. Edit `idea.md` to fill in problem details, target users, and success criteria before running the pipeline.

### 2. Run the full pipeline

```bash
bash scripts/pipeline.sh --workspace /tmp/sf-stripe
```

All 7 agents run sequentially. Each reads the previous stage's output from disk and writes its own report.

### 3. Run a subset of stages

```bash
# Start from a specific stage
bash scripts/pipeline.sh --workspace /tmp/sf-stripe --from auditor

# Run a single stage
bash scripts/pipeline.sh --workspace /tmp/sf-stripe --from builder --to builder

# Preview prompts without calling agents
bash scripts/pipeline.sh --workspace /tmp/sf-stripe --dry-run
```

### 4. Collect outputs

After the pipeline completes, the workspace contains:

```
workspace/
├── idea.md          # Your original idea (input)
├── market.md        # Market research report
├── plan.md          # Product plan with requirements
├── arch.md          # Architecture and file structure
├── skill/           # The built skill (SKILL.md + scripts/ + references/)
├── audit.md         # Quality audit report
├── docs_review.md   # Documentation review
└── pricing.md       # Pricing and positioning
```

## Gate System

Each stage has a gate check that runs after the agent completes. If a gate fails, the pipeline stops with a non-zero exit code and reports which stage failed. Fix the issue and re-run from that stage using `--from`.

Gates verify that output files exist, are non-empty, and (for some stages) contain required markers like `Status: PASS` or `OVERALL: PASS/FAIL`.

## Design Principles

- **No nested sessions** -- every agent runs as a top-level isolated CLI call
- **No parallelism** -- stages run strictly sequentially; each depends on the previous
- **File-based state** -- all inter-stage communication goes through the workspace filesystem
- **Idempotent stages** -- re-running a stage overwrites its output without affecting others

## Requirements

- Python 3.6+
- Bash 4+
- `openclaw` CLI (for agent calls)
- `claude` CLI (for the builder stage)

## License

MIT -- see [LICENSE](LICENSE) for details.
