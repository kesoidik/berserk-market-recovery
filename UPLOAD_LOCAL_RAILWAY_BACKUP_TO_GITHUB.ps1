param([string]$BackupRootPath = '')

# Upload the downloaded Railway volumes to the recovery repository.
# Archives are encrypted locally with AES-256-GCM before being committed.
# Railway services are not contacted or modified by this script.
$ErrorActionPreference = 'Stop'

$RepoUrl = 'https://github.com/kesoidik/berserk-market-recovery.git'
$RepoName = 'kesoidik/berserk-market-recovery'
$Desktop = [Environment]::GetFolderPath('Desktop')
$Stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$DateTag = Get-Date -Format 'yyyyMMdd-HHmmss'

# Find the newest complete download made by the previous script.
if (-not $BackupRootPath) {
    $Candidates = Get-ChildItem -LiteralPath $Desktop -Directory -Filter 'Berserk-Market-Recovery-*' -ErrorAction Stop |
        Where-Object {
            (Test-Path -LiteralPath (Join-Path $_.FullName 'railway-volumes/berserk-market-data/SHA256-MANIFEST.csv')) -and
            (Test-Path -LiteralPath (Join-Path $_.FullName 'railway-volumes/continuwuity-volume/SHA256-MANIFEST.csv'))
        } |
        Sort-Object LastWriteTime -Descending
    if (-not $Candidates) {
        throw '?? ??????? ?????? ????? Berserk-Market-Recovery ?? ??????? ?????.'
    }
    $BackupRootPath = $Candidates[0].FullName
}

$BackupRoot = (Resolve-Path -LiteralPath $BackupRootPath).Path
$VolumesRoot = Join-Path $BackupRoot 'railway-volumes'
$PrivateRoot = Join-Path $BackupRoot 'PRIVATE-RAILWAY-VARIABLES'
$KeyPath = Join-Path $PrivateRoot 'railway-backup-aes256.key'
$ArchivesRoot = Join-Path $BackupRoot 'encrypted-for-github'
$PartsRoot = Join-Path $ArchivesRoot $DateTag
$ChunkBytes = 80MB

Write-Host ''
Write-Host 'Berserk Market: prepare encrypted backup for GitHub' -ForegroundColor Cyan
Write-Host "Source: $BackupRoot"
Write-Host 'The live Railway services will not be contacted or changed.'
Write-Host ''

foreach ($tool in @('git', 'node', 'tar.exe')) {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
        throw "?? ??????? ????????? '$tool'. ???????? ?? ? ??????? ?????? ????????."
    }
}

