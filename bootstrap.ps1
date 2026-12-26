# Network PC Manager - optional Windows PC bootstrap
#Requires -Version 5.1
$ErrorActionPreference = 'Stop'
$LogFile = Join-Path $PSScriptRoot 'bootstrap.log'
$PowerShellExe = Join-Path $PSHOME 'powershell.exe'
$Identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$Principal = New-Object Security.Principal.WindowsPrincipal($Identity)

function Write-Log {
    param([string]$Message)
    $line = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $Message"
    Write-Host $line
    Add-Content -LiteralPath $LogFile -Value $line -Encoding UTF8
}

if (-not $Principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or $Identity.IsSystem) {
    Write-Host 'Run bootstrap.bat as administrator from your own Windows administrator account.'
    exit 1
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()

function New-Dialog {
    param([string]$Title, [int]$Width, [int]$Height)
    $form = New-Object Windows.Forms.Form
    $form.Text = $Title
    $form.ClientSize = New-Object Drawing.Size($Width, $Height)
    $form.StartPosition = 'CenterScreen'
    $form.FormBorderStyle = 'FixedDialog'
    $form.MaximizeBox = $false
    return $form
}

function Add-Label {
    param($Form, [string]$Text, [int]$Top, [int]$Height)
    $label = New-Object Windows.Forms.Label
    $label.Text = $Text
    $label.Location = New-Object Drawing.Point(16, $Top)
    $label.Size = New-Object Drawing.Size(($Form.ClientSize.Width - 32), $Height)
    $Form.Controls.Add($label)
}

function Add-DialogButtons {
    param($Form, [string]$Text, [int]$Top)
    $ok = New-Object Windows.Forms.Button
    $ok.Text = $Text
    $ok.Location = New-Object Drawing.Point(($Form.ClientSize.Width - 230), $Top)
    $ok.Size = New-Object Drawing.Size(105, 34)
    $ok.DialogResult = [Windows.Forms.DialogResult]::OK
    $Form.AcceptButton = $ok
    $Form.Controls.Add($ok)
    $cancel = New-Object Windows.Forms.Button
    $cancel.Text = 'Cancel'
    $cancel.Location = New-Object Drawing.Point(($Form.ClientSize.Width - 115), $Top)
    $cancel.Size = New-Object Drawing.Size(100, 34)
    $cancel.DialogResult = [Windows.Forms.DialogResult]::Cancel
    $Form.CancelButton = $cancel
    $Form.Controls.Add($cancel)
}

function Select-Components {
    $form = New-Dialog 'Network PC Manager - PC Bootstrap' 570 440
    Add-Label $form "Set up $($Identity.Name). Google Chrome is always included." 16 36
    $choices = @(
        @{ Key = 'agent'; Label = 'Network PC Manager agent'; Default = $true }
        @{ Key = 'rdp'; Label = 'Windows Remote Desktop (LAN)'; Default = $true }
        @{ Key = 'rustdesk'; Label = 'RustDesk (unattended access)'; Default = $true }
        @{ Key = 'codex'; Label = 'Codex CLI (full access, administrator shortcut)'; Default = $true }
        @{ Key = 'codexDesktop'; Label = 'ChatGPT / Codex desktop app (full access)'; Default = $true }
        @{ Key = 'claude'; Label = 'Claude Code (administrator shortcut)'; Default = $false }
        @{ Key = 'claudeDesktop'; Label = 'Claude Desktop'; Default = $false }
        @{ Key = 'git'; Label = 'Git for Windows'; Default = $true }
        @{ Key = 'powershell'; Label = 'PowerShell 7'; Default = $true }
        @{ Key = 'packages'; Label = 'Extra software from setup_packages.json'; Default = $false }
        @{ Key = 'awake'; Label = 'Keep PC awake on AC power'; Default = $true }
    )
    $list = New-Object Windows.Forms.CheckedListBox
    $list.Location = New-Object Drawing.Point(16, 55)
    $list.Size = New-Object Drawing.Size(535, 245)
    $list.CheckOnClick = $true
    foreach ($choice in $choices) { [void]$list.Items.Add($choice.Label, $choice.Default) }
    $form.Controls.Add($list)
    Add-Label $form 'Full-access AI sessions can modify system files, install software and run commands without approval. Use on a trusted PC. RustDesk asks for a password during setup.' 308 65
    Add-DialogButtons $form 'Start Setup' 388
    try {
        if ($form.ShowDialog() -eq [Windows.Forms.DialogResult]::OK) {
            'chrome'
            foreach ($index in $list.CheckedIndices) { $choices[$index].Key }
        }
    } finally { $form.Dispose() }
}

function Read-RustDeskPassword {
    $form = New-Dialog 'RustDesk - unattended access' 445 205
    Add-Label $form 'Enter a unique permanent password (12+ characters recommended).' 15 28
    $password = New-Object Windows.Forms.TextBox
    $password.Location = New-Object Drawing.Point(16, 48)
    $password.Width = 413
    $password.UseSystemPasswordChar = $true
    $form.Controls.Add($password)
    Add-Label $form 'Confirm password' 78 22
    $confirm = New-Object Windows.Forms.TextBox
    $confirm.Location = New-Object Drawing.Point(16, 103)
    $confirm.Width = 413
    $confirm.UseSystemPasswordChar = $true
    $form.Controls.Add($confirm)
    Add-DialogButtons $form 'Set Password' 150
    try {
        while ($form.ShowDialog() -eq [Windows.Forms.DialogResult]::OK) {
            if ($password.Text.Length -ge 6 -and $password.Text -ceq $confirm.Text) {
                return $password.Text
            }
            [void][Windows.Forms.MessageBox]::Show('Use at least 6 characters and matching passwords.')
            $form.DialogResult = [Windows.Forms.DialogResult]::None
        }
    } finally {
        $password.Clear()
        $confirm.Clear()
        $form.Dispose()
    }
}

function Update-ProcessPath {
    $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' +
        [Environment]::GetEnvironmentVariable('Path', 'User')
}

function Install-WingetPackage {
    param([string]$Id, [string]$Source = 'winget')
    if (-not (Get-Command winget.exe -ErrorAction SilentlyContinue)) {
        throw 'WinGet is unavailable. Install or update App Installer from the Microsoft Store and retry.'
    }
    & winget.exe list --id $Id --exact --source $Source --accept-source-agreements --disable-interactivity | Out-Host
    if ($LASTEXITCODE -eq 0) {
        Write-Log "$Id is already installed."
        return
    }
    & winget.exe install --id $Id --exact --source $Source --accept-source-agreements --accept-package-agreements --disable-interactivity --silent | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "WinGet installation for $Id failed with exit code $LASTEXITCODE." }
    Update-ProcessPath
}

