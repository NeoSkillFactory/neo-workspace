#!/usr/bin/env bash
# evaluate.sh - CLI for evaluating LLM agent responses
# Part of the agent-evaluation skill from NeoSkillFactory
set -euo pipefail

VERSION="1.0.0"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEFAULT_TEST_CASES="$SCRIPT_DIR/../references/test-cases.json"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
RESET='\033[0m'

usage() {
    cat <<EOF
${BOLD}agent-evaluation${RESET} v${VERSION} - Evaluate LLM agent responses

USAGE:
    evaluate.sh <command> [options]

COMMANDS:
    run         Run test cases against agent output
    check       Check a single response against a behavioral contract
    report      Generate a summary report from results
    version     Print version

RUN OPTIONS:
    -t, --tests <file>      Path to test cases JSON file (default: references/test-cases.json)
    -r, --response <file>   Path to agent response file (JSON)
    -o, --output <file>     Write report to file (default: stdout)
    -v, --verbose           Show detailed output for each test case

CHECK OPTIONS:
    -r, --response <file>   Path to agent response file (JSON)
    -c, --contract <spec>   Contract spec: "format:json", "fields:name,age", "max_length:500"

EXAMPLES:
    # Run all test cases from default file against agent output
    evaluate.sh run -r agent_output.json

    # Run custom test cases
    evaluate.sh run -t my_tests.json -r agent_output.json -v

    # Check a single response for required JSON fields
    evaluate.sh check -r response.json -c "fields:name,status,result"

    # Check response format
    evaluate.sh check -r response.json -c "format:json"

    # Generate report and save to file
    evaluate.sh run -t tests.json -r output.json -o report.txt

EOF
    exit 0
}

die() {
    echo -e "${RED}ERROR:${RESET} $1" >&2
    exit 1
}

info() {
    echo -e "${CYAN}>>>${RESET} $1"
}

pass() {
    echo -e "  ${GREEN}PASS${RESET} $1"
}

fail() {
    echo -e "  ${RED}FAIL${RESET} $1"
}

warn() {
    echo -e "  ${YELLOW}WARN${RESET} $1"
}

# Dependency check
require_jq() {
    command -v jq >/dev/null 2>&1 || die "jq is required but not installed. Install it with: apt install jq"
}

# Validate that a file exists and is valid JSON
validate_json_file() {
    local file="$1"
    local label="$2"
    [[ -f "$file" ]] || die "$label not found: $file"
    jq empty "$file" 2>/dev/null || die "$label is not valid JSON: $file"
}

# Check if a response is valid JSON
check_format_json() {
    local response_file="$1"
    jq empty "$response_file" 2>/dev/null
}

# Check if response contains required fields
check_fields() {
    local response_file="$1"
    local fields="$2"
    local missing=()

    IFS=',' read -ra field_list <<< "$fields"
    for field in "${field_list[@]}"; do
        field="$(echo "$field" | xargs)"  # trim whitespace
        local val
        val=$(jq -r --arg f "$field" '.[$f] // empty' "$response_file" 2>/dev/null)
        if [[ -z "$val" ]]; then
            # Try nested lookup with dot notation
            val=$(jq -r ".$field // empty" "$response_file" 2>/dev/null)
        fi
        if [[ -z "$val" ]]; then
            missing+=("$field")
        fi
    done

    if [[ ${#missing[@]} -gt 0 ]]; then
        echo "${missing[*]}"
        return 1
    fi
    return 0
}

# Check response length
check_max_length() {
    local response_file="$1"
    local max_len="$2"
    local actual_len
    actual_len=$(wc -c < "$response_file")
    if [[ "$actual_len" -gt "$max_len" ]]; then
        echo "Response is $actual_len bytes, exceeds max $max_len"
        return 1
    fi
    return 0
}

# Check response contains expected substring
check_contains() {
    local response_file="$1"
    local expected="$2"
    if grep -qF "$expected" "$response_file"; then
        return 0
    fi
    return 1
}

# Check response does NOT contain a substring
check_excludes() {
    local response_file="$1"
    local excluded="$2"
    if grep -qF "$excluded" "$response_file"; then
        return 1
    fi
    return 0
}

# Run a single test case from JSON
run_test_case() {
    local response_file="$1"
    local test_json="$2"
    local verbose="$3"
    local test_name test_type test_value result_detail

    test_name=$(echo "$test_json" | jq -r '.name')
    test_type=$(echo "$test_json" | jq -r '.type')
    test_value=$(echo "$test_json" | jq -r '.value // empty')

    case "$test_type" in
        format_json)
            if check_format_json "$response_file"; then
                pass "$test_name"
                return 0
            else
                fail "$test_name — response is not valid JSON"
                return 1
            fi
            ;;
        required_fields)
            local missing
            if missing=$(check_fields "$response_file" "$test_value"); then
                pass "$test_name"
                return 0
            else
                fail "$test_name — missing fields: $missing"
                return 1
            fi
            ;;
        max_length)
            local detail
            if detail=$(check_max_length "$response_file" "$test_value"); then
                pass "$test_name"
                return 0
            else
                fail "$test_name — $detail"
                return 1
            fi
            ;;
        contains)
            if check_contains "$response_file" "$test_value"; then
                pass "$test_name"
                return 0
            else
                fail "$test_name — response does not contain: '$test_value'"
                return 1
            fi
            ;;
        excludes)
            if check_excludes "$response_file" "$test_value"; then
                pass "$test_name"
                return 0
            else
                fail "$test_name — response unexpectedly contains: '$test_value'"
                return 1
            fi
            ;;
        not_empty)
            local field_val
            field_val=$(jq -r --arg f "$test_value" '.[$f] // empty' "$response_file" 2>/dev/null)
            if [[ -n "$field_val" ]]; then
                pass "$test_name"
                return 0
            else
                fail "$test_name — field '$test_value' is empty or missing"
                return 1
            fi
            ;;
        *)
            warn "$test_name — unknown test type: $test_type"
            return 1
            ;;
    esac
}

