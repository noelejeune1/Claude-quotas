# Compile Claude Quota avec le compilateur C# fourni par Windows, l'installe et la lance.
$ErrorActionPreference = 'Stop'
$net = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319"
$dest = "$env:LOCALAPPDATA\Programs\ClaudeQuota"
New-Item -ItemType Directory -Force $dest | Out-Null
Get-Process ClaudeQuota -ErrorAction SilentlyContinue | Where-Object Path -eq "$dest\ClaudeQuota.exe" | Stop-Process -Force
$sources = (Get-ChildItem "$PSScriptRoot\*.cs").FullName
# Logo : celui du dépôt, ou la copie placée à côté dans le dossier d'installation
$logo = "$PSScriptRoot\ClaudeLogo.png"
if (-not (Test-Path $logo)) { $logo = "$PSScriptRoot\..\ClaudeLogo.png" }
& "$net\csc.exe" /nologo /utf8output /codepage:65001 /target:winexe /out:"$dest\ClaudeQuota.exe" `
    /lib:"$net\WPF" /r:PresentationFramework.dll /r:PresentationCore.dll /r:WindowsBase.dll /r:System.Xaml.dll `
    /r:System.Windows.Forms.dll /r:System.Drawing.dll /r:System.Web.Extensions.dll /resource:"$logo",ClaudeLogo.png $sources
if ($LASTEXITCODE -ne 0) { throw "Compilation impossible." }
if ($PSScriptRoot -ne $dest) { Remove-Item "$dest\*.cs"; Copy-Item "$PSScriptRoot\*.cs", "$PSScriptRoot\install.ps1", $logo $dest -Force }

# Raccourci dans le menu Démarrer
$link = (New-Object -ComObject WScript.Shell).CreateShortcut("$([Environment]::GetFolderPath('Programs'))\Claude Quota.lnk")
$link.TargetPath = "$dest\ClaudeQuota.exe"
$link.Save()
Start-Process "$dest\ClaudeQuota.exe"
"Installée dans $dest"
