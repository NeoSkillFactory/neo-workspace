#!/usr/bin/env bash
#
# orchestrate.sh - Task orchestration CLI for multi-agent teams
#
# Usage: orchestrate.sh <command> [options]
#
# Commands:
#   create   <title> [--desc <description>]   Create a new task (state: inbox)
#   assign   <task_id> <agent_name>           Assign task to an agent
#   status   <task_id> <new_state> [--comment <text>]  Update task state
#   list     [--state <state>] [--agent <name>]  List tasks (optionally filtered)
#   show     <task_id>                         Show task details and history
#   comment  <task_id> <text>                  Add a comment to a task
#   delete   <task_id>                         Delete a task
#
# States: inbox, assigned, in_progress, review, done, failed

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DATA_DIR="${ORCH_DATA_DIR:-${SCRIPT_DIR}/../data}"
TASK_STORE="${DATA_DIR}/tasks.json"

VALID_STATES=("inbox" "assigned" "in_progress" "review" "done" "failed")

# --- Helpers ---

init_store() {
    mkdir -p "$DATA_DIR"
    if [[ ! -f "$TASK_STORE" ]]; then
        echo '{"tasks":[],"next_id":1}' > "$TASK_STORE"
    fi
}

now_iso() {
    date -u +"%Y-%m-%dT%H:%M:%SZ"
}

validate_state() {
    local state="$1"
    for s in "${VALID_STATES[@]}"; do
        [[ "$s" == "$state" ]] && return 0
    done
    echo "Error: Invalid state '$state'. Valid states: ${VALID_STATES[*]}" >&2
    return 1
}

# Check if jq is available
require_jq() {
    if ! command -v jq &>/dev/null; then
        echo "Error: jq is required but not installed. Install it with: sudo apt install jq" >&2
        exit 1
    fi
}

read_store() {
    cat "$TASK_STORE"
}

write_store() {
    local tmp="${TASK_STORE}.tmp"
    cat > "$tmp"
    mv "$tmp" "$TASK_STORE"
}

usage() {
    cat <<'USAGE'
Usage: orchestrate.sh <command> [options]

Commands:
  create   <title> [--desc <description>]         Create a new task
  assign   <task_id> <agent_name>                  Assign task to an agent
  status   <task_id> <new_state> [--comment <msg>] Update task state
  list     [--state <state>] [--agent <name>]      List tasks (filtered)
  show     <task_id>                               Show task details + history
  comment  <task_id> <text>                        Add a comment to a task
  delete   <task_id>                               Delete a task

States: inbox, assigned, in_progress, review, done, failed

Environment:
  ORCH_DATA_DIR   Override data directory (default: ../data relative to script)
USAGE
    exit 1
}

# --- Commands ---

cmd_create() {
    local title=""
    local desc=""

    while [[ $# -gt 0 ]]; do
        case "$1" in
            --desc) desc="$2"; shift 2 ;;
            *)
                if [[ -z "$title" ]]; then
                    title="$1"; shift
                else
                    echo "Error: Unexpected argument '$1'" >&2; exit 1
                fi
                ;;
        esac
    done

    if [[ -z "$title" ]]; then
        echo "Error: Task title is required." >&2
        echo "Usage: orchestrate.sh create <title> [--desc <description>]" >&2
        exit 1
    fi

    local ts
    ts="$(now_iso)"

    local store
    store="$(read_store)"

    local task_id
    task_id="$(echo "$store" | jq -r '.next_id')"

    local history_entry
    history_entry=$(jq -n --arg ts "$ts" '{timestamp: $ts, action: "created", state: "inbox", comment: "Task created"}')

    local new_task
    new_task=$(jq -n \
        --argjson id "$task_id" \
        --arg title "$title" \
        --arg desc "$desc" \
        --arg ts "$ts" \
        --argjson hist "[$history_entry]" \
        '{
            id: $id,
            title: $title,
            description: $desc,
            state: "inbox",
            assigned_to: null,
            created_at: $ts,
            updated_at: $ts,
            history: $hist
        }')

    echo "$store" | jq --argjson task "$new_task" '
        .tasks += [$task] | .next_id += 1
    ' | write_store

    echo "Created task #${task_id}: ${title}"
}

