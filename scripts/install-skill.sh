#!/usr/bin/env bash
set -euo pipefail

usage() {
  printf 'Usage: %s [--target <skills-root>]\n' "$(basename -- "$0")"
}

die_usage() {
  printf 'Error: %s\n' "$1" >&2
  usage >&2
  exit 2
}

skills_root="${CODEX_HOME:-$HOME/.codex}/skills"

case $# in
  0)
    ;;
  1)
    if test "$1" = '--help'; then
      usage
      exit 0
    fi
    die_usage "unknown argument: $1"
    ;;
  2)
    test "$1" = '--target' || die_usage "unknown argument: $1"
    test -n "$2" || die_usage '--target requires a nonempty skills root'
    skills_root=$2
    ;;
  *)
    die_usage 'invalid number of arguments'
    ;;
esac

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
repo_root=$(cd -- "$script_dir/.." && pwd -P)
source_skill="$repo_root/skills/launch-website/SKILL.md"
source_metadata="$repo_root/skills/launch-website/agents/openai.yaml"
source_playbook="$repo_root/README.md"
source_admin="$repo_root/ADMIN-GUIDE.md"

for required_source in "$source_skill" "$source_metadata" "$source_playbook" "$source_admin"; do
  if test ! -s "$required_source"; then
    printf 'Error: missing required source: %s\n' "$required_source" >&2
    exit 1
  fi
done

mkdir -p -- "$skills_root"
skills_root=$(cd -- "$skills_root" && pwd -L)
destination="$skills_root/launch-website"

if test -e "$destination"; then
  printf 'Error: destination already exists: %s\n' "$destination" >&2
  exit 1
fi

stage_dir=$(mktemp -d "$skills_root/.launch-website.install.XXXXXX")

cleanup_stage() {
  if test -n "${stage_dir:-}" && test -d "$stage_dir"; then
    case "$stage_dir" in
      "$skills_root"/.launch-website.install.*)
        rm -rf -- "$stage_dir"
        ;;
      *)
        printf 'Refusing unsafe staging cleanup path: %s\n' "$stage_dir" >&2
        ;;
    esac
  fi
}
trap cleanup_stage EXIT

mkdir -p -- "$stage_dir/agents" "$stage_dir/references"
cp -- "$source_skill" "$stage_dir/SKILL.md"
cp -- "$source_metadata" "$stage_dir/agents/openai.yaml"
cp -- "$source_playbook" "$stage_dir/references/WEBSITE-LAUNCH-PLAYBOOK.md"
cp -- "$source_admin" "$stage_dir/references/ADMIN-GUIDE.md"

validator="${CODEX_HOME:-$HOME/.codex}/skills/.system/skill-creator/scripts/quick_validate.py"
if test -f "$validator"; then
  python3 "$validator" "$stage_dir"
else
  frontmatter=$(awk '
    NR == 1 && $0 == "---" { inside = 1; next }
    inside && $0 == "---" { exit }
    inside { print }
  ' "$stage_dir/SKILL.md")

  frontmatter_keys=$(printf '%s\n' "$frontmatter" | grep -Ec '^[A-Za-z0-9_-]+:' || true)
  test "$frontmatter_keys" -eq 2 || {
    printf 'Error: installed SKILL.md frontmatter must contain exactly name and description\n' >&2
    exit 1
  }
  printf '%s\n' "$frontmatter" | grep -Fx 'name: launch-website' >/dev/null || {
    printf 'Error: installed SKILL.md has an invalid name\n' >&2
    exit 1
  }
  printf '%s\n' "$frontmatter" | grep -Fx 'description: Use when launching, migrating, deploying, or preparing static, Vite or React, Next.js export, or runtime-backed React websites with DigitalOcean hosting, Cloudflare registrar or DNS, Caddy, GitHub Actions, GHCR, or rootless Podman.' >/dev/null || {
    printf 'Error: installed SKILL.md has an invalid description\n' >&2
    exit 1
  }

  expected_metadata=$(printf '%s\n' \
    'interface:' \
    '  display_name: "Launch Website"' \
    '  short_description: "Plan and gate launches with the website playbook"' \
    '  default_prompt: "Use $launch-website to inspect this repository and prepare a website launch in advisory mode."')
  actual_metadata=$(<"$stage_dir/agents/openai.yaml")
  test "$actual_metadata" = "$expected_metadata" || {
    printf 'Error: installed openai.yaml metadata does not match the required interface\n' >&2
    exit 1
  }

  test -s "$stage_dir/references/WEBSITE-LAUNCH-PLAYBOOK.md" || {
    printf 'Error: installed playbook reference is empty\n' >&2
    exit 1
  }
  test -s "$stage_dir/references/ADMIN-GUIDE.md" || {
    printf 'Error: installed administrator reference is empty\n' >&2
    exit 1
  }
fi

mv -- "$stage_dir" "$destination"
trap - EXIT

printf 'Installed launch-website at: %s\n' "$destination"
printf 'Start a new Codex session before invoking $launch-website.\n'
