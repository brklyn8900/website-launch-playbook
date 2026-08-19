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
test -f "$expected_destination/references/SOURCE-DIGEST.txt" || fail 'installed provenance record is missing'

cmp "$repo_root/README.md" "$expected_destination/references/WEBSITE-LAUNCH-PLAYBOOK.md" || fail 'installed playbook differs from source'
cmp "$repo_root/ADMIN-GUIDE.md" "$expected_destination/references/ADMIN-GUIDE.md" || fail 'installed administrator guide differs from source'

printf '%s\n' "$install_output" | grep -Fx "Installed launch-website at: $expected_destination" >/dev/null || fail 'installer did not report the exact destination'

if second_output=$("$installer" --target "$target_root" 2>&1); then
  fail 'installer overwrote an existing skill'
fi
printf '%s\n' "$second_output" | grep -F 'already exists' >/dev/null || fail 'existing-target refusal was not explained'
printf '%s\n' "$second_output" | grep -F -- '--force' >/dev/null || fail 'existing-target refusal did not mention the reinstall path'

digest_file="$expected_destination/references/SOURCE-DIGEST.txt"
grep -Eq '^source_commit=([0-9a-f]{40}(-dirty)?|unknown)$' "$digest_file" || fail 'provenance record has no usable source commit'
for provenance_pair in \
  "SKILL.md:$repo_root/skills/launch-website/SKILL.md" \
  "agents/openai.yaml:$repo_root/skills/launch-website/agents/openai.yaml" \
  "references/WEBSITE-LAUNCH-PLAYBOOK.md:$repo_root/README.md" \
  "references/ADMIN-GUIDE.md:$repo_root/ADMIN-GUIDE.md"; do
  provenance_key=${provenance_pair%%:*}
  provenance_source=${provenance_pair#*:}
  if command -v sha256sum >/dev/null 2>&1; then
    provenance_expected=$(sha256sum -- "$provenance_source" | cut -d ' ' -f 1)
  else
    provenance_expected=$(shasum -a 256 -- "$provenance_source" | cut -d ' ' -f 1)
  fi
  grep -Fxq "$provenance_key=$provenance_expected" "$digest_file" ||
    fail "provenance record does not match the source digest for $provenance_key"
done

# --force replaces an existing installation and restores drifted content.
printf 'stale\n' > "$expected_destination/references/ADMIN-GUIDE.md"
printf 'stale\n' > "$expected_destination/references/WEBSITE-LAUNCH-PLAYBOOK.md"
force_output=$("$installer" --target "$target_root" --force) || fail 'forced reinstall failed'
printf '%s\n' "$force_output" | grep -Fx "Replaced launch-website at: $expected_destination" >/dev/null ||
  fail 'forced reinstall did not report a replacement'
cmp "$repo_root/README.md" "$expected_destination/references/WEBSITE-LAUNCH-PLAYBOOK.md" || fail 'forced reinstall did not refresh the playbook'
cmp "$repo_root/ADMIN-GUIDE.md" "$expected_destination/references/ADMIN-GUIDE.md" || fail 'forced reinstall did not refresh the administrator guide'
test -f "$expected_destination/references/SOURCE-DIGEST.txt" || fail 'forced reinstall dropped the provenance record'
if find "$target_root" -maxdepth 1 -name '.launch-website.*' -print | grep -q .; then
  fail 'forced reinstall left a staging or backup directory'
fi

# --force accepts the flag before --target as well.
"$installer" --force --target "$target_root" >/dev/null || fail 'forced reinstall rejected --force before --target'

# --force refuses a destination that is not an installed launch-website skill.
foreign_target="$test_root/foreign-skills"
mkdir -p "$foreign_target/launch-website"
printf 'not a skill\n' > "$foreign_target/launch-website/NOTES.md"
if foreign_output=$("$installer" --target "$foreign_target" --force 2>&1); then
  fail 'forced reinstall replaced a directory that is not an installed skill'
fi
printf '%s\n' "$foreign_output" | grep -F 'not an installed launch-website skill' >/dev/null ||
  fail 'foreign-destination refusal was not explained'
test -f "$foreign_target/launch-website/NOTES.md" || fail 'foreign destination was modified'
test ! -e "$foreign_target/launch-website/SKILL.md" || fail 'installer wrote into a foreign destination'

# --force refuses a symlink destination rather than following or replacing it.
symlink_target="$test_root/symlink-skills"
mkdir -p "$symlink_target" "$test_root/symlink-real"
ln -s "$test_root/symlink-real" "$symlink_target/launch-website"
if symlink_output=$("$installer" --target "$symlink_target" --force 2>&1); then
  fail 'forced reinstall replaced a symlinked destination'
fi
printf '%s\n' "$symlink_output" | grep -F 'not a directory' >/dev/null ||
  fail 'symlinked-destination refusal was not explained'
test -L "$symlink_target/launch-website" || fail 'symlinked destination was changed'
test ! -e "$test_root/symlink-real/SKILL.md" || fail 'installer wrote through a destination symlink'

# A forced reinstall that cannot publish must restore the previous installation.
force_fail_target="$test_root/force-fail-skills"
"$installer" --target "$force_fail_target" >/dev/null || fail 'setup install for the publication-failure case failed'
printf 'sentinel\n' > "$force_fail_target/launch-website/SENTINEL"
export LAUNCH_WEBSITE_FAIL_MV_TO="$force_fail_target/launch-website"
export LAUNCH_WEBSITE_FAIL_ONCE_FLAG="$test_root/force-fail-once"
mv() {
  mv_last_argument=''
  for mv_argument in "$@"; do
    mv_last_argument=$mv_argument
  done
  if test "${LAUNCH_WEBSITE_FAIL_MV_TO:-}" = "$mv_last_argument" &&
     test ! -f "${LAUNCH_WEBSITE_FAIL_ONCE_FLAG:-/nonexistent}"; then
    : > "$LAUNCH_WEBSITE_FAIL_ONCE_FLAG"
    return 1
  fi
  command mv "$@"
}
export -f mv
if publish_failure_output=$("$installer" --target "$force_fail_target" --force 2>&1); then
  fail 'forced reinstall reported success after publication failed'
fi
unset -f mv
unset LAUNCH_WEBSITE_FAIL_MV_TO LAUNCH_WEBSITE_FAIL_ONCE_FLAG
printf '%s\n' "$publish_failure_output" | grep -F 'could not publish' >/dev/null ||
  fail 'publication failure was not explained'
printf '%s\n' "$publish_failure_output" | grep -F 'Restored the previous installation' >/dev/null ||
  fail 'publication failure did not report the restore'
test -f "$force_fail_target/launch-website/SENTINEL" || fail 'previous installation was not restored after a failed publication'
test -f "$force_fail_target/launch-website/SKILL.md" || fail 'restored installation is incomplete'
if find "$force_fail_target" -maxdepth 1 -name '.launch-website.*' -print | grep -q .; then
  fail 'failed publication left a staging or backup directory'
fi

# An unknown argument is still a usage error.
if "$installer" --nope >/dev/null 2>&1; then
  fail 'installer accepted an unknown argument'
fi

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
