#!/bin/sh
# 目的の読み書きと、2つのフックの動きを確かめる。AI は呼ばない。
# 使い方: sh purpose-check/test.sh
# 使い捨てのリポジトリで試すので、手元のリポジトリには影響しない。

set -u

# git のフックから動かされても、元のリポジトリに触れないようにする
unset $(git rev-parse --local-env-vars)

here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/purpose-check-test.XXXXXX") || exit 1
trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1
export GIT_CEILING_DIRECTORIES="$tmp"
git config --global user.name test
git config --global user.email test@example.com
git config --global init.defaultBranch main
unset PURPOSE_CHECK CLAUDE_PROJECT_DIR
export CLAUDE_CODE_ENTRYPOINT=cli

failed=0
n=0
ok() { echo "ok   $1"; }
ng() { echo "NG   $1"; failed=$((failed + 1)); }

# $1 = 説明、$2 = 期待する値、$3 = 実際の値
same() { if [ "$2" = "$3" ]; then ok "$1"; else ng "$1（期待: ${2}、結果: ${3}）"; fi; }
# $1 = 説明、$2 = 含まれるはずの文字、$3 = 実際の値
has() { case $3 in *"$2"*) ok "$1" ;; *) ng "$1（「${2}」がない）" ;; esac; }

# 新しいリポジトリを作って移動する。空白を含む名前でも動くことを確かめる
setup() {
  n=$((n + 1))
  git init -q "$tmp/work $n"
  cd "$tmp/work $n" || exit 1
  git commit -q --allow-empty -m 最初
}

p() { "$here/purpose" "$@"; }
json='{"session_id":"abc-123","cwd":"/","tool_input":{"content":"{\"session_id\":\"zzz\"}"}}'
start() { printf '%s' "$json" | "$here/session-start" 2>&1; }
edit() { printf '%s' "$json" | "$here/before-edit" 2>&1; }
edit_code() { edit >/dev/null; echo $?; }

echo "# まだ決まっていないとき"
setup
same "状態は ask" ask "$(p state abc-123)"
has "開始時に、聞くよう伝える" "プロジェクトの目的がまだ書かれていない" "$(start)"
has "会話の ID を渡す" "once abc-123" "$(start)"
same "編集を止める" 2 "$(edit_code)"
has "止めた理由を伝える" "プロジェクトの目的" "$(edit)"
has "止めた文の最後まで伝える" "PURPOSE_CHECK=off" "$(edit)"
same "止めた文にシェルのエラーが混ざらない" 0 "$(edit | grep -c 'not found')"
bash_code() { printf '{"session_id":"abc-123","tool_name":"Bash","tool_input":{"command":"%s"}}' "$1" | "$here/before-edit" >/dev/null 2>&1; echo $?; }
same "シェルのコマンドも止める" 2 "$(bash_code 'echo x >> README.md')"
purpose_cmd="'$here/purpose' -C '$(pwd)'"
same "答えを保存するコマンドは通す" 0 "$(bash_code "$purpose_cmd none")"
same "今回だけのコマンドは通す" 0 "$(bash_code "$purpose_cmd once abc-123")"
same "目的を保存するコマンドは通す" 0 "$(bash_code "$purpose_cmd set <<'END'\\n## 目的\\n試す\\nEND")"
same "保存の後に別のコマンドをつなぐと止める" 2 "$(bash_code "$purpose_cmd set <<'END'\\n試す\\nEND\\necho x >> README.md")"
same "つないだコマンドは止める" 2 "$(bash_code "$purpose_cmd none; echo x >> README.md")"
same "名前が出てくるだけのコマンドは止める" 2 "$(bash_code "cat '$here/purpose' > README.md")"
mkdir -p sub/dir && cd sub/dir || exit 1
same "下のフォルダでも ask" ask "$(p state)"
same "下のフォルダでも編集を止める" 2 "$(edit_code)"

echo "# 目的を書いたとき"
setup
printf '## 目的\n試すため\n' | p set >/dev/null
same "状態は has" has "$(p state)"
has "開始時に、目的を読ませる" "試すため" "$(start)"
same "編集を止めない" 0 "$(edit_code)"
same "シェルのコマンドも止めない" 0 "$(bash_code 'echo x >> README.md')"
same "git の変更に出ない" "" "$(git status --porcelain)"
git worktree add -q "$tmp/tree $n" -b other
same "worktree でも同じ目的が見える" has "$(cd "$tmp/tree $n" && p state)"
printf '新しい目的\n' | p set >/dev/null
has "書き直せる" "新しい目的" "$(p show)"
has "前の目的を残す" "試すため" "$(cat .git/info/purpose.md.old)"
printf '三つ目の目的\n' | p set >/dev/null
has "何度書き直しても、最初の目的が残る" "試すため" "$(cat .git/info/purpose.md.old)"
has "途中の目的も残る" "新しい目的" "$(cat .git/info/purpose.md.old)"
p none >/dev/null 2>&1
same "目的があるときは none にしない" has "$(p state)"

