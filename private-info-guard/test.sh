#!/bin/sh
# pre-push の動作確認。一時フォルダに使い捨てのリポジトリを作り、本物の git push で試す。
# 使い方: sh private-info-guard/test.sh
# AI は呼ばず、代わりに「himitsu」という文字を探すだけの偽物を使う。
# 本物の AI が見分けられるかは test-ai.sh で試す。

set -u

here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/private-info-guard-test.XXXXXX") || exit 1
trap 'rm -rf "$tmp"' EXIT

# 利用者の git 設定に左右されないようにする
export GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1
git config --global user.name test
git config --global user.email test@example.com
git config --global init.defaultBranch main

# 偽の AI。受け取った内容も残して、あとで確かめられるようにする
cat >"$tmp/fake-ai" <<END
#!/bin/sh
cat >"$tmp/received"
if grep -n himitsu "$tmp/received" >"$tmp/hit"; then echo NG; cat "$tmp/hit"; else echo OK; fi
END
printf '#!/bin/sh\ncat >/dev/null\necho 使用量の上限です\nexit 1\n' >"$tmp/broken-ai"
printf '#!/bin/sh\ncat >/dev/null\necho 問題はなさそうです\n' >"$tmp/vague-ai"
printf '#!/bin/sh\ncat >/dev/null\n' >"$tmp/silent-ai"
chmod +x "$tmp"/*-ai
git config --global privateInfoGuard.ask "$tmp/fake-ai"

failed=0
n=0

# 新しいリポジトリを作って移動する。最初のコミットは送信済みにする。
setup() {
  n=$((n + 1))
  git init -q --bare "$tmp/remote$n.git"
  git init -q "$tmp/work$n"
  cd "$tmp/work$n" || exit 1
  git remote add origin "$tmp/remote$n.git"
  echo hello >README.md
  commit README.md "最初"
  git push -q origin main
  ln -s "$here/pre-push" .git/hooks/pre-push
  rm -f "$tmp/received"
}

commit() { git add -- "$1" && git commit -q -m "$2"; }

ok() { echo "ok   $1"; }
ng() { echo "NG   $1"; sed 's/^/     | /' "$tmp/out"; failed=$((failed + 1)); }

# $1 = stop か pass、$2 = 説明、残り = push のコマンド
expect() {
  want=$1 name=$2
  shift 2
  if "$@" >"$tmp/out" 2>&1; then got=pass; else got=stop; fi
  # 止まった理由がフックであることも確かめる
  if [ $got = stop ] && ! grep -q 'push を止めました' "$tmp/out"; then got=error; fi
  if [ $got = "$want" ]; then ok "$name"; else ng "${name}（期待: ${want}、結果: ${got}）"; fi
}

# AI に渡った内容に、$1 の行があるか
received() {
  if grep -Fqx -- "$1" "$tmp/received" 2>/dev/null; then ok "$2"; else ng "$2"; fi
}

echo "# 止まる場合"

setup
printf 'a\nb\n' >a.txt && commit a.txt a
printf 'a\nx\nhimitsu\nb\n' >a.txt && commit a.txt b
expect stop "ファイルにある" git push origin main
received "3: himitsu" "AI に正しい行番号を渡す"

printf 'a\nb\n' >a.txt && commit a.txt "消す"
expect stop "後のコミットで消したが履歴に残っている" git push origin main

setup
git switch -q -c topic
echo himitsu >a.txt && commit a.txt a
expect stop "新しいブランチにある" git push origin topic
expect stop "URL を直接指定して送る" git push "$tmp/remote$n.git" topic

setup
echo a >a.txt && commit a.txt "himitsu の件"
expect stop "コミットメッセージにある" git push origin main

setup
git tag -a v1 -m "himitsu の件"
expect stop "タグの説明にある" git push origin v1

setup
echo a >"himitsu 様.txt" && commit "himitsu 様.txt" a
expect stop "ファイル名にある" git push origin main

setup
git switch -q -c side && echo side >f.txt && commit f.txt side
git switch -q main && echo main >f.txt && commit f.txt main
git merge -q side >/dev/null 2>&1
echo himitsu >f.txt && commit f.txt "マージ"
expect stop "マージのときに書き足した" git push origin main

setup
git config color.ui always
git config diff.mnemonicPrefix true
git config format.pretty oneline
git config log.showSignature true
echo himitsu >a.txt && commit a.txt a
expect stop "git の表示設定を変えている" git push origin main
received "1: himitsu" "表示設定を変えても渡す内容は同じ"

setup
printf -- '-- a\n++ b\ndiff --git x y\n@@ -1 +1 @@\nhimitsu\n' >a.txt && commit a.txt a
expect stop "差分の記号に似た行の後にある" git push origin main
received "5: himitsu" "差分の記号に似た行でも行番号がずれない"

setup
echo a >a.txt && commit a.txt a
for ai in broken vague silent missing; do
  expect stop "AI が判定を返さない（${ai}）" git -c privateInfoGuard.ask="$tmp/$ai-ai" push origin main
done

setup
head -c 600000 /dev/zero | tr '\0' 'a' >big.txt && commit big.txt big
expect stop "変更が多すぎる" git push origin main

echo "# 通る場合"

setup
echo himitsu >a.txt && commit a.txt a
expect pass "確かめたうえで1回だけ飛ばす" env SKIP_PRIVATE_INFO_GUARD=1 git push origin main
echo b >b.txt && commit b.txt b
expect pass "送信済みのコミットにだけある" git push origin main
rm -f "$tmp/received"
expect pass "送るものがない" git push origin main
git switch -q -c topic
expect pass "新しいコミットのないブランチ" git push origin topic
expect pass "リモートのブランチを消す" git push origin --delete topic
if [ -e "$tmp/received" ]; then ng "送るものがなければ AI を呼ばない"; else ok "送るものがなければ AI を呼ばない"; fi

echo
if [ $failed -eq 0 ]; then echo "すべて期待どおりです"; else echo "$failed 件が期待と違います"; exit 1; fi
