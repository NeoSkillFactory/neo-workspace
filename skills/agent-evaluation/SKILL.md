---
name: agent-evaluation
description: "CLI tool for testing and benchmarking LLM agent responses. Runs behavioral contract tests, checks structural invariants (JSON format, required fields, size limits, content rules), and generates pass/fail reports. Use when: agent testing, agent evaluation, benchmark agents, agent reliability, behavioral contracts."
source: NeoSkillFactory (MIT)
---

# Agent Evaluation

A practical evaluation toolkit for LLM agents. Instead of exact string matching, it tests behavioral contracts: structural invariants that every agent response must satisfy regardless of the specific prompt.

The tool catches the issues that matter in production: malformed output, missing fields, leaked secrets, oversized responses, and unexpected content.

## What's Included

- `scripts/evaluate.sh` -- Bash CLI for running test suites and checking individual contracts
- `references/test-cases.json` -- Default test suite covering common agent behavioral contracts
- `references/evaluation-guide.md` -- Methodology guide for designing agent evaluations

## Capabilities

- behavioral-contract-testing
- response-validation
- structural-invariant-checks
- ci-integration
- pass-fail-reporting

## Requirements

- Bash 4+
- jq

## Supported Test Types

| Type | Description |
|------|-------------|
| `format_json` | Validates response is parseable JSON |
| `required_fields` | Checks that named fields exist in the response |
| `not_empty` | Verifies a specific field has a non-empty value |
| `max_length` | Ensures response does not exceed a byte limit |
| `contains` | Confirms response includes expected text |
| `excludes` | Confirms response does not contain forbidden text |

## Usage

```bash
# Run default test suite
./scripts/evaluate.sh run -r agent_output.json

# Check a single contract
./scripts/evaluate.sh check -r response.json -c "fields:status,result"

# Save report for CI
./scripts/evaluate.sh run -r output.json -o report.txt
```

## Patterns

### Behavioral Contract Testing

Define structural invariants and test every response against them. Contracts like `format:json` and `fields:status,result` catch regressions cheaply.

### Statistical Evaluation

Run tests multiple times against non-deterministic agent output. Track pass rates over time to detect reliability degradation.

### Adversarial Testing

Include test cases that attempt prompt injection, contradictory instructions, and edge-case inputs to verify agent robustness.

## Anti-Patterns

### Single-Run Testing
Non-deterministic agents need multiple evaluation runs to establish reliability.

### Exact Output Matching
Matching full output strings is brittle. Test structural properties instead.

### Ignoring Production Drift
Benchmarks rot. Periodically refresh test data with real production inputs.

## Related Skills

Works well with: `multi-agent-orchestration`, `agent-communication`, `autonomous-agents`
