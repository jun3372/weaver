#!/usr/bin/env bash
set -euo pipefail

if (( $# < 1 || $# > 2 )); then
  echo "用法: $0 <当前版本> [上一个版本]" >&2
  exit 2
fi

current_version="$1"
previous_version="${2:-}"

if ! git rev-parse --verify --quiet "${current_version}^{commit}" > /dev/null; then
  echo "错误: 当前版本 '$current_version' 不是有效的 Git 引用。" >&2
  exit 1
fi
if [[ -n "$previous_version" ]] && ! git rev-parse --verify --quiet "${previous_version}^{commit}" > /dev/null; then
  echo "错误: 上一个版本 '$previous_version' 不是有效的 Git 引用。" >&2
  exit 1
fi

repository="${GITHUB_REPOSITORY:-}"
if [[ -z "$repository" ]]; then
  remote_url="$(git remote get-url origin)"
  case "$remote_url" in
    git@github.com:*)
      repository="${remote_url#git@github.com:}"
      ;;
    https://github.com/*)
      repository="${remote_url#https://github.com/}"
      ;;
    http://github.com/*)
      repository="${remote_url#http://github.com/}"
      ;;
    ssh://git@github.com/*)
      repository="${remote_url#ssh://git@github.com/}"
      ;;
    *)
      echo "错误: 无法从 origin 推导 GitHub 仓库，请设置 GITHUB_REPOSITORY。" >&2
      exit 1
      ;;
  esac
fi
repository="${repository%.git}"
repository="${repository%/}"
repository_url="https://github.com/$repository"

commit_count=0
breaking_changes=()
features=()
improvements=()
fixes=()
others=()

if [[ -n "$previous_version" ]]; then
  commit_range="$previous_version..$current_version"
else
  commit_range="$current_version"
fi

while IFS= read -r commit; do
  commit_count=$((commit_count + 1))
  subject="$(git show -s --format=%s "$commit")"
  body="$(git show -s --format=%B "$commit")"
  metadata="${subject%%:*}"
  change_type=''
  description="$subject"

  if [[ "$metadata" != "$subject" ]]; then
    change_type="${metadata%%!*}"
    change_type="${change_type%%\(*}"
  fi
  if [[ "$change_type" =~ ^[a-zA-Z]+$ ]]; then
    description="${subject#*:}"
    description="${description#"${description%%[![:space:]]*}"}"
  fi

  entry="- $description ([\`${commit:0:7}\`]($repository_url/commit/$commit))"
  if [[ "$metadata" == *'!'* ]] || grep -Eq '^BREAKING[ -]CHANGE:' <<< "$body"; then
    breaking_changes+=("$entry")
  fi

  case "$change_type" in
    feat)
      features+=("$entry")
      ;;
    perf | refactor | revert)
      improvements+=("$entry")
      ;;
    fix)
      fixes+=("$entry")
      ;;
    *)
      others+=("$entry")
      ;;
  esac
done < <(git log --no-merges --reverse --format=%H "$commit_range")

print_section() {
  local title="$1"
  shift
  if (( $# == 0 )); then
    return
  fi
  printf '### %s\n\n' "$title"
  printf '%s\n' "$@"
  printf '\n'
}

printf '## %s 版本变更\n\n' "$current_version"
if [[ -n "$previous_version" ]]; then
  printf '本次发布包含 `%s` 到 `%s` 之间的变更。\n\n' "$previous_version" "$current_version"
else
  printf '这是 `%s` 的首个版本，以下汇总当前完整提交历史。\n\n' "$current_version"
fi

if (( commit_count == 0 )); then
  printf '本次发布没有新的提交变更。\n\n'
else
  if (( ${#breaking_changes[@]} > 0 )); then
    print_section '破坏性变更' "${breaking_changes[@]}"
  fi
  if (( ${#features[@]} > 0 )); then
    print_section '新功能' "${features[@]}"
  fi
  if (( ${#improvements[@]} > 0 )); then
    print_section '改进' "${improvements[@]}"
  fi
  if (( ${#fixes[@]} > 0 )); then
    print_section '修复' "${fixes[@]}"
  fi
  if (( ${#others[@]} > 0 )); then
    print_section '其他变更' "${others[@]}"
  fi
fi

printf '%s\n\n' '---'
if [[ -n "$previous_version" ]]; then
  printf '[查看完整版本对比](%s/compare/%s...%s)\n' "$repository_url" "$previous_version" "$current_version"
else
  printf '[查看本版本全部提交](%s/commits/%s)\n' "$repository_url" "$current_version"
fi
