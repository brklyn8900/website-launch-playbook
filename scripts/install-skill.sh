#!/usr/bin/env bash
set -euo pipefail

usage() {
  printf 'Usage: %s [--target <skills-root>] [--force]\n' "$(basename -- "$0")"
}

die_usage() {
  printf 'Error: %s\n' "$1" >&2
  usage >&2
  exit 2
}

skills_root="${CODEX_HOME:-$HOME/.codex}/skills"
force=0

while test $# -gt 0; do
  case $1 in
    --help)
      usage
      exit 0
      ;;
    --force)
      force=1
      shift
      ;;
    --target)
      test $# -ge 2 || die_usage '--target requires a nonempty skills root'
      test -n "$2" || die_usage '--target requires a nonempty skills root'
      skills_root=$2
      shift 2
      ;;
    *)
      die_usage "unknown argument: $1"
      ;;
  esac
done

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

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum -- "$1" | cut -d ' ' -f 1
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 -- "$1" | cut -d ' ' -f 1
  else
    printf 'Error: no SHA-256 utility (sha256sum or shasum) is available\n' >&2
    exit 1
  fi
}

source_revision() {
  local revision
  command -v git >/dev/null 2>&1 || { printf 'unknown\n'; return 0; }
  revision=$(git -C "$repo_root" rev-parse HEAD 2>/dev/null) || { printf 'unknown\n'; return 0; }
  if test -n "$(git -C "$repo_root" status --porcelain 2>/dev/null)"; then
    printf '%s-dirty\n' "$revision"
  else
    printf '%s\n' "$revision"
  fi
}

mkdir -p -- "$skills_root"
skills_root=$(cd -- "$skills_root" && pwd -L)
destination="$skills_root/launch-website"

destination_exists=0
if test -e "$destination" || test -L "$destination"; then
  if test "$force" -ne 1; then
    printf 'Error: destination already exists: %s\n' "$destination" >&2
    printf 'Reinstall over it with --force, or remove it deliberately.\n' >&2
    exit 1
  fi
  if test -L "$destination" || test ! -d "$destination"; then
    printf 'Error: refusing to replace a destination that is not a directory: %s\n' "$destination" >&2
    exit 1
  fi
  if test ! -f "$destination/SKILL.md" || ! grep -Fxq 'name: launch-website' "$destination/SKILL.md"; then
    printf 'Error: refusing to replace %s because it is not an installed launch-website skill\n' "$destination" >&2
    exit 1
  fi
  destination_exists=1
fi

stage_dir=$(mktemp -d "$skills_root/.launch-website.install.XXXXXX")
backup_root=''
destination_reserved=0
publish_committed=0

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

  if test "${destination_reserved:-0}" -eq 1 && test -d "$destination" && test ! -L "$destination"; then
    case "$destination" in
      "$skills_root"/launch-website)
        rm -rf -- "$destination"
        ;;
      *)
        printf 'Refusing unsafe destination cleanup path: %s\n' "$destination" >&2
        ;;
    esac
  fi

  if test -n "${backup_root:-}" && test -d "$backup_root"; then
    case "$backup_root" in
      "$skills_root"/.launch-website.replaced.*)
        if test "${publish_committed:-0}" -ne 1 && test -d "$backup_root/previous"; then
          case "$destination" in
            "$skills_root"/launch-website)
              if test -e "$destination"; then
                rm -rf -- "$destination"
              fi
              if ! mv -- "$backup_root/previous" "$destination"; then
                printf 'Failed to restore the previous installation; it remains at: %s\n' "$backup_root/previous" >&2
                return
              fi
              printf 'Restored the previous installation at: %s\n' "$destination" >&2
              ;;
          esac
        fi
        rm -rf -- "$backup_root"
        ;;
      *)
        printf 'Refusing unsafe backup cleanup path: %s\n' "$backup_root" >&2
        ;;
    esac
  fi
}
trap cleanup_stage EXIT
trap 'exit 1' HUP INT TERM

mkdir -p -- "$stage_dir/agents" "$stage_dir/references"
cp -- "$source_skill" "$stage_dir/SKILL.md"
cp -- "$source_metadata" "$stage_dir/agents/openai.yaml"
cp -- "$source_playbook" "$stage_dir/references/WEBSITE-LAUNCH-PLAYBOOK.md"
cp -- "$source_admin" "$stage_dir/references/ADMIN-GUIDE.md"

