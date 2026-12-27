# Berserk Market: download Railway volumes to this Windows PC.
# Read-only on Railway: this script downloads files; it does not change or restart services.
$ErrorActionPreference = "Stop"

$ProjectId = "b28dd319-b690-4e59-af4f-814d1d2354d2"
$EnvironmentId = "d752e469-f327-452e-a414-77f5df02847c"

$Volumes = @(
    @{
        Name = "berserk-market-data"
        Id = "7750e3b6-2c37-4cd2-914b-1d3bc993e4ac"
        ServiceId = "9aada62f-3a1a-4bb9-a99e-5387faef1848"
    },
    @{
        Name = "continuwuity-volume"
        Id = "030de6c8-3208-4e72-a4e2-9f8f82fcc36d"
        ServiceId = "335a4d14-1beb-4b06-b000-8efc657155b8"
    }
)

$Services = @(
    @{
        Name = "dkdkf"
        Id = "9aada62f-3a1a-4bb9-a99e-5387faef1848"
    },
    @{
        Name = "Continuwuity"
        Id = "335a4d14-1beb-4b06-b000-8efc657155b8"
    }
)

$Stamp = Get-Date -Format "yyyyMMdd-HHmmss"
$Desktop = [Environment]::GetFolderPath("Desktop")
$BackupRoot = Join-Path $Desktop "Berserk-Market-Recovery-$Stamp"
$DataRoot = Join-Path $BackupRoot "railway-volumes"
$PrivateRoot = Join-Path $BackupRoot "PRIVATE-RAILWAY-VARIABLES"

New-Item -ItemType Directory -Force -Path $DataRoot, $PrivateRoot | Out-Null

Write-Host ""
Write-Host "Berserk Market recovery download" -ForegroundColor Cyan
Write-Host "Files will be saved here: $BackupRoot"
Write-Host "Nothing will be changed on the live Railway services."
Write-Host ""

if (-not (Get-Command railway -ErrorAction SilentlyContinue)) {
    throw "Railway CLI is not installed. Install it first with: npm install -g @railway/cli"
}

# Make sure the local CLI is authenticated. The browser sign-in is only needed once.
& railway whoami --json *> $null
if ($LASTEXITCODE -ne 0) {
    Write-Host "Railway sign-in is required. Complete the browser sign-in, then run this script again." -ForegroundColor Yellow
    & railway login
    if ($LASTEXITCODE -ne 0) { throw "Railway login did not complete successfully." }
    & railway whoami --json *> $null
    if ($LASTEXITCODE -ne 0) { throw "Railway still reports that you are not signed in." }
}

foreach ($Volume in $Volumes) {
    $Destination = Join-Path $DataRoot $Volume.Name
    Write-Host ""
    Write-Host "Downloading volume: $($Volume.Name)" -ForegroundColor Cyan
    Write-Host "This may take a while for large folders."

    # Do NOT create $Destination before the download. Railway CLI treats an
    # existing local directory as a container for the remote basename; "/" has
    # no basename, so the target must not exist when downloading the volume root.
    $MaxAttempts = 4
    $DownloadSucceeded = $false

    for ($Attempt = 1; $Attempt -le $MaxAttempts; $Attempt++) {
        if (Test-Path -LiteralPath $Destination) {
            # This path is unique to this run and contains only an incomplete
            # attempt from this script, so it is safe to remove before retrying.
            Remove-Item -LiteralPath $Destination -Recurse -Force
        }

        Write-Host "Download attempt $Attempt of $MaxAttempts..."
        & railway volume --service $Volume.ServiceId --environment $EnvironmentId --project $ProjectId files --volume $Volume.Id download / $Destination --concurrency 1 --overwrite
        $DownloadExitCode = $LASTEXITCODE

        if ($DownloadExitCode -eq 0) {
            $DownloadSucceeded = $true
            break
        }

        if ($Attempt -lt $MaxAttempts) {
            $DelaySeconds = [Math]::Min(10 * $Attempt, 30)
            Write-Warning "Railway download failed (exit $DownloadExitCode). Retrying in $DelaySeconds seconds..."
            Start-Sleep -Seconds $DelaySeconds
        }
    }

    if (-not $DownloadSucceeded) {
        throw "Download failed for volume '$($Volume.Name)' after $MaxAttempts attempts. Railway was not modified."
    }

    $ManifestPath = Join-Path $Destination "SHA256-MANIFEST.csv"
    $Manifest = Get-ChildItem -LiteralPath $Destination -File -Recurse -Force |
        Where-Object { $_.FullName -ne $ManifestPath } |
        ForEach-Object {
            $Hash = Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256
            [PSCustomObject]@{
                RelativePath = $_.FullName.Substring($Destination.Length).TrimStart('\')
                Bytes = $_.Length
                SHA256 = $Hash.Hash.ToLowerInvariant()
            }
        }

    $Manifest | Export-Csv -LiteralPath $ManifestPath -NoTypeInformation -Encoding UTF8
    Write-Host "Downloaded $($Manifest.Count) files from $($Volume.Name)." -ForegroundColor Green
}

# Save service variables locally only. This folder is deliberately separate from the
# volume exports and must never be committed to a public GitHub repository.
foreach ($Service in $Services) {
    $VariablePath = Join-Path $PrivateRoot ($Service.Name + "-variables.json")
    Write-Host ""
    Write-Host "Exporting Railway variables locally for $($Service.Name)..."

    $VariableOutput = & railway variable list --service $Service.Id --environment $EnvironmentId --project $ProjectId --json 2>&1
    if ($LASTEXITCODE -eq 0) {
        $VariableOutput | Out-File -LiteralPath $VariablePath -Encoding utf8
        Write-Host "Saved variable export to PRIVATE folder." -ForegroundColor Green
    } else {
        Write-Warning "Could not export variables for $($Service.Name). The volume downloads are still saved."
    }
}

$InfoPath = Join-Path $BackupRoot "BACKUP-INFO.txt"
@"
Berserk Market Railway local export
Created: $(Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz")
Railway project: giving-embrace
Environment: production
Target directory: $BackupRoot

Downloaded volumes:
- berserk-market-data (mounted at /data in service dkdkf)
- continuwuity-volume (mounted at /var/lib/continuwuity in service Continuwuity)

SHA256-MANIFEST.csv files are stored inside each volume export.
Railway variable exports, if available, are in PRIVATE-RAILWAY-VARIABLES.
Do not upload or commit PRIVATE-RAILWAY-VARIABLES to GitHub.

Important:
- This script only downloads files. It does not stop, restart, or change either live service.
- The Berserk Market SQLite database uses WAL mode. Keep the database, its -wal and -shm files together.
- Continuwuity recommends an online RocksDB backup for a restore-ready copy. The full volume download preserves the configured backups folder if present, but a raw copy of the live RocksDB directory is not by itself proof of a consistent restorable database.
"@ | Set-Content -LiteralPath $InfoPath -Encoding UTF8

Write-Host ""
Write-Host "Download finished." -ForegroundColor Green
Write-Host "Local backup folder: $BackupRoot"
Write-Host "Keep this folder on your PC. Do not upload PRIVATE-RAILWAY-VARIABLES to GitHub."
