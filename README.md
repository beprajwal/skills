# skills

Personal collection of agent skills. Installable via [skills.sh](https://skills.sh) or as a Claude Code plugin.

## Install

### skills.sh (any agent: Claude Code, Codex, Cursor, …)

```bash
npx skills add beprajwal/skills                  # pick interactively
npx skills add beprajwal/skills --skill <name>   # one skill
```

### Claude Code plugin

```
/plugin marketplace add beprajwal/skills
/plugin install skills@beprajwal
```

Update later with `/plugin marketplace update beprajwal`.

## Skills

| Skill | Description |
| ----- | ----------- |
| [`pr-digest`](skills/pr-digest/SKILL.md) | Reviewer-friendly GitHub-markdown PR description for backend services & workers: API/payload diffs, Mermaid ERD schema changes, event changes, behavior changes, review focus, change tree. |
| [`tldr`](skills/tldr/SKILL.md) | No-fluff punchlines and compact charts that preserve decisive facts, caveats, and uncertainty across large batches of information. |

## Layout

```
.claude-plugin/
  plugin.json        # plugin manifest
  marketplace.json   # marketplace listing this repo as a plugin
skills/
  <skill-name>/
    SKILL.md         # frontmatter: name, description
    ...              # optional scripts/, references/, assets/
template/SKILL.md    # starter for new skills
scripts/new-skill.sh # scaffold a skill from the template
```

## Add a skill

```bash
scripts/new-skill.sh my-skill
# edit skills/my-skill/SKILL.md, then bump version in .claude-plugin/plugin.json
```

Test locally:

```bash
npx skills add ./ --list          # skills.sh discovery
claude plugin validate .          # plugin manifest check
claude --plugin-dir .             # load plugin in a session
```
