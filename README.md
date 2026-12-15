# AI Agent DevContainer 起動スクリプト

Windows / WSL2 / Podman Machine / Dev Container CLI を使用する Claude Code・Codex 用の公開候補です。実務構成からローカルLLM等を除外しています。更新版は未実行検証です。

## 前提
Windows版Podman、WSL2バックエンドの起動可能なmachine、Windows側Node.js/npm、PowerShell、Dev Container CLI (`npm install -g @devcontainers/cli`)。machine名の既定値は `codingAgentVM`。

## 起動
```powershell
& C:\scripts\Start-Agent.ps1 -AgentName claude -ProjectPath C:\workspace\project-a
& C:\scripts\Start-Agent.ps1 -AgentName codex -ProjectPath C:\workspace\project-a
```
プロジェクトを省略するとカレントディレクトリを使用します。別machineは `-MachineName` で指定します。設定はスクリプト側の `claude/devcontainer` と `codex/devcontainer` に置きます。プロジェクトの `.gitignore` に `.coding_agents/` を追加してください（本リポジトリのignoreは別プロジェクトには適用されません）。認証情報をコミットしないでください。

## 設定と更新
Claudeのhooks/agentsは共通の読み取り専用マウント、Codexのconfigは共通の書き込み可能なディレクトリです。既存configは上書きしません。共有設定へのリンク作成・Windows側のマウント互換性は新規プロジェクトで確認してください。`-Rebuild` はイメージの再ビルドであり、既存コンテナの再作成は保証しません。必要なら対象コンテナを確認して手動で削除し再起動してください。旧版の設定・履歴は自動移行しません。

## 注意
コンテナは完全なセキュリティ境界ではありません。Claudeの通信制限はIPベースでDNS・SSH・ホスト側ネットワーク等に例外があります。CodexはHTTP/HTTPSの宛先を限定していません。IPv6の制御は未確認です。共有設定、認証、ソースへのアクセス範囲を確認してください。
