# siem_hub key server (PowerShell - zero install, sem Node/Python)
# Roda:   powershell -ExecutionPolicy Bypass -File server.ps1
# Token admin: defina a env ADMIN_TOKEN ou edite $adminToken abaixo.

$ErrorActionPreference = "Stop"
$port = 3000
$adminToken = if ($env:ADMIN_TOKEN) { $env:ADMIN_TOKEN } else { "changeme" }
$storePath = Join-Path $PSScriptRoot "store.json"

function ConvertTo-Hashtable($obj) {
    if ($null -eq $obj) { return $null }
    if ($obj -is [System.Management.Automation.PSCustomObject]) {
        $h = @{}
        foreach ($p in $obj.PSObject.Properties) { $h[$p.Name] = ConvertTo-Hashtable $p.Value }
        return $h
    }
    if ($obj -is [System.Collections.IEnumerable] -and -not ($obj -is [string])) {
        $arr = @()
        foreach ($item in $obj) { $arr += ,(ConvertTo-Hashtable $item) }
        return $arr
    }
    return $obj
}

function Load-Db {
    if (Test-Path $storePath) {
        try {
            $raw = Get-Content $storePath -Raw -Encoding UTF8
            if ($raw -and $raw.Trim().Length -gt 0) {
                $h = ConvertTo-Hashtable ($raw | ConvertFrom-Json)
                if (-not $h.ContainsKey("keys")) { $h["keys"] = @{} }
                return $h
            }
        } catch {}
    }
    return @{ keys = @{} }
}

function Save-Db($db) {
    ($db | ConvertTo-Json -Depth 10) | Set-Content $storePath -Encoding UTF8
}

function New-Key {
    $bytes = [byte[]]::new(8)
    [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
    return (($bytes | ForEach-Object { $_.ToString("X2") }) -join "")
}

function Validate-Key($db, $key, $hwid) {
    if ([string]::IsNullOrEmpty($key)) { return @{ valid = $false; reason = "sem key" } }
    $k = $key.ToUpper()
    if (-not $db.keys.ContainsKey($k)) { return @{ valid = $false; reason = "key invalida" } }
    $rec = $db.keys[$k]
    $exp = [int64]$rec.expires
    if ($exp -gt 0 -and ([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() -gt $exp)) {
        return @{ valid = $false; reason = "expirada" }
    }
    if (-not [string]::IsNullOrEmpty($hwid)) {
        if (-not [string]::IsNullOrEmpty($rec.hwid) -and $rec.hwid -ne $hwid) {
            return @{ valid = $false; reason = "hwid diferente" }
        }
        if ([string]::IsNullOrEmpty($rec.hwid)) { $rec.hwid = $hwid }
    }
    return @{ valid = $true; expires = $exp }
}

function Send-Response($stream, $status, $body) {
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($body)
    $header = "HTTP/1.1 $status`r`nContent-Type: application/json`r`nContent-Length: $($bytes.Length)`r`nConnection: close`r`n`r`n"
    $hb = [System.Text.Encoding]::ASCII.GetBytes($header)
    $stream.Write($hb, 0, $hb.Length)
    $stream.Write($bytes, 0, $bytes.Length)
    $stream.Flush()
}

$listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, $port)
$listener.Start()
Write-Host "siem key server on http://127.0.0.1:$port  (admin token: $adminToken)"

while ($true) {
    $client = $listener.AcceptTcpClient()
    $stream = $null
    try {
        $stream = $client.GetStream()
        $reader = New-Object System.IO.StreamReader($stream, [System.Text.Encoding]::ASCII, $false, 1024, $true)

        $requestLine = $reader.ReadLine()
        if ([string]::IsNullOrEmpty($requestLine)) { $client.Close(); continue }

        $headers = @{}
        while ($true) {
            $line = $reader.ReadLine()
            if ([string]::IsNullOrEmpty($line)) { break }
            $idx = $line.IndexOf(":")
            if ($idx -gt 0) { $headers[$line.Substring(0, $idx).Trim().ToLower()] = $line.Substring($idx + 1).Trim() }
        }

        $sp = $requestLine.Split(' ')
        $method = $sp[0]
        $target = $sp[1]

        $body = ""
        if ($headers.ContainsKey("content-length")) {
            $len = [int]$headers["content-length"]
            if ($len -gt 0) {
                $buf = New-Object char[] $len
                $read = 0
                while ($read -lt $len) {
                    $n = $reader.Read($buf, $read, $len - $read)
                    if ($n -le 0) { break }
                    $read += $n
                }
                $body = -join $buf[0..([math]::Max(0, $read - 1))]
            }
        }

        $qp = $target.Split('?', 2)
        $path = $qp[0]
        $q = @{}
        if ($qp.Count -gt 1) {
            foreach ($kv in $qp[1].Split('&')) {
                $p = $kv.Split('=', 2)
                if ($p.Count -eq 2) { $q[[uri]::UnescapeDataString($p[0])] = [uri]::UnescapeDataString($p[1]) }
            }
        }

        $db = Load-Db
        $status = "200 OK"
        $resp = $null

        switch ($path) {
            "/api/validate" {
                $key = $q["key"]; $hwid = $q["hwid"]
                if ($method -eq "POST" -and $body.Trim().Length -gt 0) {
                    $j = $body | ConvertFrom-Json
                    if ($j.key) { $key = $j.key }
                    if ($j.hwid) { $hwid = $j.hwid }
                }
                $resp = Validate-Key $db $key $hwid
                Save-Db $db
            }
            "/api/admin/genkey" {
                if ($method -ne "POST") { $status = "405 Method Not Allowed"; $resp = @{ error = "use POST" } }
                else {
                    $j = $body | ConvertFrom-Json
                    if ($j.token -ne $adminToken) { $status = "403 Forbidden"; $resp = @{ error = "forbidden" } }
                    else {
                        $k = New-Key
                        $hours = if ($j.duration_hours) { [double]$j.duration_hours } else { 720 }
                        $exp = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() + [int64]($hours * 3600 * 1000)
                        $db.keys[$k] = @{ hwid = $null; created = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds(); expires = $exp }
                        Save-Db $db
                        $resp = @{ key = $k; expires = $exp }
                    }
                }
            }
            "/api/admin/revoke" {
                if ($method -ne "POST") { $status = "405 Method Not Allowed"; $resp = @{ error = "use POST" } }
                else {
                    $j = $body | ConvertFrom-Json
                    if ($j.token -ne $adminToken) { $status = "403 Forbidden"; $resp = @{ error = "forbidden" } }
                    elseif (-not $db.keys.ContainsKey($j.key.ToUpper())) { $status = "404 Not Found"; $resp = @{ error = "nao existe" } }
                    else { $db.keys.Remove($j.key.ToUpper()); Save-Db $db; $resp = @{ ok = $true } }
                }
            }
            "/" { $resp = @{ ok = $true; service = "siem key server"; port = $port } }
            default { $status = "404 Not Found"; $resp = @{ error = "not found" } }
        }

        $json = $resp | ConvertTo-Json -Compress -Depth 10
        Send-Response $stream $status $json
    } catch {
        try { Send-Response $stream "500 Error" (@{ error = "$($_.Exception.Message)" } | ConvertTo-Json -Compress) } catch {}
    } finally {
        try { $client.Close() } catch {}
    }
}
