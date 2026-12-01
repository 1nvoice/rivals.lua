# roblox_dumper.ps1 - external read-only dumper (PowerShell, zero install)
# Uso:  powershell -ExecutionPolicy Bypass -File roblox_dumper.ps1
#       powershell -ExecutionPolicy Bypass -File roblox_dumper.ps1 -ProcessName RobloxPlayerBeta

param(
    [string]$ProcessName = "RobloxPlayerBeta",
    [string]$OutFile = "roblox_dump.txt"
)

Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class MemApi {
    [DllImport("kernel32.dll", SetLastError=true)]
    public static extern IntPtr OpenProcess(uint access, bool inherit, int pid);
    [DllImport("kernel32.dll", SetLastError=true)]
    public static extern bool ReadProcessMemory(IntPtr h, IntPtr addr, byte[] buf, IntPtr size, out IntPtr read);
    [DllImport("kernel32.dll", SetLastError=true)]
    public static extern bool CloseHandle(IntPtr h);
}
"@

$PROCESS_VM_READ        = 0x0010
$PROCESS_QUERY_INFO     = 0x0400

function Read-Bytes($h, [uint64]$addr, [int]$n) {
    $buf = New-Object byte[] $n
    $read = [IntPtr]::Zero
    $ok = [MemApi]::ReadProcessMemory($h, [IntPtr][int64]$addr, $buf, [IntPtr]$n, [ref]$read)
    if (-not $ok) { return $null }
    return $buf
}

function SigScan($h, [uint64]$start, [int]$size, [string]$pattern) {
    $hay = Read-Bytes $h $start $size
    if ($null -eq $hay) { return [uint64]0 }
    $tokens = $pattern.Trim().Split(' ')
    $pat = New-Object int[] $tokens.Count
    for ($k = 0; $k -lt $tokens.Count; $k++) {
        if ($tokens[$k] -eq '??' -or $tokens[$k] -eq '?') { $pat[$k] = -1 }
        else { $pat[$k] = [Convert]::ToInt32($tokens[$k], 16) }
    }
    $limit = $hay.Length - $pat.Count
    for ($i = 0; $i -le $limit; $i++) {
        $ok = $true
        for ($j = 0; $j -lt $pat.Count; $j++) {
            if ($pat[$j] -ne -1 -and $hay[$i + $j] -ne $pat[$j]) { $ok = $false; break }
        }
        if ($ok) { return [uint64]($start + $i) }
    }
    return [uint64]0
}

$proc = Get-Process -Name $ProcessName -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $proc) {
    Write-Host "processo '$ProcessName' nao encontrado. abra o jogo primeiro." -ForegroundColor Red
    exit 1
}

Write-Host "processo: $($proc.ProcessName)  pid=$($proc.Id)" -ForegroundColor Green

$h = [MemApi]::OpenProcess(($PROCESS_VM_READ -bor $PROCESS_QUERY_INFO), $false, $proc.Id)
if ($h -eq [IntPtr]::Zero) {
    $err = [System.Runtime.InteropServices.Marshal]::GetLastWin32Error()
    Write-Host "OpenProcess falhou (erro $err). Hyperion bloqueia leitura externa no client retail." -ForegroundColor Red
    Write-Host "rode numa conta de teste sem Hyperion, ou use driver kernel-side." -ForegroundColor Yellow
    exit 1
}

Write-Host "handle aberto: 0x$($h.ToString('X'))" -ForegroundColor Green

$lines = New-Object System.Collections.Generic.List[string]
$lines.Add("# dump: $($proc.ProcessName) pid=$($proc.Id)")
$lines.Add("# base       size        module")

$mods = @()
try { $mods = $proc.Modules } catch { Write-Host "nao consegui enumerar modulos: $($_.Exception.Message)" -ForegroundColor Yellow }

foreach ($m in $mods) {
    $base = [uint64]$m.BaseAddress.ToInt64()
    $size = [uint64]$m.ModuleMemorySize
    $lines.Add(("0x{0:X}  0x{1:X}  {2}" -f $base, $size, $m.ModuleName))
}

# signature scan de exemplo (edite o padrao conforme o que voce procura)
$main = $mods | Where-Object { $_.ModuleName -like "$ProcessName.exe" } | Select-Object -First 1
if ($main) {
    $base = [uint64]$main.BaseAddress.ToInt64()
    $size = [int][math]::Min([int64]$main.ModuleMemorySize, 0x4000000)
    $lines.Add("")
    $lines.Add(("# scan base 0x{0:X} size 0x{1:X}" -f $base, $size))
    # exemplo: procura o primeiro byte 0x48 0x8B 0x05 (mov rax,[rip+..]) - troque pelo teu padrao
    $hit = SigScan $h $base $size "48 8B 05 ?? ?? ?? ??"
    if ($hit -ne 0) { $lines.Add(("sig hit: 0x{0:X}" -f $hit)) }
    else { $lines.Add("sig hit: nenhum") }
}

[MemApi]::CloseHandle($h) | Out-Null

$lines | Set-Content -Path $OutFile -Encoding UTF8
Write-Host "dump gravado em $OutFile ($($lines.Count) linhas)" -ForegroundColor Green
