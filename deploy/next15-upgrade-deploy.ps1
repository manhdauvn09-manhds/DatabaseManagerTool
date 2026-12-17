# next15-upgrade-deploy.ps1
#
# Dot va bao mat 12/2026: Next 14.2.35 -> 15.5.31 (React 19) + Node 22.24.0.
# Build + roll ra mcp-80, tu rollback neu container khong healthy.
#
# Chay:
#   cd E:\Develop\DatabaseManagerTool
#   powershell -ExecutionPolicy Bypass -File E:\Develop\DatabaseManagerTool\deploy\next15-upgrade-deploy.ps1
#
# Rollback tay (ve image dang chay truoc lan deploy nay):
#   powershell -ExecutionPolicy Bypass -File E:\Develop\DatabaseManagerTool\deploy\next15-upgrade-deploy.ps1 -Rollback
#
# Target: Windows PowerShell 5.1 (powershell, KHONG phai pwsh). Pure-ASCII.
# Idempotent: chay lai duoc (push/pull bo qua neu da xong; tag :rollback chi
# ghi khi image dang chay KHONG phai Next 15, de lan chay thu 2 khong de mat
# ban Next 14 that).
#
# KHONG dung toi:
#   - container dbmanager-redis  (chi `up -d --no-deps app`)
#   - volume dbmanager_dbmanager_data / _redis
#   - nginx (host nginx dung chung 12+ site; khong chay container nginx)

param([switch]$Rollback)

$ErrorActionPreference = "Stop"

$RepoLocal    = "E:\Develop\DatabaseManagerTool"
$ServerAlias  = "mcp-80"
$ServerPath   = "/opt/dbmanager"
$Container    = "dbmanager-app"
$Image        = "dbmanager:latest"
$RollbackTag  = "dbmanager:rollback"
$WantNode     = "v22.24.0"
$WantNext     = "15.5.31"
$Origin       = "http://127.0.0.1:9230"
$PublicUrl    = "https://dbmanager.allin1site.com/"
$HealthWaitS  = 240

function Step($n, $msg) { Write-Host ""; Write-Host "[$n] $msg" -ForegroundColor Cyan }
function Ok($msg)       { Write-Host "    OK  $msg" -ForegroundColor Green }
function Warn($msg)     { Write-Host "    !!  $msg" -ForegroundColor Yellow }
function Die($msg)      { Write-Host ""; Write-Host "FAIL: $msg" -ForegroundColor Red; exit 1 }

# ssh wrapper: tra ve stdout (string, da Trim), set $script:Rc.
# Lenh remote chi dung nhay DON - PS 5.1 lam rot nhay kep khi truyen cho exe.
function Remote([string]$cmd) {
    # Continue: PS 5.1 bien stderr cua exe (2>&1) thanh ErrorRecord; voi Stop se nem.
    $ErrorActionPreference = "Continue"
    $out = & ssh $ServerAlias $cmd 2>&1
    $script:Rc = $LASTEXITCODE
    # stderr (vd. "Container ... Recreate" cua compose) la tien do, khong phai loi:
    # in ra dang chu thuong thay vi khung NativeCommandError do gay hieu nham.
    $lines = $out | ForEach-Object {
        if ($_ -is [System.Management.Automation.ErrorRecord]) { $_.Exception.Message } else { "$_" }
    }
    return (($lines | Out-String).Trim())
}

function Get-HealthStatus {
    return (Remote "docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' $Container")
}

function Wait-Healthy([int]$seconds) {
    $deadline = (Get-Date).AddSeconds($seconds)
    $st = ""
    while ((Get-Date) -lt $deadline) {
        $st = Get-HealthStatus
        Write-Host "    ... $st" -ForegroundColor DarkGray
        if ($st -eq "healthy") { return $true }
        if ($st -eq "unhealthy" -or $st -eq "exited" -or $st -eq "dead") { return $false }
        Start-Sleep -Seconds 10
    }
    return $false
}

function Invoke-Rollback([string]$why) {
    Write-Host ""
    Write-Host "=== ROLLBACK: $why ===" -ForegroundColor Yellow
    $has = Remote "docker image inspect -f '{{.Id}}' $RollbackTag"
    if ($script:Rc -ne 0) { Die "Khong co image $RollbackTag tren server - khong rollback duoc. Kiem tay: ssh $ServerAlias docker images dbmanager" }
    Write-Host "    $RollbackTag = $has" -ForegroundColor Gray
    $null = Remote "docker tag $RollbackTag $Image"
    if ($script:Rc -ne 0) { Die "docker tag $RollbackTag -> $Image that bai." }
    $out = Remote "cd $ServerPath && docker compose up -d --no-deps --no-build app"
    Write-Host $out -ForegroundColor DarkGray
    if ($script:Rc -ne 0) { Die "up -d --no-deps --no-build app (rollback) that bai." }
    if (Wait-Healthy $HealthWaitS) {
        $v = Remote "docker exec $Container node -v"
        $nx = Remote "docker exec $Container sh -c 'grep -m1 version node_modules/next/package.json'"
        Write-Host "    Sau rollback: node $v / next $nx" -ForegroundColor Gray
        Write-Host "ROLLBACK XONG - container healthy tren image cu." -ForegroundColor Yellow
    } else {
        Die "Rollback xong nhung container van khong healthy. Xem: ssh $ServerAlias docker logs --tail 100 $Container"
    }
}

