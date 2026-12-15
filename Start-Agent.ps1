# Start-Agent.ps1
# 任意の場所に置いて使用可能。プロジェクトパスを引数で渡す。
#
# 使い方:
#   .\Start-Agent.ps1                              # カレントディレクトリをプロジェクトとして使用
#   .\Start-Agent.ps1 -ProjectPath project-a       # 相対パス指定
#   .\Start-Agent.ps1 -ProjectPath C:\workspace\project-a  # 絶対パス指定
#
# エイリアス登録例 ($PROFILE に追記):
#   function agent-start { & "C:\scripts\Start-Agent.ps1" @args }

param(
    [Parameter(Mandatory=$true, HelpMessage="実行するCoding Agentの名称")]
    [ValidateSet("claude", "codex")]$AgentName = "",

    [Parameter(HelpMessage="対象プロジェクトのパス（絶対・相対どちらでも可）。省略時はカレントディレクトリ")]
    [string]$ProjectPath = ((Get-Location).Path),

    [Parameter(HelpMessage="podman machineの名称（省略時は codingAgentVM）")]
    [string]$MachineName = "codingAgentVM",

    [Parameter(HelpMessage="イメージを強制的に再ビルドする")]
    [switch]$Rebuild
)

# --- 検証 ---
if (-not (Test-Path $ProjectPath)) {
    Write-Error "プロジェクトディレクトリが見つかりません: $ProjectPath"
    exit 1
}

# --- Agent別の変数設定 ---
# デフォルト値
$AgentFullName      = "Coding Agent"     # devcontainer up時に使用するSandbox名に付与するエージェント名
$DockerfileName     = "Dockerfile"       # podman build時に使用
$AgentVersion       = "latest"           # podman build時にインストールするCoding Agentのバージョン(イメージタグとしても使用)
$FirewallScriptName = "init-firewall.sh" # コンテナ作成後に実行するファイアウォールスクリプト
$ImageName          = "coding-agent"     # podman buildで作られるイメージ名
$AgentDir           = ".agent"           # Coding Agent設定やログを格納するディレクトリ
$ContainerAgentDir  = ""
$AgentSettingFile   = ""
$AgentJson          = ""
$PreExecCommand     = ""
$ExecCommand        = ""
$ExecUser           = "node"             # 実行ユーザー名

if ($AgentName -eq "claude") {
    $DockerfileName     = "Dockerfile"
    $AgentVersion       = "latest"
    $FirewallScriptName = "init-firewall.sh"
    $ImageName          = "claude-code"
    $AgentDir           = ".claude"
    $AgentSettingFile   = ""
    $AgentJson          = ".claude.json"
    $PreExecCommand     = "claude update"
    $ExecCommand        = "claude"
}
elseif ($AgentName -eq "codex") {
    $DockerfileName     = "Dockerfile"
    $AgentVersion       = "latest"
    $FirewallScriptName = "init-firewall.sh"
    $ImageName          = "codex-cli"
    $AgentDir           = ".codex"
    $AgentSettingFile   = "config.toml"
    $ExecCommand        = "codex"
}
# --- パスカルケース変換 ---
function ConvertTo-PascalCase {
    param (
        [Parameter(ValueFromPipeline)]
        [string]$Text
    )
    process {
        # 単語をハイフンやスペースで分割し、頭文字を大文字に
        ($Text -split '[-_\s]' | ForEach-Object {
            if ($_.Length -gt 0) {
                $_.Substring(0,1).ToUpper() + $_.Substring(1).ToLower()
            }
        }) -join ''
    }
}