# Verify every downloaded file against the SHA-256 manifest made by the download script.
$VolumeNames = @('berserk-market-data', 'continuwuity-volume')
$VerifiedStats = @{}
foreach ($VolumeName in $VolumeNames) {
    $VolumePath = Join-Path $VolumesRoot $VolumeName
    $ManifestPath = Join-Path $VolumePath 'SHA256-MANIFEST.csv'
    if (-not (Test-Path -LiteralPath $ManifestPath)) {
        throw "??? ????????? SHA256 ??? $VolumeName. ??????? ???????? ?????? ???."
    }

    $Rows = @(Import-Csv -LiteralPath $ManifestPath)
    if ($Rows.Count -eq 0) {
        throw "???????? $VolumeName ??????."
    }

    $ManifestPaths = @{}
    [long]$TotalBytes = 0
    foreach ($Row in $Rows) {
        $Relative = [string]$Row.RelativePath
        if ([string]::IsNullOrWhiteSpace($Relative)) {
            throw "? ????????? $VolumeName ????????? ?????? ????."
        }
        $ManifestPaths[$Relative.Replace('/', '\\')] = $true
        $FilePath = Join-Path $VolumePath $Relative
        if (-not (Test-Path -LiteralPath $FilePath -PathType Leaf)) {
            throw "???? ??????????? ????? ??????????: $FilePath"
        }
        $Item = Get-Item -LiteralPath $FilePath
        if ([long]$Item.Length -ne [long]$Row.Bytes) {
            throw "?????? ????? ?? ????????? ? ??????????: $FilePath"
        }
        $ActualHash = (Get-FileHash -LiteralPath $FilePath -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($ActualHash -ne ([string]$Row.SHA256).ToLowerInvariant()) {
            throw "SHA-256 ?? ?????????: $FilePath"
        }
        $TotalBytes += [long]$Item.Length
    }

    $ActualFiles = @(Get-ChildItem -LiteralPath $VolumePath -File -Recurse -Force |
        Where-Object { $_.FullName -ne $ManifestPath })
    if ($ActualFiles.Count -ne $Rows.Count) {
        throw "?????????? ?????? $VolumeName ?? ????????? ? ??????????: ???????? $($Rows.Count), ?????? $($ActualFiles.Count)."
    }
    $VerifiedStats[$VolumeName] = [PSCustomObject]@{ Files = $Rows.Count; Bytes = $TotalBytes }
    Write-Host "?????????: $VolumeName ? $($Rows.Count) ??????, $TotalBytes ????." -ForegroundColor Green
}

# Generate one random 256-bit key, kept only in the local PRIVATE folder.
New-Item -ItemType Directory -Force -Path $PrivateRoot, $ArchivesRoot, $PartsRoot | Out-Null
if (-not (Test-Path -LiteralPath $KeyPath)) {
    $KeyGenerator = "require('fs').writeFileSync(process.argv[1],require('crypto').randomBytes(32).toString('base64')+'\n',{flag:'wx'})"
    & node -e $KeyGenerator $KeyPath
    if ($LASTEXITCODE -ne 0) { throw '?? ??????? ??????? ????????? ???? ??????????.' }
}
$KeyBytes = [Convert]::FromBase64String((Get-Content -LiteralPath $KeyPath -Raw).Trim())
if ($KeyBytes.Length -ne 32) { throw '????????? ???? ?????????? ?????????: ????????? 32 ?????.' }

# Node.js built-in crypto is used so no third-party package is required.
$EncryptScriptPath = Join-Path $env:TEMP 'bm-encrypt-railway-archive.cjs'
$EncryptScript = @'
const fs = require('node:fs');
const crypto = require('node:crypto');
const { Transform } = require('node:stream');
const { pipeline } = require('node:stream/promises');

async function main() {
  const [inputPath, outputPath, keyPath] = process.argv.slice(2);
  if (!inputPath || !outputPath || !keyPath) throw new Error('Usage: encrypt input output key');
  const key = Buffer.from(fs.readFileSync(keyPath, 'utf8').trim(), 'base64');
  if (key.length !== 32) throw new Error('AES-256 key must be 32 bytes');
  const iv = crypto.randomBytes(12);
  const cipher = crypto.createCipheriv('aes-256-gcm', key, iv);
  fs.writeFileSync(outputPath, Buffer.concat([Buffer.from('BMRECV1'), iv]));
  const transform = new Transform({
    transform(chunk, encoding, callback) {
      try { callback(null, cipher.update(chunk)); } catch (error) { callback(error); }
    },
    flush(callback) {
      try { callback(null, cipher.final()); } catch (error) { callback(error); }
    }
  });
  await pipeline(fs.createReadStream(inputPath), transform, fs.createWriteStream(outputPath, { flags: 'a' }));
  fs.appendFileSync(outputPath, cipher.getAuthTag());
}
main().catch(error => { console.error(error.message); process.exit(1); });
'@
$Utf8NoBom = New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $false`r`n[System.IO.File]::WriteAllText($EncryptScriptPath, $EncryptScript, $Utf8NoBom)

$ArchiveInfo = @()
foreach ($VolumeName in $VolumeNames) {
    $VolumePath = Join-Path $VolumesRoot $VolumeName
    $ArchivePath = Join-Path $ArchivesRoot ($VolumeName + '.tar.gz')
    $EncryptedPath = Join-Path $ArchivesRoot ($VolumeName + '.tar.gz.enc')
    $VolumePartsPath = Join-Path $PartsRoot $VolumeName
    New-Item -ItemType Directory -Force -Path $VolumePartsPath | Out-Null

    Write-Host ''
    Write-Host "?????????? $VolumeName..." -ForegroundColor Cyan
    & tar.exe -czf $ArchivePath -C $VolumePath .
    if ($LASTEXITCODE -ne 0) { throw "?? ??????? ????????? $VolumeName ? ??????? tar." }

    Write-Host "?????? $VolumeName (AES-256-GCM)..."
    & node $EncryptScriptPath $ArchivePath $EncryptedPath $KeyPath
    if ($LASTEXITCODE -ne 0) { throw "?? ??????? ??????????? ????? $VolumeName." }

    $ArchiveHash = (Get-FileHash -LiteralPath $ArchivePath -Algorithm SHA256).Hash.ToLowerInvariant()
    $EncryptedHash = (Get-FileHash -LiteralPath $EncryptedPath -Algorithm SHA256).Hash.ToLowerInvariant()
    $EncryptedSize = (Get-Item -LiteralPath $EncryptedPath).Length

    $InputStream = [System.IO.File]::OpenRead($EncryptedPath)
    $PartIndex = 0
    try {
        $Buffer = New-Object byte[] (8MB)
        while ($InputStream.Position -lt $InputStream.Length) {
            $PartIndex++
            $PartName = '{0}.part-{1:D3}.bin' -f $VolumeName, $PartIndex
            $PartPath = Join-Path $VolumePartsPath $PartName
            $OutputStream = [System.IO.File]::Open($PartPath, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
            try {
                [long]$Remaining = $ChunkBytes
                while ($Remaining -gt 0) {
                    $ReadLimit = [int][Math]::Min([long]$Buffer.Length, $Remaining)
                    $ReadCount = $InputStream.Read($Buffer, 0, $ReadLimit)
                    if ($ReadCount -le 0) { break }
                    $OutputStream.Write($Buffer, 0, $ReadCount)
                    $Remaining -= $ReadCount
                }
            } finally {
                $OutputStream.Dispose()
            }
        }
    } finally {
        $InputStream.Dispose()
    }

    $PartRows = @(Get-ChildItem -LiteralPath $VolumePartsPath -File | Sort-Object Name | ForEach-Object {
        $Hash = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
        [PSCustomObject]@{ Name = $_.Name; Bytes = $_.Length; SHA256 = $Hash }
    })
    if ($PartRows.Count -eq 0) { throw "?? ??????? ????? ?????? $VolumeName." }

    $ArchiveInfo += [PSCustomObject]@{
        Name = $VolumeName
        Files = $VerifiedStats[$VolumeName].Files
        SourceBytes = $VerifiedStats[$VolumeName].Bytes
        TarBytes = (Get-Item -LiteralPath $ArchivePath).Length
        TarSHA256 = $ArchiveHash
        EncryptedBytes = $EncryptedSize
        EncryptedSHA256 = $EncryptedHash
        PartCount = $PartRows.Count
        Parts = $PartRows
    }
    Write-Host "$VolumeName ?????????? ? ???????? ?? $($PartRows.Count) ??????." -ForegroundColor Green
}

# The encryption key and variable exports are intentionally never copied into this clone.
$Workspace = Join-Path $env:TEMP ("Berserk-Market-GitUpload-" + $Stamp)
if (Test-Path -LiteralPath $Workspace) { Remove-Item -LiteralPath $Workspace -Recurse -Force }
Write-Host ''
Write-Host '???????? ????????????????? ???????????...'
& git clone --depth 1 --branch main $RepoUrl $Workspace
if ($LASTEXITCODE -ne 0) { throw '?? ??????? ??????????? GitHub. ??????? ?????? Git ? Windows ? ??????? ??????.' }

& git -C $Workspace config user.name 'Berserk Market Recovery'
& git -C $Workspace config user.email 'berserk-market@localhost'
$TargetRelative = "recovery-data/encrypted-railway-$DateTag"
$TargetPath = Join-Path $Workspace $TargetRelative
New-Item -ItemType Directory -Force -Path $TargetPath | Out-Null
$TargetPartsPath = Join-Path $TargetPath 'parts'
New-Item -ItemType Directory -Force -Path $TargetPartsPath | Out-Null
Copy-Item -Path (Join-Path $PartsRoot '*') -Destination $TargetPartsPath -Recurse -Force

$Lines = New-Object System.Collections.Generic.List[string]
$Lines.Add('Berserk Market encrypted Railway volume export')
$Lines.Add("Created: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz')")
$Lines.Add("Source local folder: $BackupRoot")
$Lines.Add('Encryption: AES-256-GCM, random 12-byte IV per volume archive')
$Lines.Add('Encrypted file format: ASCII BMRECV1 + 12-byte IV + ciphertext + 16-byte GCM authentication tag')
$Lines.Add('Compression: tar.gz before encryption')
$Lines.Add('Chunk size: 80 MiB (each Git file remains below GitHub 100 MB limit)')
$Lines.Add('Private key file, kept only on the local PC: PRIVATE-RAILWAY-VARIABLES/railway-backup-aes256.key')
$Lines.Add('Railway variables were NOT copied to GitHub.')
$Lines.Add('To restore the archives, all parts for a volume must be concatenated in numeric order, then decrypted with the private key, then extracted as tar.gz.')
$Lines.Add('')
foreach ($Info in $ArchiveInfo) {
    $Lines.Add("VOLUME: $($Info.Name)")
    $Lines.Add("Files in source: $($Info.Files)")
    $Lines.Add("Source bytes: $($Info.SourceBytes)")
    $Lines.Add("Compressed archive bytes: $($Info.TarBytes)")
    $Lines.Add("Compressed archive SHA256: $($Info.TarSHA256)")
    $Lines.Add("Encrypted bytes: $($Info.EncryptedBytes)")
    $Lines.Add("Encrypted SHA256: $($Info.EncryptedSHA256)")
    $Lines.Add("Parts: $($Info.PartCount)")
    foreach ($Part in $Info.Parts) {
        $Lines.Add("  $($Part.Name) | $($Part.Bytes) bytes | SHA256 $($Part.SHA256)")
    }
    $Lines.Add('')
}
$Lines | Set-Content -LiteralPath (Join-Path $TargetPath 'TRANSFER-MANIFEST.txt') -Encoding UTF8

$HowTo = @'
?????: ?????? ? ???? ????? ???????????. ??? ?????????? ????? ???????????? ?? ??????.

???? ???????? ?????? ?? ???????? ??????????:
Berserk-Market-Recovery-<????>/PRIVATE-RAILWAY-VARIABLES/railway-backup-aes256.key

?? ?????????? ???? ???? ? GitHub ? ?? ???????? ????????? ????? PRIVATE-RAILWAY-VARIABLES.
??? ?????????????? ????? ??????? ??? ????? ??????? ????, ??????? ?? ? ??????? part-001, part-002, ...,
???????????? AES-256-GCM ? ??????????? ?????????? tar.gz.
????? Railway-?????????? ????? ???????? ?????? ????????.
'@
Set-Content -LiteralPath (Join-Path $TargetPath 'HOW-TO-RESTORE.txt') -Value $HowTo -Encoding UTF8

Write-Host '???????? ????????????? ?????? ? Git...'
& git -C $Workspace add -f -- $TargetRelative
if ($LASTEXITCODE -ne 0) { throw 'git add ?????????? ? ???????.' }
& git -C $Workspace commit -m "Add encrypted Railway volume backups $DateTag"
if ($LASTEXITCODE -ne 0) { throw 'git commit ?????????? ? ???????.' }

Write-Host '????????? ????? ? berserk-market-recovery...'
& git -C $Workspace push origin HEAD:main
if ($LASTEXITCODE -ne 0) {
    throw "?? ??????? ????????? commit ? GitHub. ????????? ????? ? ???? ?????????. ??????? ????? ??? ???????: $Workspace"
}

Write-Host ''
Write-Host '???????: ????????????? ????????? ????? ?????????? ? GitHub.' -ForegroundColor Green
Write-Host "GitHub path: $TargetRelative"
Write-Host "Local key: $KeyPath"
Write-Host '????? PRIVATE-RAILWAY-VARIABLES ????? ????????? ???????? ? ?? ????????? ? GitHub.'
Write-Host "Local encrypted archives: $ArchivesRoot"

# Keep the encrypted local archives and key. Remove only the temporary Git clone.
Remove-Item -LiteralPath $Workspace -Recurse -Force
