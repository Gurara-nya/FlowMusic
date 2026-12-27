# FlowMusic portable update. Loaded from the installed application's assets.
# No downloaded script is run. Only the files in a verified package are replaced.
$ErrorActionPreference = 'Stop'
$exe = [IO.Path]::GetFullPath($env:FLOW_TARGET)
$root = [IO.Path]::GetDirectoryName($exe)
$archive = [IO.Path]::GetFullPath($env:FLOW_ARCHIVE)
$stage = [IO.Path]::GetFullPath($env:FLOW_STAGE)
if ((Split-Path $exe -Leaf) -ne 'flowmusic.exe' -or
    (Split-Path $stage -Parent) -ne (Split-Path $archive -Parent) -or
    (Split-Path (Split-Path $stage -Parent) -Leaf) -ne 'flowmusic-updates' -or
    (Split-Path $stage -Leaf) -notmatch '^apply-[a-zA-Z0-9_-]+$') { exit 2 }
$flag = Join-Path $stage 'state'
$incoming = Join-Path $stage 'unpacked'
$backup = Join-Path $stage 'previous'
$items = [Collections.Generic.List[string]]::new()
$replaced = [Collections.Generic.List[string]]::new()
$closed = $false

function Get-FlowDestination([string]$rel) {
    $target = [IO.Path]::GetFullPath((Join-Path $root $rel))
    if (!$target.StartsWith($root + '\', [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Unexpected destination'
    }
    $part = $target
    while ($part -and $part -ne $root) {
        if ((Test-Path -LiteralPath $part) -and
            ((Get-Item -LiteralPath $part -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw 'Destination is a link'
        }
        $part = [IO.Path]::GetDirectoryName($part)
    }
    return $target
}

try {
    $owner = Get-Process -Id ([int]$env:FLOW_PID)
    if ($owner.Path -ne $exe) { throw 'Mismatched application' }
    if ((Split-Path $archive -Leaf) -notmatch '^FlowMusic-(\d+\.\d+\.\d+)-(\d+)-Windows-x64\.zip$') {
        throw 'Unexpected package name'
    }
    $wanted = $Matches[1] + '+' + $Matches[2]
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $stream = [IO.File]::OpenRead($archive)
    try {
        $sha = [Security.Cryptography.SHA256]::Create()
        try { $actual = [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '') }
        finally { $sha.Dispose() }
        if ($actual -ne $env:FLOW_DIGEST) {
            throw 'Package hash mismatch'
        }
        $stream.Position = 0
        $zip = [IO.Compression.ZipArchive]::new($stream, [IO.Compression.ZipArchiveMode]::Read, $true)
        try {
            $size = 0
            foreach ($entry in $zip.Entries) {
                $name = $entry.FullName.Replace('/', '\')
                if ($name -match '(^\\|:|(^|\\)\.\.?(\\|$))') { throw 'Unsafe path' }
                if ($entry.Name.Length -eq 0) { continue }
                if ($name -notmatch '^(flowmusic\.exe|native_assets\.json|[a-z0-9_.-]+\.dll|data\\.+)$') { throw 'Unexpected file' }
                $size += $entry.Length
                if ($size -gt 1GB) { throw 'Oversize archive' }
                $next = [IO.Path]::GetFullPath((Join-Path $incoming $name))
                if (!$next.StartsWith($incoming + '\', [StringComparison]::OrdinalIgnoreCase)) {
                    throw 'Unsafe entry'
                }
                $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($next))
                [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $next, $false)
                $null = Get-FlowDestination $name
                $items.Add($name)
            }
        } finally { $zip.Dispose() }
    } finally { $stream.Dispose() }
    foreach ($essential in 'flowmusic.exe','flutter_windows.dll','data\app.so','data\flutter_assets\AssetManifest.bin') {
        if ($items -notcontains $essential) { throw 'Incomplete application' }
    }
    if ((Get-Item -LiteralPath (Join-Path $incoming 'flowmusic.exe')).VersionInfo.ProductVersion -ne $wanted) {
        throw 'Unexpected executable version'
    }
    foreach ($name in $items) {
        $dest = Get-FlowDestination $name
        if (Test-Path -LiteralPath $dest -PathType Leaf) {
            $saved = Join-Path $backup $name
            $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($saved))
            [IO.File]::Copy($dest, $saved, $false)
        }
    }
    $probe = Join-Path $root ('.flow-check-' + [guid]::NewGuid().ToString('N'))
    [IO.File]::WriteAllText($probe, '')
    [IO.File]::Delete($probe)
    [IO.File]::WriteAllText($flag, 'ready')
    if (!$owner.WaitForExit(30000)) { throw 'Application still in use' }
    $closed = $true
    foreach ($name in $items) {
        $dest = Get-FlowDestination $name
        $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dest))
        # Replace each file on its own volume. A sharing violation leaves
        # the destination untouched and excluded from the rollback list.
        $part = $dest + '.new-' + [guid]::NewGuid().ToString('N')
        try {
            [IO.File]::Copy((Join-Path $incoming $name), $part, $false)
            if ([IO.File]::Exists($dest)) {
                [IO.File]::Replace($part, $dest, ($part + '.old'))
            } else {
                [IO.File]::Move($part, $dest)
            }
            $replaced.Add($name)
        } finally {
            if ([IO.File]::Exists($part)) { [IO.File]::Delete($part) }
            if ([IO.File]::Exists($part + '.old')) { [IO.File]::Delete($part + '.old') }
        }
    }
    Start-Process -FilePath $exe -WorkingDirectory $root
    [IO.File]::WriteAllText($flag, 'complete')
} catch {
    [IO.File]::WriteAllText($flag, 'failed')
    if ($closed) {
        foreach ($name in $replaced) {
            $dest = Get-FlowDestination $name
            $saved = Join-Path $backup $name
            if (Test-Path -LiteralPath $saved -PathType Leaf) {
                [IO.File]::Copy($saved, $dest, $true)
            } else {
                [IO.File]::Delete($dest)
            }
        }
        Start-Process -FilePath $exe -WorkingDirectory $root
    }
    exit 1
}
