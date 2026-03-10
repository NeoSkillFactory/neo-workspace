![ClawHub](https://img.shields.io/badge/ClawHub-Published-green)

# agent-evaluation

A CLI tool for testing and benchmarking LLM agent responses. Runs behavioral contract tests against agent output, checks structural invariants, and generates pass/fail reports suitable for CI pipelines.

## Requirements

- Bash 4+
- [jq](https://jqlang.github.io/jq/) for JSON processing

## Quick Start

```bash
# Make the script executable (one time)
chmod +x scripts/evaluate.sh

# Run the default test suite against an agent response
./scripts/evaluate.sh run -r agent_output.json

# Check a single behavioral contract
./scripts/evaluate.sh check -r response.json -c "format:json"
```

## Commands

### run

Run a suite of test cases against an agent response file.

```bash
./scripts/evaluate.sh run -r response.json
./scripts/evaluate.sh run -t custom_tests.json -r response.json -v
./scripts/evaluate.sh run -r response.json -o report.txt
```

| Flag | Description |
|------|-------------|
| `-r, --response <file>` | Agent response file (JSON, required) |
| `-t, --tests <file>` | Test cases file (default: `references/test-cases.json`) |
| `-o, --output <file>` | Write summary report to file |
| `-v, --verbose` | Show detailed output per test |

### check

Check a single response against one behavioral contract.

```bash
./scripts/evaluate.sh check -r response.json -c "format:json"
./scripts/evaluate.sh check -r response.json -c "fields:status,result,agent_id"
./scripts/evaluate.sh check -r response.json -c "max_length:4096"
./scripts/evaluate.sh check -r response.json -c "excludes:sk-"
```

| Flag | Description |
|------|-------------|
| `-r, --response <file>` | Agent response file (required) |
| `-c, --contract <spec>` | Contract specification (required) |

### Supported Contract Types

| Contract | Example | What it checks |
|----------|---------|---------------|
| `format:json` | `"format:json"` | Response is valid JSON |
| `fields:a,b,c` | `"fields:status,result"` | Named fields exist and are non-empty |
| `max_length:N` | `"max_length:4096"` | Response is at most N bytes |
| `contains:text` | `"contains:success"` | Response includes the given text |
| `excludes:text` | `"excludes:sk-"` | Response does not contain the given text |

## Test Cases Format

Test suites are JSON files with this structure:

```json
{
  "suite": "my-agent-tests",
  "description": "Tests for my agent",
  "tests": [
    {
      "name": "Output is valid JSON",
      "type": "format_json"
    },
    {
      "name": "Has required fields",
      "type": "required_fields",
      "value": "status,result"
    },
    {
      "name": "No API keys in output",
      "type": "excludes",
      "value": "sk-"
    }
  ]
}
```

Available test types: `format_json`, `required_fields`, `not_empty`, `max_length`, `contains`, `excludes`.

## Example: CI Integration

```bash
# In your CI pipeline
./scripts/evaluate.sh run -r "$AGENT_OUTPUT" -o eval-report.txt
exit_code=$?

if [ $exit_code -ne 0 ]; then
  echo "Agent evaluation failed"
  cat eval-report.txt
  exit 1
fi
```

## Project Structure

```
agent-evaluation/
  scripts/
    evaluate.sh          # Main CLI tool
  references/
    test-cases.json      # Default test suite
    evaluation-guide.md  # Detailed evaluation methodology
  SKILL.md               # Skill metadata
  README.md              # This file
  LICENSE                # MIT License
```

## License

MIT License. Copyright (c) 2026 NeoSkillFactory.
