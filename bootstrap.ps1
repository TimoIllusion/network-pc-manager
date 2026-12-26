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
    param([object[]]$Choices)

    $form = New-Dialog 'Network PC Manager - PC Bootstrap' 570 530
    Add-Label $form "Select Windows settings and programs for $($Identity.Name)." 16 36
    $list = New-Object Windows.Forms.CheckedListBox
    $list.Location = New-Object Drawing.Point(16, 55)
    $list.Size = New-Object Drawing.Size(535, 335)
    $list.CheckOnClick = $true
    foreach ($choice in $Choices) { [void]$list.Items.Add($choice.name, ($choice.default -eq $true)) }
    $form.Controls.Add($list)
    Add-Label $form 'Full-access AI sessions can modify system files, install software and run commands without approval. Use on a trusted PC. RustDesk asks for a password during setup.' 398 65
    Add-DialogButtons $form 'Start Setup' 478
    try {
        if ($form.ShowDialog() -eq [Windows.Forms.DialogResult]::OK) {
            foreach ($index in $list.CheckedIndices) { $Choices[$index] }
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
    $settings = @(
    [pscustomobject]@{
        name = 'Windows Remote Desktop (LAN)'
        default = $true
        action = { Enable-RemoteDesktop }
    }
    [pscustomobject]@{
        name = 'Keep PC awake on AC power'
        default = $true
        action = {
            & powercfg.exe /change standby-timeout-ac 0
            if ($LASTEXITCODE -ne 0) { throw 'Could not change standby timeout.' }
        }
    }
)

$manifestPath = Join-Path $PSScriptRoot 'setup_packages.json'
$packages = (Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json).packages
if ($packages -isnot [array]) { throw 'setup_packages.json must contain a packages array.' }
$names = @($settings.name) + 'Codex full access'
foreach ($package in $packages) {
    if ($package.name -isnot [string] -or [string]::IsNullOrWhiteSpace($package.name) -or $package.name -in $names) {
        throw 'Each program in setup_packages.json needs a unique, nonempty name.'
    }
    $names += $package.name
    $installer = $package.installer
    if (-not $installer) {
        $installer = if ($package.winget_id -eq 'RustDesk.RustDesk') { 'rustdesk' } else { 'winget' }
    }
    if ($installer -isnot [string] -or -not $programInstallers.ContainsKey($installer)) {
        throw "Unknown installer for $($package.name) in setup_packages.json."
    }
    if ($installer -in @('winget', 'codex-desktop', 'claude-desktop') -and
        [string]::IsNullOrWhiteSpace($package.winget_id)) {
        throw "Missing winget_id for $($package.name) in setup_packages.json."
    }
    $package | Add-Member -NotePropertyName installer -NotePropertyValue $installer -Force
    $package | Add-Member -NotePropertyName action -NotePropertyValue $programInstallers[$installer] -Force
}

$selected = @(Select-Components -Choices ($settings + @($packages)))
if ($selected.Count -eq 0) { Write-Host 'Setup cancelled or no components selected.'; exit 0 }
Write-Log "Starting bootstrap for $($Identity.Name)."
$results = [ordered]@{}

function Invoke-Step {
    param([string]$Name, [scriptblock]$Action, $Package)
    Write-Log "Starting $Name..."
    try {
        & $Action $Package
        $results[$Name] = 'OK'
        Write-Log "$Name completed."
    } catch {
        $results[$Name] = 'FAILED'
        Write-Log "$Name failed: $($_.Exception.Message)"
    }
}

if ($selected.installer -contains 'codex-cli' -or $selected.installer -contains 'codex-desktop') {
    Invoke-Step 'Codex full access' { Set-CodexFullAccess }
}
foreach ($choice in $selected) {
    Invoke-Step $choice.name $choice.action $choice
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
