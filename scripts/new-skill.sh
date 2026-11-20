#!/usr/bin/env bash
# Usage: scripts/new-skill.sh <skill-name>
set -euo pipefail
name="${1:?usage: scripts/new-skill.sh <skill-name>}"
if [[ ! "$name" =~ ^[a-z0-9]+(-[a-z0-9]+)*$ ]]; then
  echo "error: name must be kebab-case (a-z, 0-9, -)" >&2; exit 1
fi
root="$(cd "$(dirname "$0")/.." && pwd)"
dir="$root/skills/$name"
[[ -e "$dir" ]] && { echo "error: $dir exists" >&2; exit 1; }
mkdir -p "$dir"
sed "s/^name: skill-name$/name: $name/" "$root/template/SKILL.md" > "$dir/SKILL.md"
echo "created $dir/SKILL.md"