echo "# 共有するとき"
p share >/dev/null
has "PURPOSE.md に書く" "三つ目の目的" "$(cat PURPOSE.md)"
same "状態は has のまま" has "$(p state)"
git add PURPOSE.md && git commit -q -m 目的
git clone -q . "$tmp/clone $n"
same "クローンした先でも読める" has "$(cd "$tmp/clone $n" && p state)"
same "PURPOSE.md がない worktree でも、聞き直さない" has "$(cd "$tmp/tree $n" && p state)"
printf 'ほかの人が直した目的\n' >PURPOSE.md
has "両方あれば PURPOSE.md を読む" "ほかの人が直した目的" "$(p show)"
p share >/dev/null 2>&1
has "share は PURPOSE.md を上書きしない" "ほかの人が直した目的" "$(cat PURPOSE.md)"
printf '四つ目の目的\n' | p set >/dev/null
has "共有した後に書き直すと、PURPOSE.md も変わる" "四つ目の目的" "$(cat PURPOSE.md)"
has "PURPOSE.md の前の内容も残る" "ほかの人が直した目的" "$(cat .git/info/purpose.md.old)"
same "手元と違っていれば、手元の内容も残る" 1 "$(grep -c "三つ目の目的" .git/info/purpose.md.old)"

echo "# 不要、今回だけ"
setup
p none >/dev/null
same "不要なら none" none "$(p state)"
same "不要なら何も言わない" "" "$(start)"
same "不要なら編集を止めない" 0 "$(edit_code)"
printf '後で決めた\n' | p set >/dev/null
same "後から目的を書ける" has "$(p state)"
setup
p once abc-123 >/dev/null
same "今回だけなら once" once "$(p state abc-123)"
same "今回だけなら何も言わない" "" "$(start)"
same "今回だけなら編集を止めない" 0 "$(edit_code)"
same "次の会話では ask に戻る" ask "$(p state other-id)"

echo "# 長い PURPOSE.md"
setup
awk 'BEGIN { for (i = 1; i <= 31; i++) print i "行目" }' >PURPOSE.md
has "30行までは見せる" "30行目" "$(p show)"
has "途中までだと分かる" "続きは PURPOSE.md にある" "$(p show)"
awk 'BEGIN { for (i = 1; i <= 30; i++) print i "行目" }' >PURPOSE.md
same "30行ちょうどは全部見せる" "$(cat PURPOSE.md)" "$(p show)"
awk 'BEGIN { print "一行目"; for (i = 0; i < 6000; i++) printf "x" }' >PURPOSE.md
has "1行が長すぎても、書き出しは見せる" "xxx" "$(awk 'BEGIN { for (i = 0; i < 6100; i++) printf "x" }' >PURPOSE.md; p show)"
has "バイト数でも途中までだと分かる" "続きは PURPOSE.md にある" "$(p show)"

echo "# 受け付けないもの"
setup
printf ' \n\n' | p set >/dev/null 2>&1
same "空の目的" ask "$(p state)"
awk 'BEGIN { for (i = 0; i < 31; i++) print "行" }' | p set >/dev/null 2>&1
same "長すぎる目的" ask "$(p state)"
p once ../../x >/dev/null 2>&1
same "ID にならない文字" no "$([ -e .git/x ] && echo yes || echo no)"
: >PURPOSE.md
same "空の PURPOSE.md は目的とみなさない" ask "$(p state)"
printf '試すため\n' | p set >/dev/null
: >PURPOSE.md
p share >/dev/null
has "空の PURPOSE.md には共有できる" "試すため" "$(cat PURPOSE.md)"
printf '外のファイル\n' >"$tmp/outside" && ln -sf "$tmp/outside" PURPOSE.md
printf '変える\n' | p set >/dev/null 2>&1
same "リンクの先は書き換えない" "外のファイル" "$(cat "$tmp/outside")"

echo "# 何もしない場所"
mkdir "$tmp/plain" && cd "$tmp/plain" || exit 1
same "git の外は outside" outside "$(p state)"
same "git の外では何も言わない" "" "$(start)"
same "git の外では編集を止めない" 0 "$(edit_code)"
setup
same "答える人がいない実行では聞かない" "" "$(CLAUDE_CODE_ENTRYPOINT=sdk-cli start)"
same "答える人がいない実行では止めない" 0 "$(CLAUDE_CODE_ENTRYPOINT=sdk-cli edit_code)"
same "off なら聞かない" "" "$(PURPOSE_CHECK=off start)"
same "off なら止めない" 0 "$(PURPOSE_CHECK=off edit_code)"
printf '試すため\n' | p set >/dev/null
has "答える人がいなくても、目的は読ませる" "試すため" "$(CLAUDE_CODE_ENTRYPOINT=sdk-cli start)"
cd "$tmp" || exit 1
has "会話を始めたフォルダで判定する" "試すため" "$(CLAUDE_PROJECT_DIR="$tmp/work $n" start)"

echo "# 別のリポジトリに移動しているとき"
setup
main=$(pwd)
line=$(CLAUDE_PROJECT_DIR=$main start | sed -n 's/^- 不要: //p')
setup
eval "$line" >/dev/null
same "案内したコマンドは、会話を始めたリポジトリに記録する" none "$(p -C "$main" state)"
same "移動した先には記録しない" ask "$(p state)"

echo
if [ $failed -eq 0 ]; then echo "すべて期待どおりです"; else echo "$failed 件が期待と違います"; exit 1; fi