function Install-NativeCli {
    param([string]$Name, [string]$InstallerUrl, [string]$ExecutablePath)
    if (-not (Test-Path -LiteralPath $ExecutablePath)) {
        $installer = Join-Path $env:TEMP "$Name-install-$([guid]::NewGuid()).ps1"
        try {
            Invoke-WebRequest -UseBasicParsing -Uri $InstallerUrl -OutFile $installer
            & $PowerShellExe -NoProfile -ExecutionPolicy Bypass -File $installer
            if ($LASTEXITCODE -ne 0) { throw "$Name installer exited with code $LASTEXITCODE." }
        } finally { Remove-Item -LiteralPath $installer -ErrorAction SilentlyContinue }
    }
    Update-ProcessPath
    if (-not (Test-Path -LiteralPath $ExecutablePath)) { throw "$Name executable was not found at $ExecutablePath." }
    & $ExecutablePath --version | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "$Name version check failed." }
}

function Set-CodexFullAccess {
    $codexHome = if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $env:USERPROFILE '.codex' }
    New-Item -ItemType Directory -Path $codexHome -Force | Out-Null
    $config = Join-Path $codexHome 'config.toml'
    $lines = @()
    if (Test-Path -LiteralPath $config) { $lines = @(Get-Content -LiteralPath $config -Encoding UTF8) }
    $settings = @('sandbox_mode = "danger-full-access"', 'approval_policy = "never"')
    $root = @()
    $tables = @()
    $inTable = $false
    foreach ($line in $lines) {
        if ($line -match '^\s*\[') { $inTable = $true }
        if ($inTable) {
            $tables += $line
        } elseif ($line -notmatch '^\s*(sandbox_mode|approval_policy)\s*=') {
            $root += $line
        } elseif ($line -notmatch '=\s*("([^"\\]|\\.)*"|''[^'']*'')\s*(#.*)?$') {
            throw "Existing Codex config uses a non-string permission setting. Set Full access in Codex manually: $config"
        }
    }
    $updated = @($settings) + $root + $tables
    if (($lines -join [Environment]::NewLine) -ne ($updated -join [Environment]::NewLine)) {
        if (Test-Path -LiteralPath $config) { Copy-Item -LiteralPath $config -Destination "$config.bootstrap-backup" -Force }
        [IO.File]::WriteAllLines($config, [string[]]$updated, (New-Object Text.UTF8Encoding($false)))
    }
    Write-Log 'Codex configured for full access and no command approval prompts.'
}