cmd_assign() {
    if [[ $# -lt 2 ]]; then
        echo "Error: Task ID and agent name required." >&2
        echo "Usage: orchestrate.sh assign <task_id> <agent_name>" >&2
        exit 1
    fi

    local task_id="$1"
    local agent="$2"
    local ts
    ts="$(now_iso)"

    local store
    store="$(read_store)"

    # Check task exists
    local exists
    exists="$(echo "$store" | jq --argjson id "$task_id" '[.tasks[] | select(.id == ($id | tonumber))] | length')"
    if [[ "$exists" == "0" ]]; then
        echo "Error: Task #${task_id} not found." >&2
        exit 1
    fi

    local history_entry
    history_entry=$(jq -n --arg ts "$ts" --arg agent "$agent" \
        '{timestamp: $ts, action: "assigned", state: "assigned", comment: ("Assigned to " + $agent)}')

    echo "$store" | jq --argjson id "$task_id" --arg agent "$agent" --arg ts "$ts" --argjson hist "$history_entry" '
        .tasks |= map(
            if .id == ($id | tonumber) then
                .state = "assigned" |
                .assigned_to = $agent |
                .updated_at = $ts |
                .history += [$hist]
            else . end
        )
    ' | write_store

    echo "Task #${task_id} assigned to ${agent}"
}

cmd_status() {
    if [[ $# -lt 2 ]]; then
        echo "Error: Task ID and new state required." >&2
        echo "Usage: orchestrate.sh status <task_id> <new_state> [--comment <msg>]" >&2
        exit 1
    fi

    local task_id="$1"
    local new_state="$2"
    shift 2

    validate_state "$new_state"

    local comment_text="State changed to ${new_state}"
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --comment) comment_text="$2"; shift 2 ;;
            *) echo "Error: Unexpected argument '$1'" >&2; exit 1 ;;
        esac
    done

    local ts
    ts="$(now_iso)"

    local store
    store="$(read_store)"

    local exists
    exists="$(echo "$store" | jq --argjson id "$task_id" '[.tasks[] | select(.id == ($id | tonumber))] | length')"
    if [[ "$exists" == "0" ]]; then
        echo "Error: Task #${task_id} not found." >&2
        exit 1
    fi

    local history_entry
    history_entry=$(jq -n --arg ts "$ts" --arg state "$new_state" --arg comment "$comment_text" \
        '{timestamp: $ts, action: "status_change", state: $state, comment: $comment}')

    echo "$store" | jq --argjson id "$task_id" --arg state "$new_state" --arg ts "$ts" --argjson hist "$history_entry" '
        .tasks |= map(
            if .id == ($id | tonumber) then
                .state = $state |
                .updated_at = $ts |
                .history += [$hist]
            else . end
        )
    ' | write_store

    echo "Task #${task_id} -> ${new_state}"
}

cmd_list() {
    local filter_state=""
    local filter_agent=""

    while [[ $# -gt 0 ]]; do
        case "$1" in
            --state) filter_state="$2"; shift 2 ;;
            --agent) filter_agent="$2"; shift 2 ;;
            *) echo "Error: Unexpected argument '$1'" >&2; exit 1 ;;
        esac
    done

    if [[ -n "$filter_state" ]]; then
        validate_state "$filter_state"
    fi

    local store
    store="$(read_store)"

    local jq_filter='.tasks[]'
    if [[ -n "$filter_state" && -n "$filter_agent" ]]; then
        jq_filter=".tasks[] | select(.state == \"${filter_state}\" and .assigned_to == \"${filter_agent}\")"
    elif [[ -n "$filter_state" ]]; then
        jq_filter=".tasks[] | select(.state == \"${filter_state}\")"
    elif [[ -n "$filter_agent" ]]; then
        jq_filter=".tasks[] | select(.assigned_to == \"${filter_agent}\")"
    fi

    local results
    results="$(echo "$store" | jq -r "[${jq_filter}] | sort_by(.id) | .[] | \"#\\(.id)\\t[\\(.state)]\\t\\(.assigned_to // \"-\")\\t\\(.title)\"")"

    if [[ -z "$results" ]]; then
        echo "No tasks found."
    else
        printf "%-6s %-14s %-16s %s\n" "ID" "STATE" "ASSIGNED" "TITLE"
        printf "%-6s %-14s %-16s %s\n" "---" "-----" "--------" "-----"
        echo "$results" | while IFS=$'\t' read -r id state agent title; do
            printf "%-6s %-14s %-16s %s\n" "$id" "$state" "$agent" "$title"
        done
    fi
}

