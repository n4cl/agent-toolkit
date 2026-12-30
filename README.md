# agent-toolkit

AI エージェントに仕事を任せるための道具を集めたリポジトリ。1つのフォルダに1つずつ置いている。

## スキル

| スキル | できること |
| --- | --- |
| [slack-news](slack-news/README.md) | Slack を読み、自分に関わる動きと対応漏れだけを知らせる |

## git フック

| フック | できること |
| --- | --- |
| [secret-push-guard](secret-push-guard/README.md) | キーやパスワードが混ざっていたら `git push` を止める |
| [private-info-guard](private-info-guard/README.md) | 個人名や会社名などが混ざっていないか AI が読み、あれば `git push` を止める |

## Claude Code のフック

| フック | できること |
| --- | --- |
| [purpose-check](purpose-check/README.md) | 進めているプロジェクトの目的が書かれていなければ最初に聞き、決まるまで編集とコマンドを止める |

使い方は、各フォルダの README に書いてある。
