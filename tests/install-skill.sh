#!/usr/bin/env bash
set -euo pipefail

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
repo_root=$(cd -- "$script_dir/.." && pwd -P)
installer="$repo_root/scripts/install-skill.sh"
test_parent=${TMPDIR:-/tmp}
test_root=$(mktemp -d "${test_parent%/}/launch-website-installer-test.XXXXXX")

cleanup() {
  case "$test_root" in
    "${test_parent%/}"/launch-website-installer-test.*)
      rm -rf -- "$test_root"
      ;;
    *)
      printf 'Refusing unsafe test cleanup path: %s\n' "$test_root" >&2
      ;;
  esac
}
trap cleanup EXIT

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

target_root="$test_root/skills"
expected_destination="$target_root/launch-website"

install_output=$(
  "$installer" --target "$target_root"
) || fail 'initial installation failed'

test -f "$expected_destination/SKILL.md" || fail 'installed SKILL.md is missing'
test -f "$expected_destination/agents/openai.yaml" || fail 'installed openai.yaml is missing'
test -f "$expected_destination/references/WEBSITE-LAUNCH-PLAYBOOK.md" || fail 'installed playbook reference is missing'
test -f "$expected_destination/references/ADMIN-GUIDE.md" || fail 'installed administrator reference is missing'

cmp "$repo_root/README.md" "$expected_destination/references/WEBSITE-LAUNCH-PLAYBOOK.md" || fail 'installed playbook differs from source'
cmp "$repo_root/ADMIN-GUIDE.md" "$expected_destination/references/ADMIN-GUIDE.md" || fail 'installed administrator guide differs from source'

printf '%s\n' "$install_output" | grep -Fx "Installed launch-website at: $expected_destination" >/dev/null || fail 'installer did not report the exact destination'

if second_output=$("$installer" --target "$target_root" 2>&1); then
  fail 'installer overwrote an existing skill'
fi
printf '%s\n' "$second_output" | grep -F 'already exists' >/dev/null || fail 'existing-target refusal was not explained'

dangling_target="$test_root/dangling-skills"
mkdir -p "$dangling_target"
ln -s "$test_root/does-not-exist" "$dangling_target/launch-website"
if dangling_output=$("$installer" --target "$dangling_target" 2>&1); then
  fail 'installer replaced a dangling destination symlink'
fi
printf '%s\n' "$dangling_output" | grep -F 'already exists' >/dev/null || fail 'dangling-symlink refusal was not explained'
test -L "$dangling_target/launch-website" || fail 'dangling destination symlink was changed'

race_target="$test_root/race-skills"
mkdir -p "$race_target"
export LAUNCH_WEBSITE_RACE_DESTINATION="$race_target/launch-website"
mkdir() {
  race_last_argument=''
  for race_argument in "$@"; do
    race_last_argument=$race_argument
  done
  if test "${LAUNCH_WEBSITE_RACE_DESTINATION:-}" = "$race_last_argument"; then
    command mkdir -- "$LAUNCH_WEBSITE_RACE_DESTINATION"
  fi
  command mkdir "$@"
}
export -f mkdir
if race_output=$("$installer" --target "$race_target" 2>&1); then
  fail 'installer reported success after a destination publication race'
fi
unset -f mkdir
unset LAUNCH_WEBSITE_RACE_DESTINATION
printf '%s\n' "$race_output" | grep -F 'already exists' >/dev/null || fail 'destination-race refusal was not explained'
test -d "$race_target/launch-website" || fail 'racing destination was removed'
test ! -e "$race_target/launch-website/SKILL.md" || fail 'installer wrote into the racing destination'
if find "$race_target" -name '.launch-website.install.*' -print | grep -q .; then
  fail 'destination-race failure left a staging directory'
fi

empty_codex_root="$test_root/empty-codex"
fallback_target="$test_root/fallback-skills"
mkdir -p "$empty_codex_root"
fallback_output=$(
  CODEX_HOME="$empty_codex_root" "$installer" --target "$fallback_target"
) || fail 'fallback validation installation failed'
printf '%s\n' "$fallback_output" | grep -Fx "Installed launch-website at: $fallback_target/launch-website" >/dev/null || fail 'fallback installer reported the wrong destination'
cmp "$repo_root/README.md" "$fallback_target/launch-website/references/WEBSITE-LAUNCH-PLAYBOOK.md" || fail 'fallback playbook differs from source'
cmp "$repo_root/ADMIN-GUIDE.md" "$fallback_target/launch-website/references/ADMIN-GUIDE.md" || fail 'fallback administrator guide differs from source'

malformed_repo="$test_root/malformed-repo"
mkdir -p "$malformed_repo"
cp -R "$repo_root/scripts" "$repo_root/skills" "$malformed_repo/"
cp "$repo_root/README.md" "$repo_root/ADMIN-GUIDE.md" "$malformed_repo/"
awk 'NR != 4 { print }' "$malformed_repo/skills/launch-website/SKILL.md" > "$test_root/malformed-SKILL.md"
mv "$test_root/malformed-SKILL.md" "$malformed_repo/skills/launch-website/SKILL.md"
if malformed_output=$(CODEX_HOME="$empty_codex_root" "$malformed_repo/scripts/install-skill.sh" --target "$test_root/malformed-skills" 2>&1); then
  fail 'fallback validation accepted malformed frontmatter'
fi
printf '%s\n' "$malformed_output" | grep -F 'frontmatter' >/dev/null || fail 'malformed-frontmatter failure was not explained'
test ! -e "$test_root/malformed-skills/launch-website" || fail 'malformed-frontmatter failure left a destination'

failing_validator_root="$test_root/failing-validator-codex"
failing_validator="$failing_validator_root/skills/.system/skill-creator/scripts/quick_validate.py"
mkdir -p "$(dirname -- "$failing_validator")"
cp /usr/bin/false "$failing_validator"
if validator_output=$(CODEX_HOME="$failing_validator_root" "$installer" --target "$test_root/validator-failure-skills" 2>&1); then
  fail 'installer ignored a failing canonical validator'
fi
test ! -e "$test_root/validator-failure-skills/launch-website" || fail 'validator failure left a destination'
if find "$test_root/validator-failure-skills" -name '.launch-website.install.*' -print | grep -q .; then
  fail 'validator failure left a staging directory'
fi

missing_source_repo="$test_root/missing-source-repo"
mkdir -p "$missing_source_repo"
cp -R "$repo_root/scripts" "$repo_root/skills" "$missing_source_repo/"
cp "$repo_root/README.md" "$repo_root/ADMIN-GUIDE.md" "$missing_source_repo/"
mv "$missing_source_repo/ADMIN-GUIDE.md" "$test_root/removed-ADMIN-GUIDE.md"

if missing_output=$("$missing_source_repo/scripts/install-skill.sh" --target "$test_root/missing-skills" 2>&1); then
  fail 'installer succeeded without the administrator guide source'
fi
printf '%s\n' "$missing_output" | grep -F 'missing required source' >/dev/null || fail 'missing-source refusal was not explained'

test ! -e "$test_root/missing-skills/launch-website" || fail 'missing-source failure left a partial installation'

printf 'PASS: installer behavior\n'
