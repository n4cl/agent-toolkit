# 2つのフックで共通に使う処理。. で読み込む。
# フックは、標準入力で JSON を受け取る（Claude Code と Codex）。

input=$(cat)

# 会話の ID を取り出す。使う文字が決まっているので、jq がなくても読める
session=$(printf '%s' "$input" | LC_ALL=C tr -d '\n' |
  LC_ALL=C sed -n 's/.*"session_id"[[:space:]]*:[[:space:]]*"\([A-Za-z0-9_-]*\)".*/\1/p')

# 会話を始めたフォルダで判定する。途中で cd しても変わらない
cd "${CLAUDE_PROJECT_DIR:-.}" 2>/dev/null || exit 0

# 答える人がいない実行（claude -p、SDK）では、聞かないし止めない。
# PURPOSE_CHECK=on で必ず確かめ、off で何もしない。
someone_here() {
  case ${PURPOSE_CHECK:-} in
    on) return 0 ;;
    off) return 1 ;;
  esac
  case ${CLAUDE_CODE_ENTRYPOINT:-} in sdk-*) return 1 ;; esac
  return 0
}

# シェルにそのまま貼れる形にする
quote() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }
