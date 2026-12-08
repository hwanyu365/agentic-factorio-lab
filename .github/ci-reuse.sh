#!/bin/sh
# 사용: ci-reuse.sh <검증 check 이름> → run=true(검증을 돈다) / run=false(같은 트리의 성공을 재사용)
# 개발 브랜치 push·태그에서, 이 커밋의 트리를 이미 통과한 커밋(자신 또는 이 커밋을 merge 한 PR 의 head)이 있으면 같은 검증을 다시 돌리지 않는다.
# 판정하지 못하면 run=true 다 → 조회 오류가 검증을 건너뛰게 하지 않는다.
name=${1-}
out() {
  echo "run=$1"
  [ -z "${GITHUB_OUTPUT-}" ] || echo "run=$1" >> "$GITHUB_OUTPUT"
  exit 0
}
[ -n "$name" ] || out true
[ "${GITHUB_EVENT_NAME-}" = push ] || out true
repo=${GITHUB_REPOSITORY-}
[ -n "$repo" ] || out true
sha=${GITHUB_SHA:-$(git rev-parse HEAD 2>/dev/null)}
[ -n "$sha" ] || out true
tree=$(git rev-parse "$sha^{tree}" 2>/dev/null) && [ -n "$tree" ] || out true

# jq 는 값만 뽑고 판정은 셸이 한다 → gh 의 jq 구현 차이가 판정을 바꾸지 않는다.
pulls=$(gh api "repos/$repo/commits/$sha/pulls" --jq '.[] | [(.merged_at // ""), .head.sha] | @tsv') || out true
heads=$(printf '%s\n' "$pulls" | awk -F'\t' '$1 != "" && $2 != "" { print $2 }')
for c in $sha $heads; do
  t=$(gh api "repos/$repo/git/commits/$c" --jq .tree.sha) || continue
  [ "$t" = "$tree" ] || continue
  runs=$(gh api "repos/$repo/commits/$c/check-runs?check_name=$name" --jq '.check_runs[] | [.app.slug, (.conclusion // "")] | @tsv') || continue
  # 다른 앱도 같은 이름의 check 를 만들 수 있다 → GitHub Actions 가 만든 것만 세고, 하나라도 성공이 아니면 재사용하지 않는다.
  v=$(printf '%s\n' "$runs" | awk -F'\t' '$1 == "github-actions" { n++; if ($2 != "success") bad = 1 } END { print (n > 0 && !bad) ? "ok" : "no" }')
  [ "$v" = ok ] || continue
  echo "::notice::$c 의 $name 성공과 트리가 같음 → 검증을 다시 돌리지 않음"
  out false
done
out true