Set-Location $RepoLocal
Write-Host ""
Write-Host "=== DBManager: Next 15.5.31 + Node 22.24.0 ===" -ForegroundColor Cyan
Write-Host "Server: $ServerAlias ($ServerPath)   Container: $Container" -ForegroundColor Gray

if ($Rollback) {
    Invoke-Rollback "operator chay -Rollback"
    exit 0
}

# ---------- 1. Local main da push chua ----------
Step "1/7" "Kiem local main va push neu can"
$ErrorActionPreference = "Continue"; git fetch -q origin main; $ErrorActionPreference = "Stop"
$branch = (git rev-parse --abbrev-ref HEAD).Trim()
if ($branch -ne "main") { Die "Dang o branch '$branch', can o main." }
$ahead = [int]((git rev-list --count origin/main..main).Trim())
if ($ahead -gt 0) {
    Warn "main di truoc origin $ahead commit -> git push origin main"
    git push origin main
    if ($LASTEXITCODE -ne 0) { Die "git push origin main that bai." }
}
$Sha = (git rev-parse origin/main).Trim()
$ShaShort = $Sha.Substring(0, 7)
$pkg = Get-Content "SecureConnect\package.json" -Raw
if ($pkg -notmatch ('"next":\s*"' + [regex]::Escape($WantNext) + '"')) { Die "package.json tren main chua phai next $WantNext." }
Ok "origin/main = $ShaShort (package.json next $WantNext)"

# ---------- 2. Server pull ----------
Step "2/7" "Server pull main (gitPull=false nen pull tay)"
$before = Remote "cd $ServerPath && git rev-parse --short HEAD"
$dirty = Remote "cd $ServerPath && git status --porcelain --untracked-files=no"
if ($dirty) { Write-Host $dirty -ForegroundColor Red; Die "Server co file tracked bi sua - khong pull de tranh ghi de. Xu ly tay truoc." }
$out = Remote "cd $ServerPath && git fetch -q origin main && git pull -q --ff-only origin main && git rev-parse HEAD"
if ($script:Rc -ne 0) { Write-Host $out -ForegroundColor Red; Die "git pull --ff-only tren server that bai." }
$serverSha = ($out -split "`n")[-1].Trim()
if ($serverSha -ne $Sha) { Die "Server HEAD $serverSha khac origin/main $Sha." }
Ok "Server: $before -> $ShaShort"

# ---------- 3. Tag image dang chay lam :rollback ----------
Step "3/7" "Tag image dang chay lam $RollbackTag"
$runningImg = Remote "docker inspect -f '{{.Image}}' $Container"
if ($script:Rc -ne 0 -or -not $runningImg) { Die "Khong doc duoc image cua $Container." }
$runningNext = Remote "docker exec $Container sh -c 'grep -m1 version node_modules/next/package.json'"
Write-Host "    Dang chay: $runningImg  ($runningNext)" -ForegroundColor Gray
if ($runningNext -match [regex]::Escape($WantNext)) {
    $rb = Remote "docker image inspect -f '{{.Id}}' $RollbackTag"
    if ($script:Rc -eq 0) { Warn "Container da la next $WantNext - GIU $RollbackTag cu ($rb), khong ghi de." }
    else { Warn "Container da la next $WantNext va chua co $RollbackTag - tag ban dang chay."; $null = Remote "docker tag $runningImg $RollbackTag" }
} else {
    $null = Remote "docker tag $runningImg $RollbackTag"
    if ($script:Rc -ne 0) { Die "docker tag $runningImg $RollbackTag that bai." }
    $stamp = Get-Date -Format "yyyyMMdd-HHmm"
    $null = Remote "docker tag $runningImg dbmanager:pre-next15-$stamp"
    Ok "$RollbackTag + dbmanager:pre-next15-$stamp = $runningImg"
}

# ---------- 4. Build ----------
Step "4/7" "docker compose build --pull app  (vai phut; 244 unit test chay trong builder)"
& ssh $ServerAlias "cd $ServerPath && docker compose build --pull app"
if ($LASTEXITCODE -ne 0) { Die "Build that bai - container cu VAN DANG CHAY, khong can rollback. Doc log o tren." }
$newImg = Remote "docker image inspect -f '{{.Id}}' $Image"
Ok "Build xong: $Image = $newImg"