cmd_show() {
    if [[ $# -lt 1 ]]; then
        echo "Error: Task ID required." >&2
        echo "Usage: orchestrate.sh show <task_id>" >&2
        exit 1
    fi

    local task_id="$1"
    local store
    store="$(read_store)"

    local task
    task="$(echo "$store" | jq --argjson id "$task_id" '.tasks[] | select(.id == ($id | tonumber))')"

    if [[ -z "$task" ]]; then
        echo "Error: Task #${task_id} not found." >&2
        exit 1
    fi

    echo "$task" | jq -r '"
Task #\(.id): \(.title)
State:       \(.state)
Assigned to: \(.assigned_to // "unassigned")
Created:     \(.created_at)
Updated:     \(.updated_at)
Description: \(.description // "(none)")
"'

    echo "History:"
    echo "$task" | jq -r '.history[] | "  [\(.timestamp)] \(.action): \(.comment)"'
}

cmd_comment() {
    if [[ $# -lt 2 ]]; then
        echo "Error: Task ID and comment text required." >&2
        echo "Usage: orchestrate.sh comment <task_id> <text>" >&2
        exit 1
    fi

    local task_id="$1"
    local text="$2"
    local ts
    ts="$(now_iso)"

    local store
    store="$(read_store)"

    local exists
    exists="$(echo "$store" | jq --argjson id "$task_id" '[.tasks[] | select(.id == ($id | tonumber))] | length')"
    if [[ "$exists" == "0" ]]; then
        echo "Error: Task #${task_id} not found." >&2
        exit 1
    fi

    local history_entry
    history_entry=$(jq -n --arg ts "$ts" --arg comment "$text" \
        '{timestamp: $ts, action: "comment", state: null, comment: $comment}')

    # Get current state for the history entry
    local current_state
    current_state="$(echo "$store" | jq -r --argjson id "$task_id" '.tasks[] | select(.id == ($id | tonumber)) | .state')"

    history_entry=$(jq -n --arg ts "$ts" --arg comment "$text" --arg state "$current_state" \
        '{timestamp: $ts, action: "comment", state: $state, comment: $comment}')

    echo "$store" | jq --argjson id "$task_id" --arg ts "$ts" --argjson hist "$history_entry" '
        .tasks |= map(
            if .id == ($id | tonumber) then
                .updated_at = $ts |
                .history += [$hist]
            else . end
        )
    ' | write_store

    echo "Comment added to task #${task_id}"
}

cmd_delete() {
    if [[ $# -lt 1 ]]; then
        echo "Error: Task ID required." >&2
        echo "Usage: orchestrate.sh delete <task_id>" >&2
        exit 1
    fi

    local task_id="$1"
    local store
    store="$(read_store)"

    local exists
    exists="$(echo "$store" | jq --argjson id "$task_id" '[.tasks[] | select(.id == ($id | tonumber))] | length')"
    if [[ "$exists" == "0" ]]; then
        echo "Error: Task #${task_id} not found." >&2
        exit 1
    fi

    echo "$store" | jq --argjson id "$task_id" '
        .tasks |= map(select(.id != ($id | tonumber)))
    ' | write_store

    echo "Task #${task_id} deleted."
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
    create)  cmd_create "$@" ;;
    assign)  cmd_assign "$@" ;;
    status)  cmd_status "$@" ;;
    list)    cmd_list "$@" ;;
    show)    cmd_show "$@" ;;
    comment) cmd_comment "$@" ;;
    delete)  cmd_delete "$@" ;;
    help|-h|--help) usage ;;
    *) echo "Error: Unknown command '${command}'" >&2; usage ;;
esac
