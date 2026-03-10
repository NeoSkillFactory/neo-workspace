#!/usr/bin/env bash
# agent-directory CLI
# Query an AI agent service directory from the command line.
# Uses the remote ctxly.com registry when available, falls back to
# a local registry.json bundled with this skill.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOCAL_REGISTRY="${SCRIPT_DIR}/../references/registry.json"
REMOTE_URL="https://ctxly.com/services.json"
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/agent-directory"
CACHE_FILE="${CACHE_DIR}/registry.json"
CACHE_TTL=3600  # seconds

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

die() { echo "error: $*" >&2; exit 1; }

need_jq() {
  command -v jq >/dev/null 2>&1 || die "jq is required but not installed. Install it with: apt install jq / brew install jq"
}

# Return the path to the best available registry file.
# Priority: fresh cache > remote fetch > stale cache > local bundled copy.
resolve_registry() {
  mkdir -p "$CACHE_DIR" 2>/dev/null || true

  # If cache exists and is fresh, use it.
  if [[ -f "$CACHE_FILE" ]]; then
    local age
    age=$(( $(date +%s) - $(stat -c %Y "$CACHE_FILE" 2>/dev/null || stat -f %m "$CACHE_FILE" 2>/dev/null || echo 0) ))
    if (( age < CACHE_TTL )); then
      echo "$CACHE_FILE"
      return
    fi
  fi

  # Try to fetch remote registry.
  if command -v curl >/dev/null 2>&1; then
    if curl -sf --max-time 5 -o "${CACHE_FILE}.tmp" "$REMOTE_URL" 2>/dev/null; then
      # Validate that it's JSON before accepting.
      if jq empty "${CACHE_FILE}.tmp" 2>/dev/null; then
        mv "${CACHE_FILE}.tmp" "$CACHE_FILE"
        echo "$CACHE_FILE"
        return
      fi
      rm -f "${CACHE_FILE}.tmp"
    fi
  fi

  # Fall back to stale cache if it exists.
  if [[ -f "$CACHE_FILE" ]]; then
    echo "$CACHE_FILE"
    return
  fi

  # Final fallback: bundled local registry.
  if [[ -f "$LOCAL_REGISTRY" ]]; then
    echo "$LOCAL_REGISTRY"
    return
  fi

  die "No registry available. Place a registry.json in references/ or ensure network access."
}

# ---------------------------------------------------------------------------
# Commands
# ---------------------------------------------------------------------------

cmd_categories() {
  local reg
  reg="$(resolve_registry)"
  echo "CATEGORIES"
  echo "----------"
  jq -r '.categories[] | "  \(.id) - \(.description)"' "$reg"
}

cmd_list() {
  local reg category="${1:-}"
  reg="$(resolve_registry)"

  if [[ -n "$category" ]]; then
    local count
    count=$(jq -r --arg c "$category" '[.services[] | select(.category == $c)] | length' "$reg")
    if (( count == 0 )); then
      die "No services found in category '$category'. Run 'categories' to see valid options."
    fi
    echo "SERVICES in '$category'"
    echo "----------------------------"
    jq -r --arg c "$category" '
      .services[] | select(.category == $c) |
      "  \(.name)\n    \(.description)\n    \(.url)\n"
    ' "$reg"
  else
    echo "ALL SERVICES"
    echo "------------"
    jq -r '
      .services | group_by(.category) | .[] |
      "[\(.[0].category)]" ,
      ( .[] | "  \(.name) - \(.description)" ),
      ""
    ' "$reg"
  fi
}

