# tools/archive.ps1 - write release archives and verify them against the folder they came from. Dot-sourced by
# build.ps1. Pure .NET, so the same code runs on Windows PowerShell 5.1 and pwsh 7 on Windows or Linux.
#
#   Write-VerifiedZip   -SourceDir <dir> -OutPath <x.zip> -Root <name>
#   Write-VerifiedTarGz -SourceDir <dir> -OutPath <x.tar.gz> -Root <name> -Executable @("<rel path>", ...)
#
# Every entry sits under one top folder (<Root>/...) so unpacking never sprays files into the current directory.
# Verification reads the archive back and compares it with the source: every file present, the same size, nothing
# extra, executables 0755 in the tar. Why (bridge-to-friendship): Compress-Archive silently skips locked files and
# PowerShell 5.1 writes `\` into zip entry names; Windows tar.exe can't record an execute bit, so a Linux build packed
# on Windows wouldn't start. The ustar writer is inkwood's tar_pack.ps1.

$ArchiveAscii = [System.Text.Encoding]::ASCII

function Get-ArchiveFiles([string]$SourceDir) {
    $full = (Resolve-Path -LiteralPath $SourceDir).Path.TrimEnd('\', '/')
    $out = @()
    foreach ($f in Get-ChildItem -LiteralPath $full -Recurse -File -Force) {
        $out += [PSCustomObject]@{ Full = $f.FullName; Rel = $f.FullName.Substring($full.Length).TrimStart('\', '/').Replace('\', '/'); Size = $f.Length; Time = $f.LastWriteTimeUtc }
    }
    return $out
}

function Assert-ArchiveMatches([object[]]$Files, [hashtable]$Entries, [string]$Root, [string]$OutPath, [string[]]$Executable = @()) {
    $problems = @()
    foreach ($f in $Files) {
        $name = "$Root/$($f.Rel)"
        if (-not $Entries.ContainsKey($name)) { $problems += "MISSING $name"; continue }
        if ($Entries[$name].Size -ne $f.Size) { $problems += "TRUNCATED $name ($($Entries[$name].Size) of $($f.Size) bytes)" }
        if ($Entries[$name].ContainsKey("Mode")) {
            $want = if ($Executable -contains $f.Rel) { "0000755" } else { "0000644" }
            if ($Entries[$name].Mode -ne $want) { $problems += "MODE $name is $($Entries[$name].Mode), want $want" }
        }
    }
    $expected = @{}; foreach ($f in $Files) { $expected["$Root/$($f.Rel)"] = $true }
    foreach ($k in $Entries.Keys) { if (-not $expected.ContainsKey($k)) { $problems += "UNWANTED $k" } }
    if ($problems.Count -gt 0) { throw "Archive $OutPath does not match its source:`n  " + ($problems -join "`n  ") }
}

# --- zip -----------------------------------------------------------------------------------------------------

function Write-VerifiedZip([string]$SourceDir, [string]$OutPath, [string]$Root) {
    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    $files = @(Get-ArchiveFiles $SourceDir)
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        if (Test-Path -LiteralPath $OutPath) { Remove-Item -LiteralPath $OutPath -Force }
        $zip = [IO.Compression.ZipFile]::Open($OutPath, [IO.Compression.ZipArchiveMode]::Create)
        try {
            # Entry by entry with `/` separators: PS 5.1's CreateFromDirectory writes `\`, which other unzippers misread.
            foreach ($f in $files) {
                [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $f.Full, "$Root/$($f.Rel)", [IO.Compression.CompressionLevel]::Optimal)
            }
        } finally { $zip.Dispose() }
        $entries = @{}
        $read = [IO.Compression.ZipFile]::OpenRead($OutPath)
        try { foreach ($e in $read.Entries) { if ($e.Name -ne "") { $entries[$e.FullName] = @{ Size = $e.Length } } } } finally { $read.Dispose() }
        try { Assert-ArchiveMatches $files $entries $Root $OutPath; return } catch {
            if ($attempt -eq 3) { throw }
            Write-Host "  zip check failed (attempt $attempt): $($_.Exception.Message) -- retrying" -ForegroundColor Yellow
            Start-Sleep -Seconds 1
        }
    }
}

# --- tar.gz (ustar, from inkwood) ----------------------------------------------------------------------------

function Set-TarField([byte[]]$Header, [int]$Offset, [int]$Length, [string]$Text) {
    $bytes = $ArchiveAscii.GetBytes($Text)
    if ($bytes.Length -gt $Length) { throw "tar header field overflow at $Offset`: '$Text'" }
    [Array]::Copy($bytes, 0, $Header, $Offset, $bytes.Length)
}

function Format-TarOctal([long]$Value, [int]$Digits) { return ([Convert]::ToString($Value, 8)).PadLeft($Digits, '0') }

function New-TarHeader([string]$Name, [long]$Size, [string]$Mode, [long]$MTime) {
    $prefix = ""; $base = $Name
    if ($Name.Length -gt 100) {
        $base = $null
        for ($i = $Name.IndexOf('/'); $i -ge 0; $i = $Name.IndexOf('/', $i + 1)) {
            if ($i -le 155 -and ($Name.Length - $i - 1) -le 100) { $prefix = $Name.Substring(0, $i); $base = $Name.Substring($i + 1); break }
        }
        if ($null -eq $base) { throw "path too long for a ustar header: $Name" }
    }
    $h = New-Object byte[] 512
    Set-TarField $h 0 100 $base
    Set-TarField $h 100 8 ($Mode + "`0")
    Set-TarField $h 108 8 "0000000`0"
    Set-TarField $h 116 8 "0000000`0"
    Set-TarField $h 124 12 ((Format-TarOctal $Size 11) + "`0")
    Set-TarField $h 136 12 ((Format-TarOctal $MTime 11) + "`0")
    Set-TarField $h 148 8 "        "          # checksum: spaces while summing
    Set-TarField $h 156 1 "0"                 # a regular file
    Set-TarField $h 257 6 "ustar`0"
    Set-TarField $h 263 2 "00"
    Set-TarField $h 329 8 "0000000`0"
    Set-TarField $h 337 8 "0000000`0"
    Set-TarField $h 345 155 $prefix
    $sum = 0; foreach ($b in $h) { $sum += $b }
    Set-TarField $h 148 8 ((Format-TarOctal $sum 6) + "`0 ")
    return $h
}

function Read-TarBlock($Stream, [byte[]]$Buffer) {
    $got = 0
    while ($got -lt $Buffer.Length) { $n = $Stream.Read($Buffer, $got, $Buffer.Length - $got); if ($n -le 0) { break }; $got += $n }
    return $got
}

function Read-TarEntries([string]$TarGzPath) {
    $entries = @{}
    $file = New-Object IO.FileStream($TarGzPath, [IO.FileMode]::Open, [IO.FileAccess]::Read)
    $gz = New-Object IO.Compression.GZipStream($file, [IO.Compression.CompressionMode]::Decompress)
    try {
        $header = New-Object byte[] 512
        $skipBuffer = New-Object byte[] 65536
        while ($true) {
            $got = Read-TarBlock $gz $header
            if ($got -eq 0) { break }
            if ($got -lt 512) { throw "truncated tar header in $TarGzPath" }
            $zero = $true; foreach ($b in $header) { if ($b -ne 0) { $zero = $false; break } }
            if ($zero) { break }
            $name = $ArchiveAscii.GetString($header, 0, 100).TrimEnd([char]0)
            $prefix = $ArchiveAscii.GetString($header, 345, 155).TrimEnd([char]0)
            if ($prefix -ne "") { $name = "$prefix/$name" }
            $size = [Convert]::ToInt64($ArchiveAscii.GetString($header, 124, 11).Trim([char]0, ' '), 8)
            $mode = $ArchiveAscii.GetString($header, 100, 7)
            $type = [char]$header[156]
            if ($type -eq '0' -or $type -eq [char]0) { $entries[$name] = @{ Size = $size; Mode = $mode } }
            $skip = $size + ((512 - ($size % 512)) % 512)
            while ($skip -gt 0) {
                $n = $gz.Read($skipBuffer, 0, [int][Math]::Min($skipBuffer.Length, $skip))
                if ($n -le 0) { throw "truncated tar entry '$name' in $TarGzPath" }
                $skip -= $n
            }
        }
    } finally { $gz.Dispose(); $file.Dispose() }
    return $entries
}

function Write-VerifiedTarGz([string]$SourceDir, [string]$OutPath, [string]$Root, [string[]]$Executable = @()) {
    $files = @(Get-ArchiveFiles $SourceDir)
    $file = New-Object IO.FileStream($OutPath, [IO.FileMode]::Create, [IO.FileAccess]::Write)
    $gz = New-Object IO.Compression.GZipStream($file, [IO.Compression.CompressionMode]::Compress)
    try {
        foreach ($f in $files) {
            $mode = if ($Executable -contains $f.Rel) { "0000755" } else { "0000644" }
            $mtime = [long]([DateTimeOffset]$f.Time).ToUnixTimeSeconds()
            $header = New-TarHeader "$Root/$($f.Rel)" $f.Size $mode $mtime
            $gz.Write($header, 0, 512)
            $in = [IO.File]::OpenRead($f.Full)
            try { $in.CopyTo($gz) } finally { $in.Dispose() }
            $pad = (512 - ($f.Size % 512)) % 512
            if ($pad -gt 0) { $gz.Write((New-Object byte[] $pad), 0, $pad) }
        }
        $gz.Write((New-Object byte[] 1024), 0, 1024)
    } finally { $gz.Dispose(); $file.Dispose() }
    Assert-ArchiveMatches $files (Read-TarEntries $OutPath) $Root $OutPath $Executable
}