# --- 変数設定 ---
$ScriptDir = $PSScriptRoot # このスクリプト自身のディレクトリ
$ScriptAgentDir = Join-Path $PSScriptRoot $AgentName
$ProjectPath = (Resolve-Path $ProjectPath).Path.TrimEnd('\', '/') # 絶対パスに正規化（ラベルマッチに使うため末尾スラッシュなし）
$ProjectName = (Get-Item $ProjectPath).BaseName
$DevcontainerDir = Join-Path $ScriptAgentDir "devcontainer" # スクリプトディレクトリ/{AgentName}/devcontainer
$DevcontainerConfig = Join-Path $DevcontainerDir "devcontainer.json" # devcontainer.json のパス（ファイル名は固定）
$DockerfilePath = Join-Path $DevcontainerDir $DockerfileName
$ImageNameWithTag = $ImageName + ":" + $AgentVersion
$sha = [System.Security.Cryptography.SHA256]::Create()
$pathHash = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($ProjectPath.ToLowerInvariant()))).Replace("-", "").ToLowerInvariant()
$sha.Dispose()
$BuildImageIdLabel = $pathHash + "-" + $ImageName + "-" + $AgentVersion
$AgentProjectSettingDir = Join-Path (Join-Path $ProjectPath $AgentSettingBaseDir) $AgentDir

# --- 環境変数設定（devcontainer up時に使用） ---
$env:TZ = "Asia/Tokyo"
$env:SCRIPT_DIR = $ScriptDir
$env:AGENT_SCRIPT_DIR = $ScriptAgentDir
$Env:DEVCONTAINER_IMAGE = $ImageNameWithTag
$Env:AGENT_NAME = $AgentName
$Env:AGENT_FULL_NAME = $AgentName | ConvertTo-PascalCase
$Env:PROJECT_NAME = $ProjectName | ConvertTo-PascalCase
$Env:AGENT_PROJECT_SETTING_BASE_DIR = Join-Path $ProjectPath $AgentSettingBaseDir
$Env:AGENT_DIR = $AgentDir
$Env:AGENT_PROJECT_SETTING_FILE = $AgentJson
$Env:AGENT_GLOBAL_SETTING_FILE = Join-Path (Join-Path $PSScriptRoot $AgentName) $AgentSettingFile
$Env:AGENT_GLOBAL_SETTING_FILE_NAME = $AgentSettingFile
$Env:FW_SCRIPT_NAME = $FirewallScriptName
$Env:EXEC_USERNAME = $ExecUser

if ($ContainerAgentDir) {
    $Env:CONTAINER_AGENT_DIR = $ContainerAgentDir
}else{
    $Env:CONTAINER_AGENT_DIR = $AgentDir
}

Write-Host "--- DevContainer 起動・接続スクリプト ---"
Write-Host "プロジェクト    : $ProjectPath"
Write-Host "buildイメージ名 : $ImageNameWithTag"
Write-Host "出力イメージID  : $BuildImageIdLabel"
Write-Host "Devcontainer    : $DevcontainerConfig"
# --- 検証 ---
if (-not $ExecCommand) {
    Write-Error "実行コマンドが見つかりません"
    exit 1
}

if (-not (Test-Path $DevcontainerConfig)) {
    Write-Error "devcontainer.json が見つかりません: $DevcontainerConfig"
    exit 1
}

# --- Step 1: Podman machine の起動 ---
Write-Host "`nPodman machine '$MachineName' を起動しています..."
try {
    podman machine start $MachineName -q
    Write-Host "Podman machine 起動済みまたは起動しました。"
} catch {
    Write-Error "Podman machine の起動に失敗しました: $($_.Exception.Message)"
    exit 1
}

# --- Step 2: デフォルトコネクションの設定 ---
Write-Host "デフォルトの Podman コネクションを '$MachineName' に設定しています..."
try {
    podman system connection default $MachineName
    if ($LASTEXITCODE -ne 0) { throw "podman connection failed" }
    Write-Host "デフォルトコネクションを設定しました。"
} catch {
    Write-Error "コネクション設定に失敗しました: $($_.Exception.Message)"
    exit 1
}

# --- Step 3: プロジェクト側の $AgentDir 等のディレクトリ・ファイルを作成 ---
# devcontainer.json の mounts でのバインド先が存在しない場合は devcontainer up が失敗するため作成しておく
if (-not (Test-Path $AgentProjectSettingDir)) {
    Write-Host "$AgentDir ディレクトリを作成しています: $AgentProjectSettingDir"
    New-Item -ItemType Directory -Path $AgentProjectSettingDir | Out-Null
}

