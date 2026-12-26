[CmdletBinding()]
param(
  [string]$ProjectId = 'b28dd319-b690-4e59-af4f-814d1d2354d2',
  [string]$EnvironmentId = 'd752e469-f327-452e-a414-77f5df02847c',
  [string]$ServiceId = '9aada62f-3a1a-4bb9-a99e-5387faef1848',
  [string]$VolumeId = '7750e3b6-2c37-4cd2-914b-1d3bc993e4ac',
  [string]$SshHost = 'dkdkf-production-3190a98f.up.railway.app'
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Check-Command([string]$Name) {
  if (-not (Get-Command $Name -ErrorAction SilentlyContinue)) { throw "Не найдена команда: $Name" }
}
function Run([string]$Name, [string[]]$CliArgs, [string]$Task) {
  Write-Host "`n== $Task ==" -ForegroundColor Cyan
  & $Name @CliArgs
  if ($LASTEXITCODE -ne 0) { throw "${Task}: код $LASTEXITCODE" }
}

@('railway','node','git','scp') | ForEach-Object { Check-Command $_ }
$root = Split-Path -Parent $PSScriptRoot
$crypto = Join-Path $root 'tools\backup-crypto.js'
if (-not (Test-Path -LiteralPath $crypto -PathType Leaf)) { throw "Нет $crypto" }
if ((Read-Host 'Подтвердите read-only экспорт production-тома: введите BACKUP') -cne 'BACKUP') { Write-Host 'Отменено.'; exit 0 }

$stamp = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssZ')
$work = Join-Path $env:TEMP ("BMRecovery-" + [Guid]::NewGuid().ToString('N'))
$volumeDir = Join-Path $work 'volume'
$zip = Join-Path $work 'data.zip'
$enc = Join-Path $work 'data.enc'
$snapshotLocal = Join-Path $work 'sqlite-snapshot.sqlite'
$repo = Join-Path $work 'repo'
$remoteSnapshot = $null
$success = $false
New-Item -ItemType Directory -Path $work -Force | Out-Null

try {
  # SQLite VACUUM INTO creates a consistent point-in-time DB copy without stopping the app.
  $js = @'
const fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto');
const {DatabaseSync}=require('node:sqlite');
try {
 const root='/data',dir=path.resolve(process.env.BM_DATA_DIR||root);
 if(dir!==root&&!dir.startsWith(root+'/'))throw Error('BM_DATA_DIR is outside /data');
 const dbPath=path.join(dir,'berserk-market.sqlite');
 if(!fs.existsSync(dbPath))throw Error('SQLite not found: '+dbPath);
 const out='/tmp/bm-recovery-'+Date.now()+'-'+crypto.randomBytes(8).toString('hex')+'.sqlite';
 const db=new DatabaseSync(dbPath,{readOnly:true});
 try{db.exec('PRAGMA busy_timeout=15000');db.exec("VACUUM INTO '"+out+"'");}finally{db.close();}
 const check=new DatabaseSync(out,{readOnly:true});let result;
 try{const rows=check.prepare('PRAGMA integrity_check').all();result=rows.length===1?Object.values(rows[0])[0]:'bad-result';}finally{check.close();}
 if(result!=='ok')throw Error('integrity_check='+result);
 process.stdout.write('BMJSON='+JSON.stringify({out,relative:path.relative(root,dbPath),bytes:fs.statSync(out).size,integrity:result})+'\n');
}catch(e){console.error('BMERROR='+e.message);process.exitCode=1;}
'@
  $b64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($js))
  $eval = "eval(Buffer.from('$b64','base64').toString('utf8'))"
  $ssh = @('ssh','--project',$ProjectId,'--service',$ServiceId,'--environment',$EnvironmentId,'--','node','-e',$eval)
  $remote = & railway @ssh 2>&1
  if ($LASTEXITCODE -ne 0) { throw "Railway SSH / SQLite snapshot failed: $($remote -join ' ')" }
  $line = @($remote | ForEach-Object { [string]$_ } | Where-Object { $_ -match '^BMJSON=' } | Select-Object -Last 1)
  if ($line.Count -ne 1) { throw "No SQLite snapshot metadata: $($remote -join ' ')" }
  $info = ($line[0] -replace '^BMJSON=','') | ConvertFrom-Json
  if ($info.integrity -ne 'ok' -or [int64]$info.bytes -le 0 -or [string]$info.relative -match '(^|/)\.\.(?:/|$)') { throw 'SQLite snapshot metadata failed validation.' }
  $remoteSnapshot = [string]$info.out
  Run 'scp' @("${SshHost}@ssh.railway.com:$remoteSnapshot",$snapshotLocal) 'Скачать проверенный SQLite-снимок'

  New-Item -ItemType Directory -Path $volumeDir -Force | Out-Null
  $dl = @('volume','files','--volume',$VolumeId,'download','/',$volumeDir,'--project',$ProjectId,'--service',$ServiceId,'--environment',$EnvironmentId,'--overwrite','--concurrency','4')
  Run 'railway' $dl 'Скачать остальные файлы production-тома /data'

  $relative = ([string]$info.relative).Replace('/',[IO.Path]::DirectorySeparatorChar)
  $dbFile = Join-Path $volumeDir $relative
  New-Item -ItemType Directory -Path (Split-Path -Parent $dbFile) -Force | Out-Null
  Copy-Item -LiteralPath $snapshotLocal -Destination $dbFile -Force
  foreach($suffix in @('-wal','-shm','-journal')) { $p=$dbFile+$suffix; if(Test-Path -LiteralPath $p){Remove-Item -LiteralPath $p -Force} }
  $dbHash = (Get-FileHash -LiteralPath $dbFile -Algorithm SHA256).Hash.ToLowerInvariant()
  $files = @(Get-ChildItem -LiteralPath $volumeDir -File -Recurse -Force)
  $manifest = [ordered]@{
    format='BerserkMarketRecoveryDataV1'; createdAtUtc=[DateTime]::UtcNow.ToString('o')
    sourceRepository='kesoidik/dkdkf'; sourceCommit='1e4a5aecad8d88607bda4a6e945bfbdf5a21e99e'
    railwayProjectId=$ProjectId; railwayEnvironmentId=$EnvironmentId; serviceId=$ServiceId; volumeId=$VolumeId
    mountPath='/data'; databaseRelativePath=$relative.Replace([IO.Path]::DirectorySeparatorChar,'/')
    databaseSnapshotMethod='SQLite VACUUM INTO read-only; PRAGMA integrity_check=ok'
    databaseSnapshotBytes=[int64]$info.bytes; databaseSnapshotSha256=$dbHash; volumeFileCount=$files.Count
    matrixIncluded=$false; matrixNote='Continuwuity volume is separate and intentionally not copied live.'
  }
  [IO.File]::WriteAllText((Join-Path $volumeDir 'BERSERK-RECOVERY-MANIFEST.json'),($manifest|ConvertTo-Json -Depth 6),([Text.UTF8Encoding]::new($false)))
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  [IO.Compression.ZipFile]::CreateFromDirectory($volumeDir,$zip,[IO.Compression.CompressionLevel]::Optimal,$false)

  $secure = Read-Host 'Придумайте отдельную фразу-пароль (не пароль GitHub/Railway), минимум 16 символов' -AsSecureString
  if($secure.Length -lt 16){$secure.Dispose();throw 'Нужно минимум 16 символов.'}
  $bstr=[Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure); $plain=$null
  try {
    $plain=[Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
    $plain | & node $crypto encrypt $zip $enc
    if($LASTEXITCODE -ne 0 -or -not(Test-Path -LiteralPath $enc -PathType Leaf)){throw 'AES-256-GCM encryption failed.'}
  } finally { $plain=$null; [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr); $secure.Dispose() }

  # Delete local plaintext before committing anything to GitHub.
  Remove-Item -LiteralPath $volumeDir -Recurse -Force
  Remove-Item -LiteralPath $zip -Force
  Remove-Item -LiteralPath $snapshotLocal -Force
  Run 'git' @('clone','--branch','main','https://github.com/kesoidik/berserk-market-recovery.git',$repo) 'Клонировать приватный recovery-репозиторий'

  $relDir="recovery-data/$stamp"; $target=Join-Path $repo ($relDir -replace '/', [IO.Path]::DirectorySeparatorChar)
  New-Item -ItemType Directory -Path $target -Force | Out-Null
  $chunkSize=45MB; $input=[IO.File]::OpenRead($enc); $buffer=New-Object byte[] $chunkSize; $parts=New-Object System.Collections.Generic.List[object]
  try {
    $i=0
    while(($n=$input.Read($buffer,0,$buffer.Length)) -gt 0){
      $i++; $name=('berserk-market-data.enc.part{0:D3}' -f $i); $part=Join-Path $target $name
      $out=[IO.File]::Open($part,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
      try{$out.Write($buffer,0,$n)}finally{$out.Dispose()}
      $parts.Add([ordered]@{file=$name;bytes=[int64]$n;sha256=(Get-FileHash -LiteralPath $part -Algorithm SHA256).Hash.ToLowerInvariant()})
    }
  } finally {$input.Dispose();[Array]::Clear($buffer,0,$buffer.Length)}
  $m=[ordered]@{format='BerserkMarketEncryptedArchiveV1';createdAtUtc=[DateTime]::UtcNow.ToString('o');encryption='AES-256-GCM; scrypt N=32768 r=8 p=1';encryptedBytes=(Get-Item $enc).Length;parts=@($parts);databaseSnapshotSha256=$dbHash;matrixIncluded=$false}
  [IO.File]::WriteAllText((Join-Path $target 'MANIFEST.json'),($m|ConvertTo-Json -Depth 6),([Text.UTF8Encoding]::new($false)))
  Run 'git' @('-C',$repo,'config','user.name','Berserk Market Recovery') 'Set git author'
  Run 'git' @('-C',$repo,'config','user.email','berserk-market-recovery@users.noreply.github.com') 'Set git email'
  Run 'git' @('-C',$repo,'add','--',$relDir) 'Добавить только зашифрованные файлы'
  Run 'git' @('-C',$repo,'commit','-m',"Encrypted Berserk Market snapshot $stamp") 'Создать коммит'
  Run 'git' @('-C',$repo,'push','origin','main') 'Отправить зашифрованную копию в GitHub'
  $success=$true
  Write-Host "`nГОТОВО: recovery-data/$stamp отправлено в приватный репозиторий." -ForegroundColor Green
  Write-Host 'Сохраните фразу-пароль отдельно. Matrix/Continuwuity в архив не входит.' -ForegroundColor Yellow
} finally {
  if($remoteSnapshot){
    $clean="require('node:fs').rmSync('$remoteSnapshot',{force:true})"
    $cb64=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($clean)); $ceval="eval(Buffer.from('$cb64','base64').toString('utf8'))"
    try{& railway ssh --project $ProjectId --service $ServiceId --environment $EnvironmentId -- node -e $ceval *> $null}catch{}
  }
  foreach($p in @($volumeDir,$zip,$snapshotLocal)){if(Test-Path -LiteralPath $p){Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction SilentlyContinue}}
  if($success){Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue}
  else{Write-Host "Сценарий прерван. Рабочая папка: $work" -ForegroundColor Yellow;if(Test-Path -LiteralPath $enc){Write-Host "Зашифрованный файл сохранён: $enc" -ForegroundColor Yellow};Write-Host 'Убедитесь, что незашифрованные временные файлы удалены.' -ForegroundColor Yellow}
}
