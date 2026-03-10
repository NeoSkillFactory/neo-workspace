#!/usr/bin/env bash
#
# team.sh - Manage team members for agent orchestration
#
# Usage: team.sh <command> [options]
#
# Commands:
#   add    <name> --role <role> [--model <model>] [--desc <description>]
#   remove <name>
#   list   [--role <role>]
#   show   <name>
#   update <name> [--role <role>] [--model <model>] [--desc <description>]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DATA_DIR="${ORCH_DATA_DIR:-${SCRIPT_DIR}/../data}"
TEAM_STORE="${DATA_DIR}/team.json"

VALID_ROLES=("orchestrator" "builder" "reviewer" "ops" "specialist")

# --- Helpers ---

init_store() {
    mkdir -p "$DATA_DIR"
    if [[ ! -f "$TEAM_STORE" ]]; then
        echo '{"members":[]}' > "$TEAM_STORE"
    fi
}

now_iso() {
    date -u +"%Y-%m-%dT%H:%M:%SZ"
}

validate_role() {
    local role="$1"
    for r in "${VALID_ROLES[@]}"; do
        [[ "$r" == "$role" ]] && return 0
    done
    echo "Error: Invalid role '$role'. Valid roles: ${VALID_ROLES[*]}" >&2
    return 1
}

require_jq() {
    if ! command -v jq &>/dev/null; then
        echo "Error: jq is required but not installed. Install it with: sudo apt install jq" >&2
        exit 1
    fi
}

read_store() {
    cat "$TEAM_STORE"
}

write_store() {
    local tmp="${TEAM_STORE}.tmp"
    cat > "$tmp"
    mv "$tmp" "$TEAM_STORE"
}

usage() {
    cat <<'USAGE'
Usage: team.sh <command> [options]

Commands:
  add    <name> --role <role> [--model <model>] [--desc <text>]
  remove <name>
  list   [--role <role>]
  show   <name>
  update <name> [--role <role>] [--model <model>] [--desc <text>]

Roles: orchestrator, builder, reviewer, ops, specialist

Environment:
  ORCH_DATA_DIR   Override data directory (default: ../data relative to script)
USAGE
    exit 1
}

# --- Commands ---

cmd_add() {
    local name=""
    local role=""
    local model=""
    local desc=""

    while [[ $# -gt 0 ]]; do
        case "$1" in
            --role)  role="$2"; shift 2 ;;
            --model) model="$2"; shift 2 ;;
            --desc)  desc="$2"; shift 2 ;;
            *)
                if [[ -z "$name" ]]; then
                    name="$1"; shift
                else
                    echo "Error: Unexpected argument '$1'" >&2; exit 1
                fi
                ;;
        esac
    done

    if [[ -z "$name" ]]; then
        echo "Error: Agent name is required." >&2
        echo "Usage: team.sh add <name> --role <role>" >&2
        exit 1
    fi

    if [[ -z "$role" ]]; then
        echo "Error: Role is required (--role <role>)." >&2
        exit 1
    fi

    validate_role "$role"

    local store
    store="$(read_store)"

    # Check for duplicates
    local exists
    exists="$(echo "$store" | jq --arg name "$name" '[.members[] | select(.name == $name)] | length')"
    if [[ "$exists" != "0" ]]; then
        echo "Error: Agent '${name}' already exists. Use 'update' to modify." >&2
        exit 1
    fi

    local ts
    ts="$(now_iso)"

    local member
    member=$(jq -n \
        --arg name "$name" \
        --arg role "$role" \
        --arg model "$model" \
        --arg desc "$desc" \
        --arg ts "$ts" \
        '{
            name: $name,
            role: $role,
            model: (if $model == "" then null else $model end),
            description: (if $desc == "" then null else $desc end),
            added_at: $ts,
            active: true
        }')

    echo "$store" | jq --argjson member "$member" '.members += [$member]' | write_store

    echo "Added agent '${name}' with role '${role}'"
}

