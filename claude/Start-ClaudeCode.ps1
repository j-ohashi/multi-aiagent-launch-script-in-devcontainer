# Start-ClaudeCode.ps1
# 任意の場所に置いて使用可能。プロジェクトパスを引数で渡す。
#
# 使い方:
#   .\Start-ClaudeCode.ps1                              # カレントディレクトリをプロジェクトとして使用
#   .\Start-ClaudeCode.ps1 -ProjectPath project-a       # 相対パス指定
#   .\Start-ClaudeCode.ps1 -ProjectPath C:\workspace\project-a  # 絶対パス指定
#
# エイリアス登録例 ($PROFILE に追記):
#   function claude-start { & "C:\scripts\Start-ClaudeCode.ps1" @args }

param(
    [Parameter(HelpMessage="対象プロジェクトのパス（絶対・相対どちらでも可）。省略時はカレントディレクトリ")]
    [string]$ProjectPath = "",

    [Parameter(HelpMessage="共通 .devcontainer のパス（省略時はこのスクリプトと同じディレクトリ）")]
    [string]$DevcontainerConfig = "",

    [Parameter(HelpMessage="イメージを強制的に再ビルドする")]
    [switch]$Rebuild
)

$env:CLAUDE_SCRIPTS_DIR = "$PSScriptRoot" # このスクリプト自身のディレクトリ

# --- 設定 ---
# ProjectPath が省略された場合はカレントディレクトリを使用
if (-not $ProjectPath) {
    $ProjectPath = (Get-Location).Path
}

# DevcontainerConfig が省略された場合、このスクリプトと同階層の .devcontainer を使う
if (-not $DevcontainerConfig) {
    $DevcontainerConfig = Join-Path $PSScriptRoot ".devcontainer"
}

$DevcontainerJson = Join-Path $DevcontainerConfig "devcontainer.json"

# --- 検証 ---
if (-not (Test-Path $ProjectPath)) {
    Write-Error "プロジェクトディレクトリが見つかりません: $ProjectPath"
    exit 1
}
if (-not (Test-Path $DevcontainerJson)) {
    Write-Error "devcontainer.json が見つかりません: $DevcontainerJson"
    exit 1
}

# 絶対パスに正規化（ラベルマッチに使うため末尾スラッシュなし）
$ProjectPath = (Resolve-Path $ProjectPath).Path.TrimEnd('\', '/')
$ProjectName = (Get-Item $ProjectPath).BaseName
$ImageName   = "$ProjectName`-claude-code:latest"  # 例: project-a-claude-code:latest
$Env:DEVCONTAINER_IMAGE = $ImageName
$BuildImageIdLabel = $ProjectName + "-claude"

Write-Host "--- DevContainer 起動・接続スクリプト ---"
Write-Host "プロジェクト    : $ProjectPath"
Write-Host "buildイメージ名 : $ImageName"
Write-Host "出力イメージID  : $BuildImageIdLabel"
Write-Host "Devcontainer    : $DevcontainerConfig"

# --- Step 1: Podman machine の起動 ---
Write-Host "`nPodman machine 'codingAgentVM' を起動しています..."
try {
    podman machine start codingAgentVM -q
    Write-Host "Podman machine 起動済みまたは起動しました。"
} catch {
    Write-Error "Podman machine の起動に失敗しました: $($_.Exception.Message)"
    exit 1
}

# --- Step 2: デフォルトコネクションの設定 ---
Write-Host "デフォルトの Podman コネクションを 'codingAgentVM' に設定しています..."
try {
    podman system connection default codingAgentVM
    Write-Host "デフォルトコネクションを設定しました。"
} catch {
    Write-Warning "コネクション設定に失敗しました（既に設定済みの可能性あり）: $($_.Exception.Message)"
}

# --- Step 3: プロジェクト側の .claude ディレクトリを確保 ---
# devcontainer.json の mounts で ${localWorkspaceFolder}/.claude をバインドしているため、
# バインド先が存在しない場合は devcontainer up が失敗する
$ClaudeDir = Join-Path $ProjectPath ".claude"
if (-not (Test-Path $ClaudeDir)) {
    Write-Host ".claude ディレクトリを作成しています: $ClaudeDir"
    New-Item -ItemType Directory -Path $ClaudeDir | Out-Null
}

# --- Step 4: DevContainer の起動 ---
# --workspace-folder: プロジェクトディレクトリ（${localWorkspaceFolder} に展開される）
# --config: 共通の devcontainer.json を指定（スクリプト置き場に依存しない）
Write-Host "`nDevContainer を起動しています..."
try {
    # イメージが存在しない場合、または -Rebuild 指定時にビルド
    $imageExists = podman image exists $ImageName 2>$null; $?
    if (-not $imageExists -or $Rebuild) {
        Write-Host "イメージをビルドしています: $ImageName ..."
        $TZ = if ($Env:TZ) { $Env:TZ } else { "Asia/Tokyo" }
        podman build `
            -t $ImageName `
            -f "$DevcontainerConfig\Dockerfile" `
            --build-arg "TZ=$TZ" `
            --build-arg "CLAUDE_CODE_VERSION=latest" `
            $DevcontainerConfig
    }

    devcontainer up `
        --workspace-folder $ProjectPath `
        --config $DevcontainerJson `
        --id-label "imagelabel=$BuildImageIdLabel" `
        --docker-path podman
    Write-Host "DevContainer の起動処理が完了しました。"
} catch {
    Write-Error "DevContainer の起動に失敗しました: $($_.Exception.Message)"
    exit 1
}

# --- Step 5: コンテナ ID の取得 ---
# devcontainer up は devcontainer.local_folder ラベルに --workspace-folder の値を設定するが --id-label が設定されると自動設定されなくなる
# devcontainer.json の runArgs にて ラベルに aiagent.name=codexを設定することでagentを分けていたが --id-labelの内容でフィルタするように変更
Write-Host "`nコンテナ ID を検索しています..."
$containerId = $(podman ps `
    --filter "label=imagelabel=$BuildImageIdLabel" `
    --format "{{.ID}}").Trim()

if (-not $containerId) {
    Write-Error "コンテナが見つかりません（フォルダ: $ProjectPath）"
    Write-Error "'devcontainer up' が正常に完了し、コンテナが起動しているか確認してください。"
    exit 1
}
Write-Host "コンテナ ID: $containerId"

# --- Step 6: claude 起動 → インタラクティブ zsh ---
Write-Host "`nコンテナ内で Claude Code を起動します..."
try {
    # claude 終了後も zsh セッションを維持（デバッグや追加作業のため）
    podman exec -it $containerId zsh -c 'claude update'
    podman exec -it $containerId zsh -c 'claude; exec zsh'
    Write-Host "インタラクティブセッションが終了しました。"
} catch {
    Write-Error "コンテナ内でのコマンド実行に失敗しました: $($_.Exception.Message)"
    exit 1
}

Write-Host "--- スクリプト完了 ---"
