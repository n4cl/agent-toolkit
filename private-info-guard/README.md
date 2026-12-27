# private-info-guard

`git push` の直前に、送るコミットを AI に読ませ、個人名や会社名など、公開してはいけない情報があれば push を止める git フック。何が入るかは前もって分からないので、言葉の一覧は持たず、AI が文脈で判断する。

キーやパスワードは対象にしていない。そちらは [secret-push-guard](../secret-push-guard/README.md) で止める。2つは独立していて、片方だけでも使える。

## 用意するもの

- git 2.54 以上
- [Claude Code](https://code.claude.com/docs/en/overview)（ログイン済みで、`--safe-mode` が使える版。2.1.358 で確認）

送るコミットの内容が Claude に送られ、Claude の使用量がかかる。環境変数 `ANTHROPIC_API_KEY` があると、ログイン中のプランではなく API の従量課金になる。

## 使い始める

このリポジトリのフォルダで動作を確かめる。使い捨てのリポジトリで試すので、手元のリポジトリには影響しない。

```sh
sh private-info-guard/test.sh      # フックの動き。AI は呼ばない
sh private-info-guard/test-ai.sh   # AI が見分けられるか。14回 AI を呼ぶ
```

1つのリポジトリで使うときは、そのリポジトリで次を実行する。`~/agent-toolkit` は、このリポジトリを置いた場所に替える。

```sh
git config hook.private-info-guard.command '~/agent-toolkit/private-info-guard/pre-push'
git config hook.private-info-guard.event pre-push
```

すべてのリポジトリで使うときは、どちらにも `--global` を付ける。そのうえで、個人名や会社名を入れてよいリポジトリだけ、そこで次を実行して外す。

```sh
git config hook.private-info-guard.enabled false
```

## 止まったとき

コミット、ファイル名と行番号、見つけた文字、理由が表示される。

- **本当に問題だった**: コミットを直す。後のコミットで消しても履歴に残るので、コミットを作り直す。
- **問題なかった**: `SKIP_PRIVATE_INFO_GUARD=1 git push` で、その1回だけ飛ばせる。ほかのフックは動く。
- **AI が動かなかった**: 使用量の上限、通信できないなど。直してから push し直すか、自分で確かめて1回だけ飛ばす。

## 仕組み

| ファイル | 役割 |
| --- | --- |
| `pre-push` | 送るコミットを集めて AI に渡し、答えを見て止めるか決める |
| `collect.awk` | 差分から、足された行だけを行番号つきで取り出す |
| `rules.md` | 何を問題にするか。どの AI にも同じものを渡す |
| `ask-claude` | Claude を呼ぶ。Claude に依存するのはここだけ |

まだ送っていないコミットを、まとめて1回で調べる。途中で書いて後で消したものも履歴に残るので、コミットごとの差分とメッセージを渡す。

見つける基準を変えるときは `rules.md` を直し、`test-ai.sh` で前より悪くなっていないかを見る。

ほかの AI に替えるときは、`ask-claude` の冒頭に書いた約束を守るスクリプトを作り、`git config privateInfoGuard.ask スクリプトの場所` で指定する。

## 調べられないもの

- AI の判断なので、見落とすことも、毎回同じ答えにならないこともある。
- 画像などのバイナリは、ファイル名だけを見る。
- 1回に調べられるのは 500KB まで。超えると止まる。
- コミットの作者名とメールアドレスは調べない。
- secret-push-guard と一緒に使っても、2つは別々に動く。キーが混ざっていれば push は止まるが、その内容は Claude にも送られる。
- `git push --no-verify` を付けると、検査せずに送られる。
