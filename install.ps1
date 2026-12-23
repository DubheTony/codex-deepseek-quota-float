# Run from the extracted package in its permanent location.
[CmdletBinding(SupportsShouldProcess)]
param()
$ErrorActionPreference = 'Stop'
foreach ($name in 'node.exe','powershell.exe') {
    Get-Command $name -ErrorAction Stop | Out-Null
}
$extensionRoots = @(
    (Join-Path $env:USERPROFILE '.vscode\extensions'),
    (Join-Path $env:USERPROFILE '.vscode-insiders\extensions')
)
$bundledCodex = $null
foreach ($extensionsRoot in $extensionRoots) {
    if (!(Test-Path -LiteralPath $extensionsRoot -PathType Container)) { continue }
    $extensions = Get-ChildItem -LiteralPath $extensionsRoot -Directory -Filter 'openai.chatgpt-*' |
        Sort-Object LastWriteTime -Descending
    foreach ($extension in $extensions) {
        $candidate = Join-Path $extension.FullName 'bin\windows-x86_64\codex.exe'
        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            $bundledCodex = $candidate
            break
        }
    }
    if ($bundledCodex) { break }
}
$cliExe = Get-Command codex.exe -ErrorAction SilentlyContinue | Select-Object -First 1
$cliCmd = Get-Command codex.cmd -ErrorAction SilentlyContinue | Select-Object -First 1
$cliPackage = $false
if ($cliCmd) {
    $cliRoot = Join-Path (Split-Path $cliCmd.Source) 'node_modules/@openai/codex'
    if (Test-Path -LiteralPath $cliRoot -PathType Container) {
        $cliPackage = [bool](Get-ChildItem -LiteralPath $cliRoot -Filter codex.exe -Recurse | Select-Object -First 1)
    }
}
if (!$bundledCodex -and !$cliExe -and !$cliPackage) {
    throw 'Install and sign in to the OpenAI Codex VS Code extension or the official Codex CLI.'
}
foreach ($name in '浮窗.ps1','峰谷.ps1','窗口联动.cs','ds-calendar.json','ds-update.js','ds-sources.js') {
    if (!(Test-Path -LiteralPath (Join-Path $PSScriptRoot $name) -PathType Leaf)) { throw "Missing: $name" }
}
$compiler = @('Framework64','Framework') | ForEach-Object {
    Join-Path $env:WINDIR "Microsoft.NET\$_\v4.0.30319\csc.exe"
} | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (!$compiler) { throw 'Windows .NET Framework compiler not found.' }
$exe = Join-Path $PSScriptRoot '窗口联动.exe'
$link = Join-Path ([Environment]::GetFolderPath('Startup')) 'Codex额度浮窗联动.lnk'
$shell = New-Object -ComObject WScript.Shell
if ((Test-Path -LiteralPath $link) -and ($shell.CreateShortcut($link).TargetPath -ne $exe)) {
    throw 'An existing startup shortcut points to another installation. Leave it intact and resolve the location first.'
}
if ($PSCmdlet.ShouldProcess($PSScriptRoot,'Build monitor, enable at sign-in and start')) {
    if (!(Test-Path -LiteralPath $exe)) {
        & $compiler /nologo /target:winexe "/out:$exe" (Join-Path $PSScriptRoot '窗口联动.cs')
        if ($LASTEXITCODE -ne 0) { throw 'Compilation failed.' }
    }
    $shortcut = $shell.CreateShortcut($link)
    $shortcut.TargetPath = $exe
    $shortcut.WorkingDirectory = $PSScriptRoot
    $shortcut.Save()
    Start-Process -FilePath $exe -WorkingDirectory $PSScriptRoot -WindowStyle Hidden
}