cmd_remove() {
    if [[ $# -lt 1 ]]; then
        echo "Error: Agent name required." >&2
        echo "Usage: team.sh remove <name>" >&2
        exit 1
    fi

    local name="$1"
    local store
    store="$(read_store)"

    local exists
    exists="$(echo "$store" | jq --arg name "$name" '[.members[] | select(.name == $name)] | length')"
    if [[ "$exists" == "0" ]]; then
        echo "Error: Agent '${name}' not found." >&2
        exit 1
    fi

    echo "$store" | jq --arg name "$name" '.members |= map(select(.name != $name))' | write_store

    echo "Removed agent '${name}'"
}

cmd_list() {
    local filter_role=""

    while [[ $# -gt 0 ]]; do
        case "$1" in
            --role) filter_role="$2"; shift 2 ;;
            *) echo "Error: Unexpected argument '$1'" >&2; exit 1 ;;
        esac
    done

    if [[ -n "$filter_role" ]]; then
        validate_role "$filter_role"
    fi

    local store
    store="$(read_store)"

    local jq_filter='.members[]'
    if [[ -n "$filter_role" ]]; then
        jq_filter=".members[] | select(.role == \"${filter_role}\")"
    fi

    local results
    results="$(echo "$store" | jq -r "[${jq_filter}] | sort_by(.name) | .[] | \"\\(.name)\\t\\(.role)\\t\\(.model // \"-\")\\t\\(.description // \"-\")\"")"

    if [[ -z "$results" ]]; then
        echo "No team members found."
    else
        printf "%-20s %-16s %-20s %s\n" "NAME" "ROLE" "MODEL" "DESCRIPTION"
        printf "%-20s %-16s %-20s %s\n" "----" "----" "-----" "-----------"
        echo "$results" | while IFS=$'\t' read -r name role model desc; do
            printf "%-20s %-16s %-20s %s\n" "$name" "$role" "$model" "$desc"
        done
    fi
}

cmd_show() {
    if [[ $# -lt 1 ]]; then
        echo "Error: Agent name required." >&2
        echo "Usage: team.sh show <name>" >&2
        exit 1
    fi

    local name="$1"
    local store
    store="$(read_store)"

    local member
    member="$(echo "$store" | jq --arg name "$name" '.members[] | select(.name == $name)')"

    if [[ -z "$member" ]]; then
        echo "Error: Agent '${name}' not found." >&2
        exit 1
    fi

    echo "$member" | jq -r '"
Agent:       \(.name)
Role:        \(.role)
Model:       \(.model // "not specified")
Description: \(.description // "(none)")
Added:       \(.added_at)
Active:      \(.active)
"'
}

cmd_update() {
    if [[ $# -lt 1 ]]; then
        echo "Error: Agent name required." >&2
        echo "Usage: team.sh update <name> [--role <role>] [--model <model>] [--desc <text>]" >&2
        exit 1
    fi

    local name="$1"
    shift

    local store
    store="$(read_store)"

    local exists
    exists="$(echo "$store" | jq --arg name "$name" '[.members[] | select(.name == $name)] | length')"
    if [[ "$exists" == "0" ]]; then
        echo "Error: Agent '${name}' not found." >&2
        exit 1
    fi

    local new_role=""
    local new_model=""
    local new_desc=""
    local has_update=false

    while [[ $# -gt 0 ]]; do
        case "$1" in
            --role)  new_role="$2"; has_update=true; shift 2 ;;
            --model) new_model="$2"; has_update=true; shift 2 ;;
            --desc)  new_desc="$2"; has_update=true; shift 2 ;;
            *) echo "Error: Unexpected argument '$1'" >&2; exit 1 ;;
        esac
    done

    if [[ "$has_update" == "false" ]]; then
        echo "Error: No updates specified. Use --role, --model, or --desc." >&2
        exit 1
    fi

    if [[ -n "$new_role" ]]; then
        validate_role "$new_role"
        store="$(echo "$store" | jq --arg name "$name" --arg role "$new_role" '
            .members |= map(if .name == $name then .role = $role else . end)
        ')"
    fi

    if [[ -n "$new_model" ]]; then
        store="$(echo "$store" | jq --arg name "$name" --arg model "$new_model" '
            .members |= map(if .name == $name then .model = $model else . end)
        ')"
    fi

    if [[ -n "$new_desc" ]]; then
        store="$(echo "$store" | jq --arg name "$name" --arg desc "$new_desc" '
            .members |= map(if .name == $name then .description = $desc else . end)
        ')"
    fi

    echo "$store" | write_store

    echo "Updated agent '${name}'"
}

# --- Main ---

require_jq
init_store

if [[ $# -lt 1 ]]; then
    usage
fi

command="$1"
shift

case "$command" in
    add)    cmd_add "$@" ;;
    remove) cmd_remove "$@" ;;
    list)   cmd_list "$@" ;;
    show)   cmd_show "$@" ;;
    update) cmd_update "$@" ;;
    help|-h|--help) usage ;;
    *) echo "Error: Unknown command '${command}'" >&2; usage ;;
esac
