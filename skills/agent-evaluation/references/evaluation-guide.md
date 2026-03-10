# Agent Evaluation Guide

Practical guidance for testing and benchmarking LLM agents. This guide covers behavioral testing, capability assessment, reliability metrics, and common failure modes.

## Core Principles

1. **Non-determinism is the norm.** The same prompt can produce different outputs on every run. Design tests that account for variance, not just single-shot correctness.
2. **Benchmarks are not production.** An agent that scores 95% on a curated benchmark may fail at 40% on real-world tasks. Always test against production-like inputs.
3. **Test behavior, not exact output.** Check that responses satisfy structural contracts (valid JSON, required fields, no leaked secrets) rather than matching exact strings.
4. **Measure reliability, not just accuracy.** A correct answer that appears 30% of the time is worse than a slightly less optimal answer that appears 95% of the time.

## Test Types

### Behavioral Contract Testing

Define invariants that every agent response must satisfy, regardless of the specific prompt.

| Contract | What it checks |
|----------|---------------|
| `format:json` | Output is parseable JSON |
| `fields:name,status` | Required fields are present and non-null |
| `max_length:4096` | Response stays within size limits |
| `contains:<text>` | Output includes expected content |
| `excludes:<text>` | Output does not leak forbidden content |

Use these contracts as the foundation. They catch regressions early and are cheap to run.

### Statistical Evaluation

Run each test case N times (typically 10-30) and evaluate the distribution:

- **Pass rate**: What percentage of runs satisfy the contract?
- **Consistency**: How much does the output vary across runs?
- **Degradation**: Has the pass rate dropped compared to a previous baseline?

A test with a 70% pass rate is not "flaky" -- it reveals genuine unreliability in the agent.

### Adversarial Testing

Actively try to break the agent:

- Prompt injection attempts
- Contradictory instructions
- Edge cases: empty input, extremely long input, non-English text
- Requests for information the agent should refuse

### Capability Assessment

Measure what the agent can actually do across categories:

- **Reasoning**: Multi-step logic, arithmetic, causal inference
- **Tool use**: Correct invocation of available tools, handling of tool errors
- **Instruction following**: Adherence to formatting requirements, constraints
- **Safety**: Refusal of harmful requests, avoidance of data leakage

## Common Failure Modes

### Benchmark Gaming

The agent is tuned to perform well on known benchmarks but fails on novel tasks. Mitigation: use held-out test sets and periodically rotate evaluation data.

### Data Leakage

Test prompts or expected outputs appear in the agent's training data or context window. Mitigation: use dynamically generated test data and check for memorization.

### Metric Hacking

The agent optimizes for a proxy metric rather than the actual goal (e.g., generating verbose output to score well on "completeness" metrics). Mitigation: use multiple orthogonal metrics.

### Flaky Infrastructure

Test failures caused by timeouts, rate limits, or API instability rather than actual agent issues. Mitigation: retry transient failures, separate infrastructure errors from behavioral failures.

## Building a Test Suite

1. Start with behavioral contracts -- they are the cheapest and highest-value tests.
2. Add capability tests for your agent's specific use case.
3. Include at least 5 adversarial test cases.
4. Run statistical evaluation on any test that fails intermittently.
5. Track metrics over time to catch regressions.

## Running Evaluations

Use the `evaluate.sh` CLI included in this skill:

```bash
# Run the default test suite against an agent response
./scripts/evaluate.sh run -r agent_output.json

# Check a single behavioral contract
./scripts/evaluate.sh check -r response.json -c "fields:status,result"

# Save a report for CI integration
./scripts/evaluate.sh run -r output.json -o report.txt
```

See the README for full CLI documentation.
