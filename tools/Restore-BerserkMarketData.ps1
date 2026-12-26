[CmdletBinding()]
param(
  [Parameter(Mandatory=$true)][string]$BackupFolder,
  [string]$OutputDirectory = (Join-Path $env:USERPROFILE 'BerserkMarket-Restored-Data')
)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
if(-not(Get-Command node -ErrorAction SilentlyContinue)){throw 'Не найден Node.js.'}
$folder=(Resolve-Path -LiteralPath $BackupFolder).Path
$m=Get-Content -LiteralPath (Join-Path $folder 'MANIFEST.json') -Raw | ConvertFrom-Json
if($m.format -ne 'BerserkMarketEncryptedArchiveV1' -or @($m.parts).Count -lt 1){throw 'Неверный манифест резервной копии.'}
$repoRoot=Split-Path -Parent $PSScriptRoot
$crypto=Join-Path $repoRoot 'tools\backup-crypto.js'
if(-not(Test-Path -LiteralPath $crypto -PathType Leaf)){throw "Не найден $crypto"}
$work=Join-Path $env:TEMP ('BMRestore-'+[Guid]::NewGuid().ToString('N'))
$enc=Join-Path $work 'data.enc'
$zip=Join-Path $work 'data.zip'
$created=$false
$ok=$false
New-Item -ItemType Directory -Path $work | Out-Null
try{
  $out=[IO.File]::Open($enc,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
  try{
    foreach($part in $m.parts){
      $name=[string]$part.file
      if($name -notmatch '^berserk-market-data\.enc\.part\d{3,}$'){throw "Недопустимое имя части: $name"}
      $p=Join-Path $folder $name
      if(-not(Test-Path -LiteralPath $p -PathType Leaf)){throw "Не найдена часть: $name"}
      $hash=(Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant()
      if($hash -ne ([string]$part.sha256).ToLowerInvariant()){throw "SHA-256 не совпадает: $name"}
      $input=[IO.File]::OpenRead($p)
      try{$input.CopyTo($out)}finally{$input.Dispose()}
    }
  }finally{$out.Dispose()}
  if($m.encryptedBytes -and (Get-Item $enc).Length -ne [int64]$m.encryptedBytes){throw 'Размер собранного шифротекста не совпадает с манифестом.'}

  $secure=Read-Host 'Введите отдельную фразу-пароль резервной копии' -AsSecureString
  if($secure.Length -lt 16){$secure.Dispose();throw 'Пароль должен содержать минимум 16 символов.'}
  $bstr=[Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
  try{
    $plain=[Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
    $plain | & node $crypto decrypt $enc $zip
    if($LASTEXITCODE -ne 0 -or -not(Test-Path -LiteralPath $zip -PathType Leaf)){throw 'AES-GCM не прошёл проверку. Проверьте пароль и архив.'}
  }finally{
    $plain=$null
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
    $secure.Dispose()
  }

  if(Test-Path -LiteralPath $OutputDirectory){throw "Папка уже существует; выберите новую: $OutputDirectory"}
  New-Item -ItemType Directory -Path $OutputDirectory | Out-Null
  $created=$true
  Expand-Archive -LiteralPath $zip -DestinationPath $OutputDirectory
  $innerPath=Join-Path $OutputDirectory 'BERSERK-RECOVERY-MANIFEST.json'
  $inner=Get-Content -LiteralPath $innerPath -Raw | ConvertFrom-Json
  $relative=[string]$inner.databaseRelativePath
  if([IO.Path]::IsPathRooted($relative) -or $relative -match '(^|[\\/])\.\.([\\/]|$)'){throw 'Небезопасный путь базы в манифесте.'}
  $db=Join-Path $OutputDirectory ($relative -replace '/',[IO.Path]::DirectorySeparatorChar)
  if(-not(Test-Path -LiteralPath $db -PathType Leaf)){throw "Не найдена SQLite-база: $db"}
  $dbHash=(Get-FileHash -LiteralPath $db -Algorithm SHA256).Hash.ToLowerInvariant()
  if($dbHash -ne ([string]$inner.databaseSnapshotSha256).ToLowerInvariant()){throw 'SHA-256 SQLite-базы не совпал.'}
  $ok=$true
  Write-Host "Данные расшифрованы и проверены: $OutputDirectory" -ForegroundColor Green
  Write-Host 'Это локальная копия. Скрипт не изменяет Railway или production.'
  Write-Host 'Том Matrix/Continuwuity в архив не входит.' -ForegroundColor Yellow
}finally{
  if(Test-Path -LiteralPath $enc){Remove-Item -LiteralPath $enc -Force -ErrorAction SilentlyContinue}
  if(Test-Path -LiteralPath $zip){Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue}
  if(-not $ok -and $created -and (Test-Path -LiteralPath $OutputDirectory)){Remove-Item -LiteralPath $OutputDirectory -Recurse -Force -ErrorAction SilentlyContinue}
  if(Test-Path -LiteralPath $work){Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue}
}
