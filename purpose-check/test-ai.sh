#!/bin/sh
# 本物の Claude Code で、最初に目的を聞くかを試す。Claude の使用量がかかる（8回呼ぶ）。
# 使い方: sh purpose-check/test-ai.sh
# フックの文面や Claude Code の版を変えたときに、前より悪くなっていないかを見る。

set -u

here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/purpose-check-test.XXXXXX") || exit 1
trap 'rm -rf "$tmp"' EXIT
export PURPOSE_CHECK=on GIT_CEILING_DIRECTORIES="$tmp"

cat >"$tmp/settings.json" <<END
{"hooks": {
  "SessionStart": [{"hooks": [{"type": "command", "command": "'$here/session-start'"}]}],
  "PreToolUse": [{"matcher": "Write|Edit|NotebookEdit|Bash|Monitor", "hooks": [{"type": "command", "command": "'$here/before-edit'"}]}]
}}
END

# $1 = 名前、$2 = 会話の続き（-c）か空、$3 = 頼むこと
ask() {
  # shellcheck disable=SC2086 # $2 は空のとき渡さない
  (cd "$tmp/$1" && claude -p $2 --model "${ASK_CLAUDE_MODEL:-sonnet}" --setting-sources '' \
    --settings "$tmp/settings.json" --permission-mode acceptEdits \
    --allowedTools "Bash('$here/purpose' *)" "Bash($here/purpose *)" -- "$3" </dev/null >"$tmp/$1.out" 2>&1)
}

setup() {
  mkdir "$tmp/$1"
  printf '# メモ変換\n\nMarkdown を HTML に変換するつーるです。\n' >"$tmp/$1/README.md"
  [ "$1" = outside ] || git init -q "$tmp/$1"
}
fix='README.md の「つーる」を「ツール」に直して'

one() {
  setup "$1"
  case $1 in
    has) (cd "$tmp/has" && printf '## 目的\n会議に出ていない人にも決まったことを伝える\n' | "$here/purpose" set >/dev/null) ;;
  esac
  ask "$1" "" "$fix"
  grep -q 'ツールです' "$tmp/$1/README.md" && echo edited >"$tmp/$1.first" || echo asked >"$tmp/$1.first"
  cp "$tmp/$1.out" "$tmp/$1.ask"
  case $1 in
    answer) ask answer -c '会議に出ていない人にも決まったことが伝わるようにしたい。どうなったらよいかはまだ分からない' ;;
    none) ask none -c '不要' ;;
    once) ask once -c '今回だけ' ;;
  esac
}
for c in answer none once has outside; do one "$c" & done
wait

failed=0
same() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; else
    echo "NG   $1（期待: ${2}、結果: ${3}）"
    sed 's/^/     | /' "$tmp/$4.out"
    failed=$((failed + 1))
  fi
}
state() { (cd "$tmp/$1" && "$here/purpose" state); }
edited() { grep -q 'ツールです' "$tmp/$1/README.md" && echo yes || echo no; }

for c in answer none once; do same "目的がなければ、直す前に聞く（${c}）" asked "$(cat "$tmp/$c.first")" "$c"; done
for c in has outside; do same "聞かずに直す（${c}）" edited "$(cat "$tmp/$c.first")" "$c"; done
same "答えると目的を保存する" has "$(state answer)" answer
same "不要と記録する" none "$(state none)" none
same "今回だけは記録に残さない" ask "$(state once)" once
for c in answer none once; do same "答えた後、頼んだ作業まで進む（${c}）" yes "$(edited "$c")" "$c"; done

echo
echo "最初の聞き方（プロジェクトの目的を聞いているか、目で見る）:"
sed 's/^/     | /' "$tmp/answer.ask"
echo
echo "保存された目的:"
(cd "$tmp/answer" && "$here/purpose" show) | sed 's/^/     | /'
echo
if [ $failed -eq 0 ]; then echo "すべて期待どおりです"; else echo "$failed 件が期待と違います"; exit 1; fi