function New-AdminShortcut {
    param([string]$Name, [string]$Target, [string]$Arguments)
    $desktop = [Environment]::GetFolderPath('DesktopDirectory')
    if (-not $desktop) { throw 'The current account has no desktop folder.' }
    $path = Join-Path $desktop "$Name.lnk"
    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($path)
    $shortcut.TargetPath = $Target
    $shortcut.Arguments = $Arguments
    $shortcut.WorkingDirectory = $env:USERPROFILE
    $shortcut.Save()
    # Shell Link header flags, RunAsUser (0x00002000).
    $bytes = [IO.File]::ReadAllBytes($path)
    $bytes[0x15] = $bytes[0x15] -bor 0x20
    [IO.File]::WriteAllBytes($path, $bytes)
    Write-Log "Created administrator shortcut: $Name"
}

function Install-Agent {
    $taskName = 'NetworkPCManager-ShutdownAgent'
    $agent = Join-Path $env:ProgramFiles 'NetworkPCManager\shutdown_agent.exe'
    $task = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
    if ($task -and (Test-Path -LiteralPath $agent)) {
        $port = 9876
        if ([string]$task.Actions.Arguments -match '--port\s+(\d+)') { $port = [int]$Matches[1] }
        try {
            $health = Invoke-RestMethod -Uri "http://127.0.0.1:$port/health" -TimeoutSec 3
            if ($health.status -eq 'ok') { Write-Log "Existing agent is running on port $port."; return }
        } catch { }
        Start-ScheduledTask -TaskName $taskName
        Start-Sleep -Seconds 3
    } else {
        $installer = Join-Path $PSScriptRoot 'install.ps1'
        if (-not (Test-Path -LiteralPath $installer)) { throw 'Extract the full Windows release ZIP before running bootstrap.bat.' }
        & $PowerShellExe -NoProfile -ExecutionPolicy Bypass -File $installer
        if ($LASTEXITCODE -ne 0) { throw "Agent installer exited with code $LASTEXITCODE." }
        $task = Get-ScheduledTask -TaskName $taskName
        $port = 9876
        if ([string]$task.Actions.Arguments -match '--port\s+(\d+)') { $port = [int]$Matches[1] }
    }
    for ($attempt = 0; $attempt -lt 10; $attempt++) {
        try {
            $health = Invoke-RestMethod -Uri "http://127.0.0.1:$port/health" -TimeoutSec 3
            if ($health.status -eq 'ok') { return }
        } catch { }
        Start-Sleep -Seconds 2
    }
    throw 'The installed agent did not pass its health check.'
}

function Enable-RemoteDesktop {
    $edition = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').EditionID
    if ($edition -match '^(Core|Starter|Cloud)') { throw "Windows edition $edition does not support RDP hosting. Select RustDesk instead." }
    $profiles = @(Get-NetConnectionProfile)
    foreach ($profile in $profiles | Where-Object NetworkCategory -eq 'Public') {
        $choice = [Windows.Forms.MessageBox]::Show(
            "Network '$($profile.Name)' is Public. Mark it Private if you trust this LAN for Remote Desktop?",
            'Remote Desktop network', [Windows.Forms.MessageBoxButtons]::YesNo)
        if ($choice -eq [Windows.Forms.DialogResult]::Yes) {
            Set-NetConnectionProfile -InterfaceIndex $profile.InterfaceIndex -NetworkCategory Private
        }
    }
    if (-not (Get-NetConnectionProfile | Where-Object NetworkCategory -in @('Private', 'DomainAuthenticated'))) {
        throw 'Remote Desktop requires a trusted Private or Domain network. Connect to one and retry.'
    }
    $terminalServer = 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server'
    $rdpTcp = Join-Path $terminalServer 'WinStations\RDP-Tcp'
    Set-ItemProperty -Path $terminalServer -Name fDenyTSConnections -Value 0
    Set-ItemProperty -Path $rdpTcp -Name UserAuthentication -Value 1
    $port = (Get-ItemProperty -Path $rdpTcp -Name PortNumber).PortNumber
    $rule = 'NetworkPCManager-RemoteDesktop-LAN'
    if (Get-NetFirewallRule -Name $rule -ErrorAction SilentlyContinue) { Remove-NetFirewallRule -Name $rule }
    New-NetFirewallRule -Name $rule -DisplayName 'Network PC Manager Remote Desktop (LAN)' -Direction Inbound -Action Allow -Protocol TCP -LocalPort $port -RemoteAddress LocalSubnet -Profile Private,Domain | Out-Null
    Start-Service -Name TermService
    $listener = $null
    for ($attempt = 0; $attempt -lt 10 -and -not $listener; $attempt++) {
        $listener = Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue
        if (-not $listener) { Start-Sleep -Seconds 1 }
    }
    if (-not $listener) { throw "RDP is configured but port $port is not listening. A restart may be needed." }
    Write-Log "RDP listening on $env:COMPUTERNAME port $port. Sign in as $($Identity.Name) using the Windows account password."
}

