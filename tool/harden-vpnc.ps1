param(
    [Parameter(Mandatory)][string]$Source,
    [Parameter(Mandatory)][string]$Destination
)
$ErrorActionPreference = 'Stop'
# Pin the exact upstream script we reviewed; fail closed if a dependency changes.
if ((Get-FileHash -LiteralPath $Source -Algorithm SHA256).Hash -ne 'AD0664B41D3E44422F626E68DD5A7DEE713823AF069FFAF77A554B296AAA26D4') {
    throw 'Unsupported OpenConnect Windows routing script. Review its command construction before updating the build.'
}
$script = [IO.File]::ReadAllText((Resolve-Path -LiteralPath $Source))
$guard = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '../native/vpnc-guard.js'))
$script = $script.Replace('var env = ws.Environment("Process");', "var rawEnv = ws.Environment(`"Process`");`n$guard")
$script = $script.Replace('var logLevel = parseInt(env("LOG_LEVEL")) || INFO;', 'var logLevel = -1;')
$script = $script.Replace('var comspec = ws.ExpandEnvironmentStrings("%comspec%");', '')
$script = $script.Replace('var fullCmd = comspec + " /C \"" + cmd + "\" 2>&1";', 'var fullCmd = safeCommand(cmd);')
$script = $script.Replace('run_silent("chcp 65001");', 'validateNetwork();')
# Delete the unused helper that used to invoke cmd.exe.
$script = [regex]::Replace($script, '(?s)function run_silent\(cmd\)\s*\{.*?\r?\n\}', '')
if ($script.Contains('comspec +') -or !$script.Contains('var fullCmd = safeCommand(cmd);') -or !$script.Contains('function safeCommand(cmd)')) {
    throw 'Failed to harden OpenConnect routing script'
}
[IO.File]::WriteAllText([IO.Path]::GetFullPath($Destination), $script, [Text.UTF8Encoding]::new($false))
