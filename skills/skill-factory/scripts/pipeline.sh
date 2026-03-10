#!/usr/bin/env bash
# pipeline.sh — Skill Factory Pipeline Orchestrator
#
# Runs 7 agents sequentially to build a skill from idea to market-ready package.
# Each agent is an isolated CLI call. No nested sessions. No parallelism.
#
# Pattern:
#   orchestrator reads input files → injects content into prompt →
#   calls agent --json → captures text reply → writes output file → gate check
#
# Usage:
#   pipeline.sh --workspace <path> [--from <stage>] [--to <stage>] [--dry-run]
#
# Stages (in order):
#   market → planner → arch → builder → auditor → docs → pricer

set -euo pipefail

STAGES=(market planner arch builder auditor docs pricer)

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

usage() {
  cat <<'EOF'
Usage: pipeline.sh --workspace <path> [OPTIONS]

Options:
  --workspace <path>   Workspace directory created by init_pipeline.py (required)
  --from <stage>       Start pipeline from this stage (default: market)
  --to <stage>         Stop pipeline after this stage (default: pricer)
  --dry-run            Print prompts without calling agents
  -h, --help           Show this help

Stages: market → planner → arch → builder → auditor → docs → pricer
EOF
}

log()  { echo "[pipeline] $*"; }
info() { echo "[pipeline] INFO  $*"; }
warn() { echo "[pipeline] WARN  $*" >&2; }
ok()   { echo "[pipeline] OK    $*"; }
fail() { echo "[pipeline] FAIL  $*" >&2; }

stage_index() {
  local name="$1"
  local i
  for i in "${!STAGES[@]}"; do
    [[ "${STAGES[$i]}" == "$name" ]] && echo "$i" && return 0
  done
  echo "-1"
}

validate_stage() {
  local name="$1"
  local idx
  idx=$(stage_index "$name")
  if [[ "$idx" == "-1" ]]; then
    fail "Unknown stage: '$name'. Valid stages: ${STAGES[*]}"
    exit 1
  fi
}

mark_stage_done() {
  local stage="$1"
  local ws="$2"
  echo "$stage=$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$ws/.pipeline_state"
}

# Read a file and inline its content with a labeled header.
# Used to inject workspace files directly into prompts.
inline_file() {
  local label="$1"
  local path="$2"
  if [[ -f "$path" && -s "$path" ]]; then
    # Use printf with explicit format to avoid treating content as flags
    printf '%s\n%s\n%s\n\n' "=== $label ===" "$(cat "$path")" "=== end $label ==="
  else
    printf '[%s: not found or empty at %s]\n\n' "$label" "$path"
  fi
}