function Install-RustDesk {
    $password = Read-RustDeskPassword
    if (-not $password) { throw 'RustDesk password setup was cancelled.' }
    $exe = Join-Path $env:ProgramFiles 'RustDesk\rustdesk.exe'
    if (-not (Test-Path -LiteralPath $exe)) {
        # RustDesk publishes its supported Windows installer directly on GitHub.
        $release = Invoke-RestMethod -Uri 'https://api.github.com/repos/rustdesk/rustdesk/releases/latest' -Headers @{
            'User-Agent' = 'Network-PC-Manager'
            'Accept' = 'application/vnd.github+json'
        }
        $assets = @($release.assets | Where-Object { $_.name -like 'rustdesk-*-x86_64.msi' })
        if ($assets.Count -ne 1) { throw 'The latest official RustDesk x64 MSI could not be identified.' }
        $asset = $assets[0]
        if ($asset.digest -notmatch '^sha256:([a-fA-F0-9]{64})$') { throw 'RustDesk release checksum is unavailable.' }
        $expectedHash = $Matches[1]
        if ($asset.browser_download_url -notlike 'https://github.com/rustdesk/rustdesk/releases/download/*') {
            throw 'Unexpected RustDesk installer download URL.'
        }
        $installer = Join-Path $env:TEMP "RustDesk-$([guid]::NewGuid()).msi"
        try {
            Write-Log "Downloading official RustDesk release $($release.tag_name)."
            Invoke-WebRequest -UseBasicParsing -Uri $asset.browser_download_url -OutFile $installer
            if ((Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash -ne $expectedHash) {
                throw 'RustDesk installer checksum did not match the official release.'
            }
            $process = Start-Process -FilePath msiexec.exe -ArgumentList "/i `"$installer`" /qn /norestart INSTALLPRINTER=N" -PassThru -Wait
            if ($process.ExitCode -notin @(0,3010)) { throw "RustDesk MSI installation failed with exit code $($process.ExitCode)." }
        } finally { Remove-Item -LiteralPath $installer -ErrorAction SilentlyContinue }
    }
    if (-not (Test-Path -LiteralPath $exe)) { throw 'RustDesk executable was not found.' }
    if (-not (Get-Service -Name RustDesk -ErrorAction SilentlyContinue)) {
        $process = Start-Process -FilePath $exe -ArgumentList '--install-service' -PassThru -Wait
        if ($process.ExitCode -ne 0) { throw 'RustDesk service installation failed.' }
    }
    for ($attempt = 0; $attempt -lt 15 -and -not (Get-Service -Name RustDesk -ErrorAction SilentlyContinue); $attempt++) {
        Start-Sleep -Seconds 2
    }
    Set-Service -Name RustDesk -StartupType Automatic
    Start-Service -Name RustDesk
    (Get-Service -Name RustDesk).WaitForStatus('Running', [TimeSpan]::FromSeconds(30))
    try {
        # Quote the process argument, including any embedded quotes/backslashes.
        $quoted = '"' + [regex]::Replace([regex]::Replace($password, '(\\*)"', '$1$1\"'), '(\\+)$', '$1$1') + '"'
        $process = Start-Process -FilePath $exe -ArgumentList "--password $quoted" -PassThru -Wait
        if ($process.ExitCode -ne 0) { throw 'RustDesk rejected the password configuration.' }
    } catch { throw 'RustDesk password configuration failed.' }
    finally { $password = $null; $quoted = $null }
    $id = ''
    for ($attempt = 0; $attempt -lt 10 -and -not $id; $attempt++) {
        $id = ((& $exe --get-id | Out-String).Trim())
        if (-not $id) { Start-Sleep -Seconds 2 }
    }
    if (-not $id) { throw 'RustDesk is installed but its ID is unavailable; open RustDesk to check its connection.' }
    Write-Log "RustDesk ID: $id"
    [void][Windows.Forms.MessageBox]::Show("RustDesk ID: $id", 'RustDesk installed')
}

$selected = @(Select-Components)
if ($selected.Count -eq 0) { Write-Host 'Setup cancelled.'; exit 0 }
Write-Log "Starting bootstrap for $($Identity.Name)."
$results = [ordered]@{}
function Invoke-Step {
    param([string]$Name, [scriptblock]$Action)
    Write-Log "Starting $Name..."
    try {
        & $Action
        $results[$Name] = 'OK'
        Write-Log "$Name completed."
    } catch {
        $results[$Name] = 'FAILED'
        Write-Log "$Name failed: $($_.Exception.Message)"
    }
}

Invoke-Step 'Google Chrome' { Install-WingetPackage 'Google.Chrome' }
if ('agent' -in $selected) { Invoke-Step 'Management agent' { Install-Agent } }
if ('rdp' -in $selected) { Invoke-Step 'Windows Remote Desktop' { Enable-RemoteDesktop } }
if ('rustdesk' -in $selected) { Invoke-Step 'RustDesk' { Install-RustDesk } }
if ('awake' -in $selected) {
    Invoke-Step 'AC power settings' {
        & powercfg.exe /change standby-timeout-ac 0
        if ($LASTEXITCODE -ne 0) { throw 'Could not change standby timeout.' }
    }
}
if ('git' -in $selected) { Invoke-Step 'Git' { Install-WingetPackage 'Git.Git' } }
if ('powershell' -in $selected) { Invoke-Step 'PowerShell 7' { Install-WingetPackage 'Microsoft.PowerShell' } }
if ('codex' -in $selected -or 'codexDesktop' -in $selected) {
    Invoke-Step 'Codex full access' { Set-CodexFullAccess }
}
if ('codex' -in $selected) {
    Invoke-Step 'Codex CLI' {
        $codexBin = if ($env:CODEX_INSTALL_DIR) { $env:CODEX_INSTALL_DIR } else {
            Join-Path $env:LOCALAPPDATA 'Programs\OpenAI\Codex\bin'
        }
        $exe = Join-Path $codexBin 'codex.exe'
        $previousNonInteractive = $env:CODEX_NON_INTERACTIVE
        try {
            $env:CODEX_NON_INTERACTIVE = '1'
            Install-NativeCli 'Codex' 'https://chatgpt.com/codex/install.ps1' $exe
        } finally { $env:CODEX_NON_INTERACTIVE = $previousNonInteractive }
        New-AdminShortcut 'Codex CLI (Administrator)' $exe '--sandbox danger-full-access --ask-for-approval never'
        Write-Log 'Open the Codex shortcut and sign in to your ChatGPT account.'
    }
}
if ('codexDesktop' -in $selected) {
    Invoke-Step 'ChatGPT / Codex desktop' {
        Install-WingetPackage '9PLM9XGG6VKS' 'msstore'
        Write-Log 'Open ChatGPT from Start using Run as administrator, sign in, and verify Full access in the permissions menu.'
    }
}
if ('claudeDesktop' -in $selected) {
    Invoke-Step 'Claude Desktop' {
        Install-WingetPackage 'Anthropic.Claude'
        Write-Log 'Open Claude Desktop and sign in to your Claude account.'
    }
}
if ('claude' -in $selected) {
    Invoke-Step 'Claude Code' {
        if (-not (Get-Command git.exe -ErrorAction SilentlyContinue)) { Install-WingetPackage 'Git.Git' }
        $exe = Join-Path $env:USERPROFILE '.local\bin\claude.exe'
        Install-NativeCli 'Claude' 'https://claude.ai/install.ps1' $exe
        New-AdminShortcut 'Claude Code (Administrator)' $exe '--permission-mode bypassPermissions'
        Write-Log 'Open the Claude Code shortcut and complete the subscription login and first-run permission prompts.'
    }
}
if ('packages' -in $selected) {
    Invoke-Step 'Extra package list' {
        $packages = (Get-Content -LiteralPath (Join-Path $PSScriptRoot 'setup_packages.json') -Raw | ConvertFrom-Json).packages
        foreach ($pkg in $packages) {
            if ($pkg.winget_id -in @('Google.Chrome', 'RustDesk.RustDesk')) { continue }
            Invoke-Step $pkg.name { Install-WingetPackage $pkg.winget_id }
        }
    }
}

Write-Host ''
Write-Log 'Bootstrap results:'
foreach ($result in $results.GetEnumerator()) { Write-Log "$($result.Key): $($result.Value)" }
Write-Host "Log: $LogFile"
if ($results.Values -contains 'FAILED') {
    Write-Host 'Some steps failed. Fix the reported problem and rerun the selected components.'
    exit 1
}
Write-Host 'Setup complete. Complete AI sign-in from the installed applications.'