# {AgentName}.jsonなどプロジェクト側に配置するファイルが必要な場合は作成しておく
$AgentJsonFile = Join-Path (Join-Path $ProjectPath $AgentSettingBaseDir) $AgentJson
if ($AgentJson -And (-not (Test-Path $AgentJsonFile))) {
    Write-Host "$AgentJson を作成しています: $AgentJsonFile"
    Set-Content -Path $AgentJsonFile -Value "{}" -Encoding ascii
}

# AGENTS.md と CLAUDE.md のコピー
if ((-not (Test-Path (Join-Path $ProjectPath "AGENTS.md"))) -And (Test-Path (Join-Path $PSScriptRoot "AGENTS.md"))) {
    Copy-Item (Join-Path $PSScriptRoot "AGENTS.md") -Destination $ProjectPath | Out-Null
}
if ((-not (Test-Path (Join-Path $ProjectPath "CLAUDE.md"))) -And (Test-Path (Join-Path $PSScriptRoot "CLAUDE.md"))) {
    Copy-Item (Join-Path $PSScriptRoot "CLAUDE.md") -Destination $ProjectPath | Out-Null
}

# --- Step 4: コンテナイメージのビルド ---
try {
    # イメージが存在しない場合、または -Rebuild 指定時にビルド
    podman image exists $ImageNameWithTag 2>$null
    if (-not $? -or $Rebuild) {
        Write-Host "イメージをビルドしています: $ImageNameWithTag ..."
        podman build `
            -t $ImageNameWithTag `
            -f $DockerfilePath `
            --build-arg "TZ=$env:TZ" `
            --build-arg "AGENT_VERSION=$AgentVersion" `
            --build-arg "FW_SCRIPT_NAME=$FirewallScriptName" `
            --build-arg "USERNAME=$ExecUser" `
            $DevcontainerDir
        if ($LASTEXITCODE -ne 0) { throw "podman build failed: $LASTEXITCODE" }
    }
} catch {
    Write-Error "DevContainer のビルドに失敗しました: $($_.Exception.Message)"
    exit 1
}

podman image exists $ImageNameWithTag 2>$null
if (-not $?) {
    Write-Error "コンテナイメージが見つかりません"
    exit 1
}

# --- Step 5: DevContainer の起動 ---
# --workspace-folder: プロジェクトディレクトリ（${localWorkspaceFolder} に展開される）
# --config: 共通の devcontainer.json を指定（スクリプト置き場に依存しない）
Write-Host "`nDevContainer を起動しています..."
try {
    devcontainer up `
        --workspace-folder $ProjectPath `
        --config $DevcontainerConfig `
        --id-label "imagelabel=$BuildImageIdLabel" `
        --docker-path podman
    if ($LASTEXITCODE -ne 0) { throw "devcontainer up failed: $LASTEXITCODE" }
    Write-Host "DevContainer の起動処理が完了しました。"
} catch {
    Write-Error "DevContainer の起動に失敗しました: $($_.Exception.Message)"
    exit 1
}

# --- Step 6: コンテナ ID の取得 ---
# プロジェクトとエージェントを識別する imagelabel でコンテナを検索する
Write-Host "`nコンテナ ID を検索しています..."
$containerId = $(podman ps `
    --filter "label=imagelabel=$BuildImageIdLabel" `
    --format "{{.ID}}").Trim()

if (-not $containerId) {
    Write-Error "コンテナが見つかりません"
    Write-Error "'devcontainer up' が正常に完了し、コンテナが起動しているか確認してください。"
    exit 1
}
Write-Host "コンテナ ID: $containerId"

# --- Step 7: agent 起動 → インタラクティブ zsh ---
Write-Host "`nコンテナ内で Coding Agent を起動します..."
try {
    # agent 終了後も zsh セッションを維持（デバッグや追加作業のため）
    if ($PreExecCommand) {
        podman exec -it $containerId zsh -c "$PreExecCommand"
    }

    podman exec -it $containerId zsh -c "$ExecCommand; exec zsh"
    Write-Host "インタラクティブセッションが終了しました。"
} catch {
    Write-Error "コンテナ内でのコマンド実行に失敗しました: $($_.Exception.Message)"
    exit 1
}

Write-Host "--- スクリプト完了 ---"