# Reset an agent's session so it starts clean (no prior conversation state).
# This prevents session pollution between pipeline runs and avoids the
# bootstrap-confusion problem when a fresh agent workspace has no history.
reset_agent_session() {
  local agent_id="$1"
  local sessions_dir="$HOME/.openclaw/agents/$agent_id/sessions"

  if [[ ! -d "$sessions_dir" ]]; then
    return 0
  fi

  # Remove .jsonl conversation logs
  rm -f "$sessions_dir"/*.jsonl 2>/dev/null || true

  # Remove the session registry so the gateway creates a fresh session
  local sessions_json="$sessions_dir/sessions.json"
  if [[ -f "$sessions_json" ]]; then
    python3 - "$agent_id" "$sessions_json" <<'PYEOF'
import json, sys
agent_id, path = sys.argv[1], sys.argv[2]
with open(path) as f:
    data = json.load(f)
key = f"agent:{agent_id}:main"
if key in data:
    del data[key]
    with open(path, 'w') as f:
        json.dump(data, f, indent=2)
PYEOF
  fi
}

# Call an agent, capture its JSON reply, extract and return the text payload.
# IMPORTANT: all logging inside this function goes to stderr so that the
# caller can do reply=$(call_agent ...) without capturing log lines.
call_agent() {
  local agent_id="$1"
  local prompt="$2"

  # Always reset session before calling so we start clean
  reset_agent_session "$agent_id"

  info "Calling: openclaw agent --agent $agent_id" >&2
  local raw
  raw=$(openclaw agent --agent "$agent_id" --json --timeout 600 -m "$prompt" 2>&1)

  # Extract text payload from JSON — only the final text reply goes to stdout
  local text
  text=$(printf '%s' "$raw" | python3 -c "
import json, sys
try:
    data = json.load(sys.stdin)
    payloads = data.get('result', {}).get('payloads', [])
    if payloads:
        print(payloads[0].get('text', '').rstrip())
except Exception as e:
    sys.stderr.write('JSON parse error: ' + str(e) + '\n')
")

  if [[ -z "$text" ]]; then
    fail "Agent '$agent_id' returned empty text. Raw JSON:" >&2
    printf '%s\n' "$raw" >&2
    return 1
  fi

  # Only this line goes to stdout — captured by caller
  printf '%s\n' "$text"
}

# ---------------------------------------------------------------------------
# Gate checks
# ---------------------------------------------------------------------------

gate_market()  { local ws="$1"; [[ -s "$ws/market.md" ]]      || { fail "Gate [market]: market.md missing/empty"; return 1; }; }
gate_planner() { local ws="$1"; [[ -s "$ws/plan.md" ]]        || { fail "Gate [planner]: plan.md missing/empty"; return 1; }; }
gate_arch()    { local ws="$1"; [[ -s "$ws/arch.md" ]]        || { fail "Gate [arch]: arch.md missing/empty"; return 1; }; }
gate_builder() {
  local ws="$1"
  [[ -s "$ws/skill/SKILL.md" ]] \
    || { fail "Gate [builder]: skill/SKILL.md missing/empty"; return 1; }
  [[ -s "$ws/build_report.md" ]] \
    || { fail "Gate [builder]: build_report.md missing/empty"; return 1; }
  grep -q "Status: PASS" "$ws/build_report.md" \
    || { fail "Gate [builder]: build_report.md does not contain 'Status: PASS'"; \
         head -5 "$ws/build_report.md" | sed 's/^/  /' >&2; return 1; }
}
gate_auditor() {
  local ws="$1"
  [[ -s "$ws/audit.md" ]] || { fail "Gate [auditor]: audit.md missing/empty"; return 1; }
  grep -q "OVERALL:" "$ws/audit.md" || { fail "Gate [auditor]: missing OVERALL verdict"; return 1; }
}
gate_docs() {
  local ws="$1"
  # Docs stage is skipped in run_stage() — the Claude Code Quality Gate
  # handles documentation review inline. This gate only verifies the
  # placeholder was written so downstream stages see docs_review.md.
  info "Gate [docs]: skipped (docs review handled by Quality Gate)"
  [[ -s "$ws/docs_review.md" ]] \
    || { fail "Gate [docs]: docs_review.md missing/empty"; return 1; }
}
gate_pricer() {
  local ws="$1"
  [[ -s "$ws/pricing.md" ]] || { fail "Gate [pricer]: pricing.md missing/empty"; return 1; }
  grep -qE '\$[0-9]|USD' "$ws/pricing.md" || { fail "Gate [pricer]: missing price in pricing.md"; return 1; }
}

# ---------------------------------------------------------------------------
# Prompt builders — each inlines the required workspace files
# ---------------------------------------------------------------------------

prompt_market() {
  local ws="$1"
  cat <<PROMPT
You are a market research analyst specializing in AI developer tools.

Here is the skill idea to evaluate:

$(inline_file "idea.md" "$ws/idea.md")

Write a market research report covering:
1. Problem validation — Is the problem real and felt by enough users?
2. Target audience — Primary users? Secondary users?
3. Competitive landscape — What exists already (skills, tools, libraries)?
4. Differentiation — What would make this skill stand out?
5. Demand signals — Evidence of demand (tool popularity, forum activity, etc.)
6. Market verdict — GO / NO-GO with a one-paragraph rationale

Keep it factual and concise. Use markdown headers. Reply with ONLY the report — no preamble, no meta-commentary.
PROMPT
}

prompt_planner() {
  local ws="$1"
  cat <<PROMPT
You are a product planner for AI developer tools.

Here is the skill idea and market research:

$(inline_file "idea.md" "$ws/idea.md")
$(inline_file "market.md" "$ws/market.md")

Write a product plan covering:
1. Skill name (hyphen-case, max 32 chars)
2. One-sentence description (for SKILL.md frontmatter — max 200 chars)
   IMPORTANT: The description MUST end with "Use when: ..." followed by 3-5 trigger phrases.
   Example: "Converts Python 2 code to Python 3 with compatibility checks. Use when: convert python 2, migrate py2 to py3, upgrade python code, python 2 compatibility."
3. Core capabilities — what the skill enables an agent to do (3-7 items)
4. Out of scope — what this skill explicitly does NOT do
5. Trigger scenarios — exact user requests that should activate this skill (5+ examples)
6. Required resources — which of scripts/, references/, assets/ are needed and why
7. Key files — list every file the skill will contain with one-line purpose
8. Acceptance criteria — how to verify the skill is complete
9. OpenClaw metadata — emoji icon, required binaries (node, python3, etc.), homepage URL

Reply with ONLY the product plan in markdown — no preamble.
PROMPT
}

prompt_arch() {
  local ws="$1"
  cat <<PROMPT
You are a software architect specializing in AI skill design.

Here is the product plan:

$(inline_file "plan.md" "$ws/plan.md")

Write an architecture document covering:
1. Directory layout — exact file tree
2. SKILL.md structure — MUST use this exact YAML frontmatter format:
   ```yaml
   ---
   name: skill-name-here
   description: "One-line description. Use when: trigger phrase 1, trigger phrase 2, trigger phrase 3."
   version: 1.0.0
   metadata: { "openclaw": { "emoji": "🔧", "requires": { "bins": ["node"] } } }
   ---
   ```
   The description field MUST end with "Use when: ..." listing 3-5 trigger phrases that tell
   OpenClaw agents WHEN to activate this skill. This is critical for discoverability.
   After frontmatter: sections for usage, examples, API reference, edge cases.
3. Scripts design — for each script: name, language, inputs, outputs, core logic
4. References design — for each reference file: name, content summary, when to load it
5. Data flow — how information moves between skill components
6. Integration points — how an agent uses this skill in practice

Reply with ONLY the architecture document in markdown — no preamble.
PROMPT
}

# Builder: Claude Code session builds the skill end-to-end (no openclaw agent).
# Inlines idea.md + plan.md + arch.md, tells Claude Code to implement, install,
# run, test, fix, and write build_report.md with Status: PASS or FAIL.

prompt_claude_builder() {
  local ws="$1"
  cat <<CLAUDE_PROMPT
You are implementing a complete OpenClaw skill. Work in directory: $ws/skill

$(inline_file "idea.md" "$ws/idea.md")
$(inline_file "plan.md" "$ws/plan.md")
$(inline_file "arch.md" "$ws/arch.md")

Tasks:
1. Create all files defined in arch.md in $ws/skill/
   - SKILL.md with YAML frontmatter in this EXACT format:
     ---
     name: skill-name
     description: "Description. Use when: trigger1, trigger2, trigger3."
     version: 1.0.0
     metadata: { "openclaw": { "emoji": "🔧", "requires": { "bins": ["node"] } } }
     ---
     The description MUST include "Use when:" with trigger phrases for OpenClaw discoverability.
     The metadata.openclaw.requires.bins must list actual required binaries (node, python3, bash, etc.)
   - package.json with name, version, description, main, scripts, keywords
   - README.md with title, description, features, installation, usage examples, license
   - All scripts fully implemented (no stubs, no TODOs, no placeholder code)
   - References and assets as specified in arch.md
2. Install dependencies: cd $ws/skill && npm install
3. Run the main script and verify it executes without errors
4. Write tests if defined in arch.md, run them until all pass
5. Fix all errors — iterate until the code runs cleanly

Write $ws/build_report.md with exactly this format:
Status: PASS
## Created Files
<List all created files with relative paths>
## Tests
<Test results or "no tests defined">
## npm install
<Summary of output (last 10 lines)>
## Duration
<Seconds since start>
## Problems & Fixes
<What was found and fixed>

If critical errors remain that you could not fix:
Status: FAIL
<Error description>

IMPORTANT: build_report.md MUST be written. The first line must be "Status: PASS" or "Status: FAIL".
CLAUDE_PROMPT
}

prompt_auditor() {
  local ws="$1"
  local skill_content=""
  local total_size=0
  local MAX_TOTAL=80000   # 80 KB — stay well under shell ARG_MAX
  local MAX_FILE=5000     # 5 KB per individual file

  # 0. Include build_report.md first (Claude Code build results + test output)
  local report_path="$ws/build_report.md"
  if [[ -f "$report_path" && -s "$report_path" ]]; then
    local rc; rc=$(head -c $MAX_FILE "$report_path")
    skill_content+="$(printf '=== build_report.md ===\n%s\n=== end build_report.md ===\n\n' "$rc")"
    total_size=${#skill_content}
  fi

  if [[ -d "$ws/skill" ]]; then
    # 1. Always include SKILL.md
    local skill_md="$ws/skill/SKILL.md"
    if [[ -f "$skill_md" && -s "$skill_md" ]]; then
      local md_content; md_content=$(head -c $MAX_FILE "$skill_md")
      skill_content+="$(printf '=== SKILL.md ===\n%s\n=== end SKILL.md ===\n\n' "$md_content")"
      total_size=${#skill_content}
    fi

    # 2. Include source files — skip references/, assets/, templates, binary/data files
    while IFS= read -r -d '' f; do
      local rel="${f#$ws/skill/}"
      [[ "$rel" == SKILL.md ]]          && continue  # already added
      [[ "$rel" == references/* ]]      && continue  # skip provider/template data
      [[ "$rel" == assets/* ]]          && continue
      [[ "$rel" == *.tpl ]]             && continue
      [[ "$rel" == *.json ]] && [[ "$rel" != package.json ]] && continue

      if (( total_size >= MAX_TOTAL )); then
        skill_content+="[… additional files omitted due to size limit]\n\n"
        break
      fi

      local file_content; file_content=$(head -c $MAX_FILE "$f")
      local entry; entry="$(printf '=== %s ===\n%s\n=== end %s ===\n\n' "$rel" "$file_content" "$rel")"
      skill_content+="$entry"
      total_size=${#skill_content}
    done < <(find "$ws/skill" -type f -print0 | sort -z)
  fi

  cat <<PROMPT
You are a quality auditor for AI developer skills.

Here are the build report and all files in the built skill:

${skill_content}

Audit the skill against this checklist:
0. Build quality — did all tests pass, did npm install succeed? (from build_report.md)
1. SKILL.md completeness — YAML frontmatter must have: name, description (with "Use when:" triggers), version, metadata with openclaw.requires.bins. All sections present and complete.
2. Trigger accuracy — does the description include relevant "Use when:" trigger phrases? Would an OpenClaw agent correctly activate this skill based on the triggers?
3. Script quality — correct shebang, error handling, real logic (not stubs), proper exit codes
4. Reference quality — comprehensive content, no placeholder TODOs
5. Internal consistency — do all files agree with each other? Does package.json match SKILL.md?
6. Security — no hardcoded secrets, no unsafe shell expansions, no command injection
7. OpenClaw compatibility — is this a valid OpenClaw skill? Can it be installed in ~/.openclaw/skills/?
8. Gaps — what is missing or incomplete?

For each item: PASS / WARN / FAIL with a one-line explanation.

End your report with:
- OVERALL: PASS or OVERALL: FAIL
- If FAIL: a numbered list of required fixes
- If PASS: a numbered list of recommended improvements

Reply with ONLY the audit report in markdown — no preamble.
PROMPT
}

prompt_docs() {
  local ws="$1"
  # Inline SKILL.md and audit
  cat <<PROMPT
You are a technical documentation specialist for AI developer tools.

Here is the skill's main file and audit report:

$(inline_file "SKILL.md" "$ws/skill/SKILL.md")
$(inline_file "audit.md" "$ws/audit.md")

If the audit contains "OVERALL: FAIL", reply with exactly:
BLOCKED: Audit failed. Fix required issues in audit.md before docs review.

Otherwise, review the documentation quality and write a docs review covering:
1. Clarity — can a new user understand what this skill does in 30 seconds?
2. Examples — are there concrete, realistic usage examples?
3. Decision guidance — does the skill tell agents WHEN to use each feature?
4. Edge cases — are failure modes and limitations documented?
5. Suggested rewrites — for each unclear passage, quote original then provide improved version

Reply with ONLY the docs review in markdown — no preamble.
PROMPT
}

prompt_pricer() {
  local ws="$1"
  cat <<PROMPT
You are a pricing strategist for AI developer tools sold on the openclaw marketplace.

Here is the full context:

$(inline_file "market.md" "$ws/market.md")
$(inline_file "plan.md" "$ws/plan.md")
$(inline_file "audit.md" "$ws/audit.md")
$(inline_file "SKILL.md" "$ws/skill/SKILL.md")

Write a pricing and positioning report covering:
1. Skill quality tier — Starter / Standard / Pro (based on audit and complexity)
2. Recommended price — specific USD number with rationale
3. Positioning statement — one paragraph for the marketplace listing
4. Key selling points — 3-5 bullet points
5. Suggested tags/categories — for marketplace discovery
6. Launch strategy — free tier, bundle, or direct sale?
7. Risks — what could reduce perceived value or sales?

Reply with ONLY the pricing report in markdown — no preamble.
PROMPT
}

# ---------------------------------------------------------------------------
# Stage runner
# ---------------------------------------------------------------------------

run_stage() {
  local stage="$1"
  local ws="$2"
  local dry_run="$3"

  log "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  log "Stage: $stage"
  log "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

  # Builder: Claude Code session — builds the skill end-to-end with real tool use.
  if [[ "$stage" == "builder" ]]; then
    if [[ "$dry_run" == "true" ]]; then
      local pp; pp="$(prompt_claude_builder "$ws")"
      echo "[DRY-RUN] claude --print ... — $(printf '%s' "$pp" | wc -c) chars"
      return 0
    fi

    mkdir -p "$ws/skill"
    local cc_prompt; cc_prompt="$(prompt_claude_builder "$ws")"
    local claude_bin; claude_bin="$(command -v claude 2>/dev/null \
      || echo /home/neo/.npm-global/bin/claude)"

    info "Claude Code builder starting (timeout=1800s, up to 2 attempts)..."

    # Unset CLAUDECODE so claude --print can run even if called from within a Claude session
    unset CLAUDECODE

    local cc_exit=1
    local attempt=0
    local max_attempts=2
    while [[ $attempt -lt $max_attempts ]]; do
      attempt=$(( attempt + 1 ))
      [[ $attempt -gt 1 ]] && info "Claude Code retry attempt $attempt/$max_attempts..."

      # Use subshell + timeout directly around claude (avoids bash -c re-evaluation of metacharacters)
      (cd "$ws" && timeout 1800 "$claude_bin" \
          --print "$cc_prompt" \
          --allowedTools "Edit,Write,Bash,Read" \
          --dangerously-skip-permissions \
          --output-format text \
          --no-session-persistence \
          2>&1)
      cc_exit=$?

      if [[ $cc_exit -eq 124 ]]; then
        warn "Claude Code timed out after 1800s (attempt $attempt/$max_attempts)"
        [[ $attempt -lt $max_attempts ]] && continue
      elif [[ $cc_exit -ne 0 ]]; then
        warn "Claude Code exited with code $cc_exit (attempt $attempt/$max_attempts)"
        [[ $attempt -lt $max_attempts ]] && [[ ! -f "$ws/build_report.md" ]] && continue
      fi
      break
    done
    info "Claude Code final exit: $cc_exit (after $attempt attempt(s))"

    if [[ -d "$ws/skill" ]]; then
      info "Files written:"
      find "$ws/skill" -type f | sort | sed 's/^/  /'
    fi
    if [[ -f "$ws/build_report.md" ]]; then
      info "build_report.md:"
      head -8 "$ws/build_report.md" | sed 's/^/  /'
    fi
  elif [[ "$stage" == "docs" ]]; then
    info "Skipping docs agent (handled by Claude Code Quality Gate)"
    echo "Documentation review handled by Claude Code Quality Gate." > "$ws/docs_review.md"
  else
    # All other stages: single agent call, write text reply to output file
    local prompt
    prompt="$(prompt_${stage} "$ws")"

    if [[ "$dry_run" == "true" ]]; then
      echo "[DRY-RUN] openclaw agent --agent $stage --json -m \"...\""
      echo "  Prompt length: $(printf '%s' "$prompt" | wc -c) chars"
      echo "  Prompt preview (first 5 lines):"
      printf '%s\n' "$prompt" | head -5 | sed 's/^/    /'
      return 0
    fi

    local reply
    reply=$(call_agent "$stage" "$prompt")
    info "Agent replied ($(printf '%s' "$reply" | wc -l) lines)"

    local output_map
    declare -A output_map=(
      [market]="$ws/market.md"
      [planner]="$ws/plan.md"
      [arch]="$ws/arch.md"
      [auditor]="$ws/audit.md"
      [docs]="$ws/docs_review.md"
      [pricer]="$ws/pricing.md"
    )
    local outfile="${output_map[$stage]}"
    printf '%s\n' "$reply" > "$outfile"
    info "Written to: $outfile"
  fi

  info "Gate check: $stage"
  if ! "gate_${stage}" "$ws"; then
    fail "Stage '$stage' gate failed. Aborting pipeline."
    fail "Re-run with: --from $stage"
    exit 1
  fi

  mark_stage_done "$stage" "$ws"
  ok "Stage '$stage' complete."
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

main() {
  local workspace=""
  local from_stage="market"
  local to_stage="pricer"
  local dry_run="false"

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --workspace)  workspace="${2:-}"; shift 2 ;;
      --from)       from_stage="${2:-}"; shift 2 ;;
      --to)         to_stage="${2:-}"; shift 2 ;;
      --dry-run)    dry_run="true"; shift ;;
      -h|--help)    usage; exit 0 ;;
      *) fail "Unknown option: $1"; usage; exit 1 ;;
    esac
  done

  if [[ -z "$workspace" ]]; then
    fail "--workspace is required"; usage; exit 1
  fi

  workspace="$(realpath "$workspace")"

  if [[ ! -d "$workspace" ]]; then
    fail "Workspace not found: $workspace — run init_pipeline.py first"; exit 1
  fi
  if [[ ! -f "$workspace/idea.md" ]]; then
    fail "idea.md missing in $workspace — run init_pipeline.py first"; exit 1
  fi

  validate_stage "$from_stage"
  validate_stage "$to_stage"

  local from_idx to_idx
  from_idx=$(stage_index "$from_stage")
  to_idx=$(stage_index "$to_stage")

  if [[ "$from_idx" -gt "$to_idx" ]]; then
    fail "--from '$from_stage' comes after --to '$to_stage'"; exit 1
  fi

  log "Workspace:  $workspace"
  log "Stages:     $from_stage → $to_stage"
  [[ "$dry_run" == "true" ]] && log "Mode:       DRY-RUN"
  echo

  for i in "${!STAGES[@]}"; do
    local stage="${STAGES[$i]}"
    [[ "$i" -lt "$from_idx" ]] && continue
    [[ "$i" -gt "$to_idx" ]] && break
    run_stage "$stage" "$workspace" "$dry_run"
    echo
  done

  log "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  if [[ "$dry_run" == "true" ]]; then
    ok "Dry-run complete."
  else
    ok "Pipeline complete."
    log "Workspace:  $workspace"
    log "Outputs:"
    log "  pricing.md    ← summary + marketplace info"
    log "  skill/        ← the built skill"
    log "  audit.md      ← quality report"
  fi
}

main "$@"
