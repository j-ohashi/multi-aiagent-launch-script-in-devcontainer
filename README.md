# AI Agent DevContainer 起動スクリプト (PowerShell用)

PowerShell スクリプトから Podman + devcontainer CLI を使って、プロジェクトごとに独立した AI エージェント（Claude Code / Codex CLI など）のコンテナを起動・接続するためのセットアップです。

---

## ディレクトリ構成

```
scripts/
├── claude/
│   ├── Start-ClaudeCode.ps1          # Claude Code 起動スクリプト
│   └── .devcontainer/
│       ├── devcontainer.json
│       ├── Dockerfile
│       └── init-firewall.sh
└── codex/                            # Codex CLI など他ツール用（同構成）
    ├── Start-Codex.ps1
    └── .devcontainer/
        ├── devcontainer.json
        ├── Dockerfile
        └── init-firewall.sh

workspace/
├── project-a/
│   └── .claude/                      # 自動生成。Claude Code の設定・履歴
│   └── .codex/                       # 自動生成。Codex の設定・履歴
└── project-b/
    └── .claude/
    └── .codex/
```

スクリプトと `.devcontainer/` はプロジェクトディレクトリの**外**に置きます。各プロジェクトへのパスは実行時引数で渡します。

---

## 前提条件

- **Podman Desktop**（`codingAgentVM` という名前の machine が作成済みであること）
- **devcontainer CLI**（`npm install -g @devcontainers/cli`）
- **PowerShell** 5.1 以上

---

## 使い方

### 基本

```powershell
# カレントディレクトリをプロジェクトとして起動
cd C:\workspace\project-a
.\scripts\claude\Start-ClaudeCode.ps1

# 相対パスで指定
.\scripts\claude\Start-ClaudeCode.ps1 -ProjectPath ..\project-b

# 絶対パスで指定
.\scripts\claude\Start-ClaudeCode.ps1 -ProjectPath C:\workspace\project-a
```

### エイリアス登録（推奨）

`$PROFILE` に追記しておくと短いコマンドで呼び出せます。

```powershell
function claude-start { & "C:\scripts\claude\Start-ClaudeCode.ps1" @args }
function codex-start  { & "C:\scripts\codex\Start-Codex.ps1"  @args }
```

```powershell
# 登録後
cd C:\workspace\project-a
claude-start
claude-start -ProjectPath C:\workspace\project-b
```

### 複数プロジェクトの並行起動

ターミナルウィンドウを分けてそれぞれ実行するだけです。コンテナはプロジェクトパスをキーに別々に管理されます。

```powershell
# ターミナル1
claude-start -ProjectPath C:\workspace\project-a

# ターミナル2（同時に）
claude-start -ProjectPath C:\workspace\project-b
```

---

## スクリプトの動作

実行時に以下のステップを順に行います。(Claude Codeの例)

1. **Podman machine 起動** — `codingAgentVM` を起動する（起動済みの場合はスキップ）
2. **デフォルトコネクション設定** — `codingAgentVM` をデフォルトに設定する
3. **Coding Agent 設定保存ディレクトリ確保** — プロジェクト内に `.claude/` や `.codex/` がなければ作成する
4. **DevContainer 起動** — イメージが存在しない場合、または -Rebuild 指定された際は `podman build` でイメージをビルドし、 `devcontainer up` でコンテナを起動する
5. **コンテナ ID 取得** — ラベルでコンテナを特定する
6. **Coding Agent 起動** — コンテナ内でCoding Agentを実行し、終了後も zsh セッションを維持する

---

## プロジェクト間の分離

クライアントをまたいだ情報の混在を防ぐために、以下の設計で分離しています。

| 対象 | 分離方法 |
|---|---|
| ワークスペース | プロジェクトディレクトリのみをコンテナにバインド |
| Claude Code の設定・会話履歴 | `${localWorkspaceFolder}/.claude` をプロジェクトごとにバインド |
| シェル履歴 | `${devcontainerId}` ベースの named volume でプロジェクトごとに分離 |
| ツール種別（Claude / Codex など） | `--id-label` でコンテナハッシュを分離 |

同一プロジェクトで複数のツールを並行起動する場合、コンテナは `imagelabel` ラベルの値によって区別されます（起動スクリプトの `--id-label` で設定）。

---

## devcontainer.json の主な設定 (Claude Code)

### ネットワーク制限

`postCreateCommand` で `init-firewall.sh` を実行し、コンテナからの外部通信を必要最小限のドメインに制限しています。許可しているドメインは以下の通りです。

- `api.anthropic.com`
- `statsig.anthropic.com` / `statsig.com` / `sentry.io`
- `registry.npmjs.org`
- GitHub IP レンジ（`api.github.com` 経由で動的取得）

ファイアウォール設定後に `https://example.com` へのアクセスが遮断されていることを自動検証します。

### `.claude/` のバインドマウント

```jsonc
"source=${localWorkspaceFolder}/.claude,target=/home/node/.claude,type=bind,consistency=cached"
```

Claude Code の設定・会話履歴・メモリがプロジェクトディレクトリ内に保存されます。コンテナを削除・再作成しても履歴は失われません。

### Marketplace 自動インストールの無効化

```jsonc
"CLAUDE_CODE_DISABLE_OFFICIAL_MARKETPLACE_AUTOINSTALL": "1"
```

`npm install -g` によるインストール環境では起動時に `Failed to install Anthropic marketplace` という警告が表示される既知の問題があります。この環境変数で自動インストール試行を無効化できます（動作には影響しません）。

---

## カスタマイズ

### タイムゾーンの変更

起動スクリプト内の `podman build` 時のオプション `--build-arg`、またはホスト側の環境変数 `TZ` で設定します。デフォルトは `Asia/Tokyo` です。

### 許可ドメインの追加 (Claude Code)

`init-firewall.sh` の以下の箇所にドメインを追記します。

```bash
for domain in \
    "registry.npmjs.org" \
    "api.anthropic.com" \
    "追加したいドメイン" \   # ← ここに追加
    ...
```

### Claude Code のバージョン固定

`devcontainer.json` の `build.args.CLAUDE_CODE_VERSION` を変更します。

```jsonc
"CLAUDE_CODE_VERSION": "2.1.0"
```

---

## トラブルシューティング

**コンテナが見つからないエラーが出る**

`devcontainer up` は完了したがコンテナが特定できない場合は、起動中のコンテナのラベルを確認してください。

```powershell
podman inspect $(podman ps -q) --format "{{.Config.Labels}}"
```

`imagelabel` が期待通りの値になっているか確認します。

**イメージを作り直したい**
起動スクリプトを `-Rebuild` オプション付きで実行します。

または、コンテナとイメージを削除してから再実行します。

```powershell
podman rm -f $(podman ps -aq)
podman rmi $(podman images -q)
```

## 本スクリプト作成時の解説

[複数のAIエージェントを同じプロジェクトディレクトリのdevcontainerで並行起動するPowerShellスクリプト](https://o-84.com/article/multi-aiagent-la…-in-devcontainer/)