{
  printf '# launch-website installed skill provenance\n'
  printf '# Regenerate by reinstalling from the source repository.\n'
  printf 'source_commit=%s\n' "$(source_revision)"
  printf 'source_repository=%s\n' "$repo_root"
  printf 'SKILL.md=%s\n' "$(sha256_of "$stage_dir/SKILL.md")"
  printf 'agents/openai.yaml=%s\n' "$(sha256_of "$stage_dir/agents/openai.yaml")"
  printf 'references/WEBSITE-LAUNCH-PLAYBOOK.md=%s\n' "$(sha256_of "$stage_dir/references/WEBSITE-LAUNCH-PLAYBOOK.md")"
  printf 'references/ADMIN-GUIDE.md=%s\n' "$(sha256_of "$stage_dir/references/ADMIN-GUIDE.md")"
} > "$stage_dir/references/SOURCE-DIGEST.txt"

validator="${CODEX_HOME:-$HOME/.codex}/skills/.system/skill-creator/scripts/quick_validate.py"
if test -f "$validator"; then
  python3 "$validator" "$stage_dir"
else
  first_line=$(sed -n '1p' "$stage_dir/SKILL.md")
  closing_line=$(sed -n '4p' "$stage_dir/SKILL.md")
  if test "$first_line" != '---' || test "$closing_line" != '---'; then
    printf 'Error: installed SKILL.md frontmatter must have exact opening and closing delimiters\n' >&2
    exit 1
  fi

  frontmatter=$(sed -n '2,3p' "$stage_dir/SKILL.md")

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

# Verify the staged tree against its sources before anything is published, so a
# forced reinstall never removes a working skill for a copy that failed a check.
cmp "$source_skill" "$stage_dir/SKILL.md"
cmp "$source_metadata" "$stage_dir/agents/openai.yaml"
cmp "$source_playbook" "$stage_dir/references/WEBSITE-LAUNCH-PLAYBOOK.md"
cmp "$source_admin" "$stage_dir/references/ADMIN-GUIDE.md"
test -s "$stage_dir/references/SOURCE-DIGEST.txt"

if test "$destination_exists" -eq 1; then
  backup_root=$(mktemp -d "$skills_root/.launch-website.replaced.XXXXXX")
  mv -- "$destination" "$backup_root/previous"
  if ! mv -- "$stage_dir" "$destination"; then
    printf 'Error: could not publish the staged skill to: %s\n' "$destination" >&2
    exit 1
  fi
  stage_dir=''
else
  if ! mkdir -m 0700 -- "$destination"; then
    printf 'Error: destination already exists: %s\n' "$destination" >&2
    exit 1
  fi
  destination_reserved=1

  mv -- "$stage_dir/SKILL.md" "$destination/SKILL.md"
  mv -- "$stage_dir/agents" "$destination/agents"
  mv -- "$stage_dir/references" "$destination/references"
  rmdir -- "$stage_dir"
  stage_dir=''
fi

test -f "$destination/SKILL.md"
test -f "$destination/agents/openai.yaml"
test -f "$destination/references/WEBSITE-LAUNCH-PLAYBOOK.md"
test -f "$destination/references/ADMIN-GUIDE.md"
test -f "$destination/references/SOURCE-DIGEST.txt"
test ! -e "$destination/launch-website"
cmp "$source_skill" "$destination/SKILL.md"
cmp "$source_metadata" "$destination/agents/openai.yaml"
cmp "$source_playbook" "$destination/references/WEBSITE-LAUNCH-PLAYBOOK.md"
cmp "$source_admin" "$destination/references/ADMIN-GUIDE.md"
chmod 0755 "$destination"

publish_committed=1
destination_reserved=0

if test -n "$backup_root"; then
  case "$backup_root" in
    "$skills_root"/.launch-website.replaced.*)
      rm -rf -- "$backup_root"
      ;;
  esac
  backup_root=''
fi

trap - EXIT
trap - HUP INT TERM

if test "$destination_exists" -eq 1; then
  printf 'Replaced launch-website at: %s\n' "$destination"
else
  printf 'Installed launch-website at: %s\n' "$destination"
fi
printf 'Recorded source provenance in: %s\n' "$destination/references/SOURCE-DIGEST.txt"
printf 'Start a new Codex session before invoking $launch-website.\n'
