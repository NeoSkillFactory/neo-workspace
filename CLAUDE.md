# CLAUDE.md - NeoSkillFactory Development Rules

## Skill Completeness

A skill is considered **complete** only when ALL of the following are true:

- Every file referenced in SKILL.md and README.md exists and is functional
- All scripts are executable and run without errors
- No skill may consist of documentation alone - there must be working code

## Licensing

- Every skill MUST include a `LICENSE` file
- License: MIT
- Copyright holder: NeoSkillFactory

## Security

- NEVER hardcode API keys, tokens, passwords, or any credentials in source code
- All sensitive configuration MUST use environment variables
- Skills handling financial data or credentials MUST document secure storage practices
- `.env` files MUST be in `.gitignore` and never committed

## Documentation Quality

- README.md and SKILL.md must contain real, accurate descriptions - no AI placeholder text
- Include working usage examples with actual commands
- ClawHub badge only if the skill has complete, working code
- SKILL.md must accurately reflect what the implementation does - never overclaim

## Pre-Commit Checklist

Before every commit, verify:

1. [ ] All files referenced in SKILL.md exist
2. [ ] All scripts are executable and run
3. [ ] LICENSE file (MIT, NeoSkillFactory) is present
4. [ ] No hardcoded credentials anywhere
5. [ ] README.md has real examples, no placeholder text
6. [ ] _meta.json is present and accurate