# ---------- 5. Up (KHONG dung redis, KHONG nginx) ----------
Step "5/7" "docker compose up -d --no-deps app"
$DeployTime = Get-Date -Format "yyyy-MM-dd HH:mm:ss zzz"
$out = Remote "cd $ServerPath && docker compose up -d --no-deps --no-build app"
Write-Host $out -ForegroundColor DarkGray
if ($script:Rc -ne 0) { Invoke-Rollback "up -d app that bai"; exit 1 }
Write-Host "    Cho healthy (toi da $HealthWaitS s)..." -ForegroundColor DarkGray
if (-not (Wait-Healthy $HealthWaitS)) {
    Remote "docker logs --tail 40 $Container" | Write-Host -ForegroundColor DarkGray
    Invoke-Rollback "container khong healthy sau $HealthWaitS s"
    exit 1
}
Ok "Container healthy"

# ---------- 6. Verify runtime ----------
Step "6/7" "Verify node / next / body"
$fail = 0
$nodeVer = Remote "docker exec $Container node -v"
if ($nodeVer -eq $WantNode) { Ok "node $nodeVer" } else { Warn "node = '$nodeVer', mong doi $WantNode"; $fail++ }

$nextRaw = Remote "docker exec $Container sh -c 'grep -m1 version node_modules/next/package.json'"
$nextVer = ""
if ($nextRaw -match '(\d+\.\d+\.\d+)') { $nextVer = $Matches[1] }
if ($nextVer -eq $WantNext) { Ok "next $nextVer" } else { Warn "next = '$nextRaw', mong doi $WantNext"; $fail++ }

# BODY, khong chi status (curl --compressed giai nen that).
foreach ($p in @("/api/health", "/api/auth/providers", "/api/auth/csrf", "/api/auth/session")) {
    $body = Remote "curl -s --compressed --max-time 10 $Origin$p"
    if ($script:Rc -ne 0 -or -not $body) { Warn "$p - curl loi/body rong"; $fail++; continue }
    try { $null = $body | ConvertFrom-Json; Ok "$p - JSON hop le ($($body.Length) bytes)" }
    catch { Warn "$p - khong phai JSON: $($body.Substring(0, [Math]::Min(60, $body.Length)))"; $fail++ }
}
$h = Remote "curl -s --compressed --max-time 10 $Origin/api/health"
if ($h -match 'ok.\s*:\s*true') { Ok "health ok:true" } else { Warn "health thieu ok:true: $h"; $fail++ }

$unauth = Remote "curl -s -o /dev/null -w '%{http_code}' --max-time 10 $Origin/api/saved-connections"
if ($unauth -eq "401" -or $unauth -eq "403") { Ok "middleware: /api/saved-connections chua dang nhap -> $unauth" }
else { Warn "middleware: /api/saved-connections chua dang nhap -> $unauth (mong 401/403)"; $fail++ }

# Do tu server bang curl (Invoke-WebRequest cua PS 5.1 tra rong khi gap redirect).
# Tu 12/2026 site nam sau Cloudflare Access: 302 sang *.cloudflareaccess.com la
# DUNG - Access chan truoc app, nen o day khong the noi gi ve app.
$pub = Remote "curl -s -o /dev/null -w '%{http_code} %{redirect_url}' --max-time 20 $PublicUrl"
$code = ($pub -split ' ')[0]
if ($pub -match 'cloudflareaccess\.com') { Ok "$PublicUrl -> $code Cloudflare Access (app phia sau, kiem bang dang nhap tay)" }
elseif ($code -eq "307" -or $code -eq "302" -or $code -eq "200") { Ok "$PublicUrl -> $pub" }
else { Warn "$PublicUrl -> '$pub' (mong 307/302/200 hoac Cloudflare Access)"; $fail++ }

if ($fail -gt 0) {
    Write-Host ""
    Warn "$fail kiem tra KHONG dat. Container van healthy nen script KHONG tu rollback."
    Warn "Xem lai; neu can quay ve: powershell -ExecutionPolicy Bypass -File $RepoLocal\deploy\next15-upgrade-deploy.ps1 -Rollback"
}

# ---------- 7. Tom tat + buoc operator ----------
Step "7/7" "Tom tat"
$imgs = Remote "docker images dbmanager --format '{{.Repository}}:{{.Tag}} {{.ID}} {{.CreatedAt}}'"
Write-Host "    sha        : $Sha" -ForegroundColor Gray
Write-Host "    deploy luc : $DeployTime" -ForegroundColor Gray
Write-Host "    image moi  : $Image $newImg" -ForegroundColor Gray
Write-Host "    runtime    : node $nodeVer / next $nextVer" -ForegroundColor Gray
Write-Host "    images:" -ForegroundColor Gray
$imgs -split "`n" | ForEach-Object { Write-Host "       $_" -ForegroundColor DarkGray }
Write-Host ""
Write-Host "    BUOC TAY: mo $PublicUrl, dang nhap Google bang tai khoan that," -ForegroundColor Yellow
Write-Host "    mo 1 saved connection + duyet 1 bang. Hong -> chay lai voi -Rollback." -ForegroundColor Yellow
Write-Host ""
if ($fail -eq 0) { Write-Host "=== XONG: $ShaShort, node $nodeVer, next $nextVer ===" -ForegroundColor Green }
else { Write-Host "=== XONG CO CANH BAO ($fail) - xem o tren ===" -ForegroundColor Yellow; exit 2 }