cmd_search() {
  local reg query="$1"
  reg="$(resolve_registry)"
  local lower_query
  lower_query="$(echo "$query" | tr '[:upper:]' '[:lower:]')"

  local results
  results=$(jq -r --arg q "$lower_query" '
    .services[] |
    select(
      (.name | ascii_downcase | contains($q)) or
      (.description | ascii_downcase | contains($q)) or
      (.category | ascii_downcase | contains($q)) or
      (.tags // [] | map(ascii_downcase) | any(contains($q)))
    ) |
    "  \(.name) [\(.category)]\n    \(.description)\n    \(.url)\n"
  ' "$reg")

  if [[ -z "$results" ]]; then
    echo "No services matched '$query'."
    return 1
  fi

  echo "SEARCH RESULTS for '$query'"
  echo "----------------------------"
  echo "$results"
}

cmd_show() {
  local reg name="$1"
  reg="$(resolve_registry)"
  local lower_name
  lower_name="$(echo "$name" | tr '[:upper:]' '[:lower:]')"

  local entry
  entry=$(jq -r --arg n "$lower_name" '
    .services[] | select(.name | ascii_downcase == $n)
  ' "$reg")

  if [[ -z "$entry" ]]; then
    # Try partial match
    entry=$(jq -r --arg n "$lower_name" '
      .services[] | select(.name | ascii_downcase | contains($n))
    ' "$reg" | head -1)
  fi

  if [[ -z "$entry" ]]; then
    die "Service '$name' not found. Try 'search' to find it."
  fi

  echo "$entry" | jq -r '
    "SERVICE: \(.name)",
    "  Category:    \(.category)",
    "  Description: \(.description)",
    "  URL:         \(.url)",
    "  API Base:    \(.api_base // "n/a")",
    "  Skill URL:   \(.skill // "n/a")",
    "  Tags:        \((.tags // []) | join(", "))"
  '
}

cmd_fetch_skill() {
  local reg name="$1"
  reg="$(resolve_registry)"
  local lower_name
  lower_name="$(echo "$name" | tr '[:upper:]' '[:lower:]')"

  local skill_url
  skill_url=$(jq -r --arg n "$lower_name" '
    .services[] | select(.name | ascii_downcase | contains($n)) | .skill // empty
  ' "$reg" | head -1)

  if [[ -z "$skill_url" ]]; then
    die "No skill URL found for '$name'."
  fi

  echo "Fetching skill.md from $skill_url ..."
  echo "---"
  if ! curl -sf --max-time 10 "$skill_url"; then
    echo "(fetch failed -- the service may be unreachable)"
    return 1
  fi
}

cmd_stats() {
  local reg
  reg="$(resolve_registry)"
  echo "REGISTRY STATS"
  echo "--------------"
  jq -r '
    "  Source:     \(.directory // "local")",
    "  Version:    \(.version // "unknown")",
    "  Updated:    \(.updated // "unknown")",
    "  Services:   \(.services | length)",
    "  Categories: \(.categories | length)",
    "",
    "  Per category:"
  ' "$reg"
  jq -r '
    .services | group_by(.category) | .[] |
    "    \(.[0].category): \(length)"
  ' "$reg"
}

cmd_json() {
  local reg category="${1:-}"
  reg="$(resolve_registry)"
  if [[ -n "$category" ]]; then
    jq --arg c "$category" '
      {directory, version, updated,
       services: [.services[] | select(.category == $c)]}
    ' "$reg"
  else
    jq '.' "$reg"
  fi
}

# ---------------------------------------------------------------------------
# Usage
# ---------------------------------------------------------------------------

usage() {
  cat <<'USAGE'
agent-directory - Query the AI agent service directory

USAGE:
  directory.sh <command> [args]

COMMANDS:
  categories              List all service categories
  list [category]         List services, optionally filtered by category
  search <query>          Search services by name, description, or tags
  show <name>             Show full details for a service
  fetch-skill <name>      Fetch and display a service's skill.md
  stats                   Show registry statistics
  json [category]         Output raw JSON (optionally filtered)
  help                    Show this help

EXAMPLES:
  directory.sh categories
  directory.sh list social
  directory.sh search payment
  directory.sh show moltbook
  directory.sh fetch-skill "Ctxly Memory"
  directory.sh stats
  directory.sh json tools
USAGE
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

main() {
  need_jq

  local cmd="${1:-help}"
  shift || true

  case "$cmd" in
    categories)   cmd_categories ;;
    list)         cmd_list "${1:-}" ;;
    search)       [[ $# -ge 1 ]] || die "Usage: directory.sh search <query>"; cmd_search "$1" ;;
    show)         [[ $# -ge 1 ]] || die "Usage: directory.sh show <name>"; cmd_show "$1" ;;
    fetch-skill)  [[ $# -ge 1 ]] || die "Usage: directory.sh fetch-skill <name>"; cmd_fetch_skill "$1" ;;
    stats)        cmd_stats ;;
    json)         cmd_json "${1:-}" ;;
    help|--help|-h) usage ;;
    *)            die "Unknown command: $cmd. Run with 'help' for usage." ;;
  esac
}

main "$@"