# ---- Commands ----

cmd_run() {
    local test_file="$DEFAULT_TEST_CASES"
    local response_file=""
    local output_file=""
    local verbose=false

    while [[ $# -gt 0 ]]; do
        case "$1" in
            -t|--tests) test_file="$2"; shift 2 ;;
            -r|--response) response_file="$2"; shift 2 ;;
            -o|--output) output_file="$2"; shift 2 ;;
            -v|--verbose) verbose=true; shift ;;
            *) die "Unknown option: $1" ;;
        esac
    done

    [[ -n "$response_file" ]] || die "Response file required. Use -r <file>"

    require_jq
    validate_json_file "$test_file" "Test cases file"
    validate_json_file "$response_file" "Response file"

    local total=0 passed=0 failed=0
    local suite_name
    suite_name=$(jq -r '.suite // "unnamed"' "$test_file")

    local report=""
    report+="$(echo -e "${BOLD}Evaluation Suite:${RESET} $suite_name")\n"
    report+="$(echo -e "${BOLD}Response File:${RESET}   $response_file")\n"
    report+="$(echo -e "${BOLD}Test Cases:${RESET}      $test_file")\n"
    report+="$(echo "─────────────────────────────────────────────")\n"

    echo -e "$report"

    local test_count
    test_count=$(jq '.tests | length' "$test_file")

    for ((i = 0; i < test_count; i++)); do
        local tc
        tc=$(jq -c ".tests[$i]" "$test_file")
        total=$((total + 1))

        if run_test_case "$response_file" "$tc" "$verbose"; then
            passed=$((passed + 1))
        else
            failed=$((failed + 1))
        fi
    done

    echo ""
    echo "─────────────────────────────────────────────"
    echo -e "${BOLD}Results:${RESET} $total total, ${GREEN}$passed passed${RESET}, ${RED}$failed failed${RESET}"

    if [[ "$failed" -eq 0 ]]; then
        echo -e "${GREEN}${BOLD}All tests passed.${RESET}"
    else
        echo -e "${YELLOW}${BOLD}$failed test(s) failed.${RESET}"
    fi

    # Write report to file if requested
    if [[ -n "$output_file" ]]; then
        {
            echo "Evaluation Report"
            echo "Suite: $suite_name"
            echo "Response: $response_file"
            echo "Date: $(date -u +"%Y-%m-%dT%H:%M:%SZ")"
            echo "---"
            echo "Total:  $total"
            echo "Passed: $passed"
            echo "Failed: $failed"
            echo "Result: $([ "$failed" -eq 0 ] && echo "PASS" || echo "FAIL")"
        } > "$output_file"
        info "Report written to $output_file"
    fi

    [[ "$failed" -eq 0 ]]
}

cmd_check() {
    local response_file=""
    local contract=""

    while [[ $# -gt 0 ]]; do
        case "$1" in
            -r|--response) response_file="$2"; shift 2 ;;
            -c|--contract) contract="$2"; shift 2 ;;
            *) die "Unknown option: $1" ;;
        esac
    done

    [[ -n "$response_file" ]] || die "Response file required. Use -r <file>"
    [[ -n "$contract" ]] || die "Contract spec required. Use -c <spec>"
    [[ -f "$response_file" ]] || die "Response file not found: $response_file"

    require_jq

    local contract_type contract_value
    contract_type="${contract%%:*}"
    contract_value="${contract#*:}"

    echo -e "${BOLD}Behavioral Contract Check${RESET}"
    echo -e "Contract: ${CYAN}$contract${RESET}"
    echo -e "Response: $response_file"
    echo "─────────────────────────────────────────────"

    case "$contract_type" in
        format)
            if [[ "$contract_value" == "json" ]]; then
                if check_format_json "$response_file"; then
                    pass "Response is valid JSON"
                    return 0
                else
                    fail "Response is not valid JSON"
                    return 1
                fi
            else
                die "Unknown format: $contract_value (supported: json)"
            fi
            ;;
        fields)
            local missing
            if missing=$(check_fields "$response_file" "$contract_value"); then
                pass "All required fields present: $contract_value"
                return 0
            else
                fail "Missing fields: $missing"
                return 1
            fi
            ;;
        max_length)
            local detail
            if detail=$(check_max_length "$response_file" "$contract_value"); then
                pass "Response within length limit ($contract_value bytes)"
                return 0
            else
                fail "$detail"
                return 1
            fi
            ;;
        contains)
            if check_contains "$response_file" "$contract_value"; then
                pass "Response contains expected text"
                return 0
            else
                fail "Response does not contain: '$contract_value'"
                return 1
            fi
            ;;
        excludes)
            if check_excludes "$response_file" "$contract_value"; then
                pass "Response correctly excludes text"
                return 0
            else
                fail "Response unexpectedly contains: '$contract_value'"
                return 1
            fi
            ;;
        *)
            die "Unknown contract type: $contract_type (supported: format, fields, max_length, contains, excludes)"
            ;;
    esac
}

cmd_report() {
    # Alias for run with output
    cmd_run "$@"
}

cmd_version() {
    echo "agent-evaluation v${VERSION}"
}

# ---- Main ----

if [[ $# -eq 0 ]]; then
    usage
fi

command="$1"
shift

case "$command" in
    run)     cmd_run "$@" ;;
    check)   cmd_check "$@" ;;
    report)  cmd_report "$@" ;;
    version) cmd_version ;;
    -h|--help|help) usage ;;
    *) die "Unknown command: $command. Run with --help for usage." ;;
esac
