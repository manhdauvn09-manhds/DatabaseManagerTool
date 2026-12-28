# Handoff — DBManager

> Ground truth ha tang: xem `CLAUDE.md`. File nay ghi **trang thai thay doi**.
> Cap nhat lan cuoi: **2026-12-17**.

## NOW

### 28/12/2026: CI tren main do tu 11/11 (it nhat) - da sua trong PR, chua deploy

- **Trieu chung**: 2 test trong `serverKeyStore.test.ts` hong tren GitHub (job `Unit tests`
  va `Project test suite`), may Windows va root thi xanh.
- **Nguyen nhan**: `serverKeyStore.ts` doc `SERVER_KEYPAIR_PATH` mot lan luc import. Import
  chay truoc `beforeEach`, nen test ghi vao `/data` that thay vi thu muc tam; runner khong
  co quyen ghi `/data` nen keypair khong duoc luu.
- **Sua**: doc bien moi truong moi lan dung (`keypairPath()`), them 1 test. 245/245 pass.
- **Production khong doi hanh vi**: bien nay co san truoc khi app chay. Khong can deploy gap.

### 0. Next 14.2.35 -> 15.5.31 + Node 22.24.0 — DA DEPLOY 2026-12-17

**Deploy 2026-12-17 17:57:32 +09:00** (owner chay script), sha `d8178ca`.
Container healthy; trong container **node v22.24.0, next 15.5.31**. Image
moi `dbmanager:latest` = `0b61db520c40`; rollback `dbmanager:rollback` =
`dbmanager:pre-next15-20261217-1755` = `625c8130d175` (Next 14). Origin
`curl --compressed`: health ok:true, providers/csrf/session JSON hop le,
`/api/saved-connections` chua login -> 403. Da bao Ops (phien OPS-MCP-80).

**Moi**: `dbmanager.allin1site.com` nay nam sau **Cloudflare Access**
(`codeprovider.cloudflareaccess.com`, app "admin-dbmanager") -> moi kiem tu
ngoai chi thay trang Access, khong thay app. Script da sua de nhan ra dieu
nay thay vi bao `''`.

Dot va bao mat 16–17/12/2026 (Ops dieu phoi). Next 14 het ho tro, 8 loi
Next.js ngay 15/12 (6 High) chi va tren 15.x. Do truoc khi lam (2026-12-17,
`docker exec` tren mcp-80): node v22.23.5, next 14.2.35, image `625c8130d175`.

| Thay doi | File |
|---|---|
| next 15.5.31, react/react-dom 19.2.3, @types/react 19, eslint-config-next 15.5.31 | `SecureConnect/package.json`, lock |
| `experimental.serverComponentsExternalPackages` -> `serverExternalPackages` | `SecureConnect/next.config.mjs` |
| 24 route handler: `params` thanh `Promise`, `await props.params` | `src/app/api/**/[id|token]/route.ts` |
| Ghim `node:22.24.0-alpine` ca 3 stage | `SecureConnect/Dockerfile` |
| Script deploy + auto-rollback + `-Rollback` | `deploy/next15-upgrade-deploy.ps1` |

Khong co Server Action, khong co page server dung `cookies()/headers()/searchParams`
(moi page la client component). `next-auth` giu 5.0.0-beta.19 (peer cho phep
next 15 / react 19).

**Da kiem o local (2026-12-17, Node 24.22.3 — Next 15 build duoc tren Node 24):**
type-check sach, lint sach, vitest **244/244**, `next build` xanh. Chay
standalone o 127.0.0.1 voi secret test + cookie session tu mint: unauth
`/app` -> 307 `/signin?next=`, API -> 401, cookie rac -> 401; da dang nhap:
4 trang `/app*` 200, React 19 khong loi console; tao/doi/revoke PAT,
PAT bi revoke -> 401, token-route tu choi PAT (sessionOnly); params async toi
handler (`BAD_CONNECTION_ID`, `SHARE_INVALID`); nut Sign in toi
accounts.google.com. **Chua kiem**: mo DB that (loopback bi SSRF guard chan
o local) -> owner kiem sau deploy (OPEN-5).

Server `/opt/dbmanager` o `f537a8e`, cham origin 6 commit truoc commit nay
(`b35c565` `2374db0` `b246e89` `72d8323` `63f13c4` `0f95c6d`): chi docs,
harness, script `deploy/`, `.gitignore` — **khong dung `SecureConnect/` hay
`docker-compose.yml`**, deploy kem vo hai.

Deploy (owner chay):
```
cd E:\Develop\DatabaseManagerTool
powershell -ExecutionPolicy Bypass -File E:\Develop\DatabaseManagerTool\deploy\next15-upgrade-deploy.ps1
```
Rollback: them `-Rollback` (ve `dbmanager:rollback` = image Next 14 cu).

### 1. JSON API da song lai — DA DEPLOY, DA XAC NHAN

Fix `d738f5c` len production **2026-11-10**. Su co keo dai tu 2026-06-20,
tong cong khoang **4,5 thang** khong ai dang nhap duoc.

**Bang chung (do bang trinh duyet that, khong phai bang curl):**

| Kiem | Ket qua |
|---|---|
| `/api/health` | 200, `{"ok":true,...}`, 43 bytes, doc duoc |
| `/api/auth/csrf` | 200, JSON hop le, 80 bytes |
| `/api/auth/providers` | 200, JSON hop le, 200 bytes |
| `/api/auth/session` | 200, `null`, 4 bytes |
| Content-Encoding | `zstd` — Cloudflare tu nen dung, app thoi noi doi |
| Bam nut Sign in | toi **accounts.google.com** that, trang nhap email |
| `redirect_uri` Google nhan | `https://dbmanager.allin1site.com/api/auth/callback/google` |
| PKCE | `code_challenge_method=S256`, scope `openid profile email` |
| Node | v22.23.4 |
| Redis | PONG |
| Log 1h | sach, khong co `[auth][error]` |

Google **chap nhan** redirect_uri -> nghi van cu ve `redirect_uri_mismatch`
va ve allowlist email deu bi loai bo.

**Con lai duy nhat**: dang nhap bang tai khoan that + mo 1 saved connection.
Assistant khong duoc nhap credential vao production nen khong tu kiem duoc
(OPEN-5).

**Nguyen nhan goc da sua:**

**Nguyen nhan** — `SecureConnect/next.config.mjs` gan cung header
`Content-Encoding: gzip` cho moi route `/api/*`:

```js
{ source: "/api/:path*", headers: [...API_CACHE_HEADERS,
  { key: "Content-Encoding", value: "gzip" } ]}   // <- body la JSON thuan
```

Header noi body da gzip, nhung body la JSON thuan. Trinh duyet gunzip that
bai -> `ERR_CONTENT_DECODING_FAILED` -> mat trang response. Dang nhap chet
vi Auth.js client fetch `/api/auth/providers` that bai roi tu chuyen huong
sang `/api/auth/error` (khong kem `?error=`, dung nhu trieu chung thay tren
production).

Do commit `e6a8a84` (2026-06-20) dua vao — tieu de commit:
*"Code quality + Performance improvements (100x)"*.

**Vi sao song duoc 4,5 thang**: khong mot tang kiem tra nao doc body.
`curl` va `wget` bo qua `Content-Encoding` tru khi co `--compressed`, nen
Docker HEALTHCHECK (`-O /dev/null`), compose healthcheck va script roll-out
(`curl -o /dev/null -w %{http_code}`) deu bao **200 xanh** trong suot thoi
gian API chet. Chi trinh duyet that moi giai nen.

Deploy xong 2026-11-10. Verify muc body: xem muc 3.

### 2. Node 20 -> 22: XONG

Production chay **Node v22.23.4** (truoc: 20.20.2, EOL 04/2026). Deploy
2026-10-31, verify: health 200, public 307. `SecureConnect/Dockerfile` dung
`node:22-alpine` o ca 3 stage (`deps`/`builder`/`runner`), user `nextjs`
(uid 1001) giu nguyen.

Node 22 **khong** lien quan gi den bug o muc 1 — bug co truoc do 4 thang.

### 3. Cac tang kiem tra gio nhin vao BODY (`1606155`)

| Thay doi | File |
|---|---|
| HEALTHCHECK doc body, `grep '"ok":true'` | `SecureConnect/Dockerfile` |
| compose healthcheck tuong tu (CMD-SHELL de co pipe) | `docker-compose.yml` |
| e2e: `fetch()` **tu trong trang** + test bam nut sign-in | `SecureConnect/e2e/smoke.spec.ts` |
| Verify production dung lai duoc, co `curl --compressed` | `deploy/verify-production.ps1` |
| CI `node-version` 20 -> 22 | `.github/workflows/{ci,tests}.yml` |
| Ghim Node 22 cho may dev | `SecureConnect/package.json` (`engines`), `.nvmrc` |
| Test chan tai phat header transport | `src/lib/__tests__/nextConfigHeaders.test.ts` |

`nextConfigHeaders.test.ts` **da duoc kiem chung 2 chieu**: FAIL tren config
cu (bao dung `"/api/:path* -> Content-Encoding: gzip"`), PASS tren config moi.

Unit test: **244/244 pass, 25 file**.

Chay verify bat cu luc nao:
```
cd E:\SourceCode\DatabaseManager
powershell -File E:\SourceCode\DatabaseManager\deploy\verify-production.ps1
```

## NEXT

1. **Dang nhap thu + mo 1 saved connection** (OPEN-5) — viec duy nhat con
   lai de dong hoan toan su co.
2. Doi Node tren may dev ve 22 (OPEN-1) de lay lai kha nang verify o local.
3. Xac nhan job `e2e` chay xanh tren CI (OPEN-2).

## Don dep repo (2026-11-10) - XONG

Chuan bi cho viec clone sang `E:\Develop`. Chay bang skill `worktree-cleanup`,
script o `C:\Users\ManhDS\worktree-cleanup\DatabaseManager-20261110-170340\`.

| Truoc | Sau |
|---|---|
| 848,2 MB / 57.405 file | **386,1 MB / 28.835 file** |
| 2 worktree | 1 (chi con main) |
| 52 muc chua commit | 0 - working tree sach |

- `2374db0` - harness 1.8.20 + bang chung ledger (48 file). `portal-sync.json`
  bo `member_email`, sua canh bao ISMS cua policy-ci.
- `b246e89` - 3 script van hanh chuyen vao `deploy/`, `.gitignore` them
  `.claude/worktrees/` (truoc chi ignore qua `.git/info/exclude` von khong
  duoc commit nen clone moi mat luat nay), cursor/cache telemetry, `*.new`,
  `*.bak`.
- Worktree `node-20-to-22-upgrade-e0b3fc` va branch cua no da xoa sau khi
  backup. Tag `backup/wt/node-20-to-22-upgrade-e0b3fc/20261110-170340` con
  giu - **dung xoa trong 30 ngay**.

### Clone sang thu muc moi: `git clone` KHONG du

26 file bi gitignore (dung vay) nhung can de chay duoc, da goi san:

```
C:\Users\ManhDS\worktree-cleanup\DatabaseManager-20261110-170340\backup\local-state\local-state-20261110-170340.zip
```

Gom: `.harness/local/checkout.json`, `.harness/portal-sync.key`,
`.claude/settings.local.json`, `deploy.config.json`,
`.harness/ledger/chain.jsonl`, 17 file telemetry.
**Zip chua secret** - chep truc tiep, dung commit, dung gui qua chat.

`SecureConnect/.env.production` KHONG co o local (chi nam tren mcp-80).

### Di doi hoan tat (2026-11-11) - XONG

Thu muc cu `E:\SourceCode\DatabaseManager` **da xoa**. Cho lam viec duy nhat
tu day: `E:\Develop\DatabaseManagerTool`.

| Kiem (do 2026-11-11) | Ket qua |
|---|---|
| Folder cu | khong con (`Test-Path` = False) |
| Clone moi | 28.681 file / 385,5 MB |
| git | `72d8323`, working tree sach, 0 commit chua push |
| 6 file local-state | co du, da doi chieu SHA256 |
| Doi chieu 2 thu muc | 469 file, **khong con file nao chi co o folder cu** |

**Bai hoc**: zip local-state o buoc 07 goi theo danh sach lap bang tay, va
danh sach do **sot 5 file**. Chi co doi chieu tung file giua 2 thu muc moi
phat hien ra. Lan sau: luon doi chieu that, dung tin danh sach tu viet.

5 file do (da chep tay, deu khong nam trong git lan trong zip):

```
deploy\.env.production.template                  <- CHUA AUTH_SECRET THAT
.harness\control\casan-policies.yaml.new
.harness\control\risk-policy.yaml.new
.harness\control\sensitive-paths.json.new
.harness\telemetry\daily-2026-11-10.jsonl        <- sinh ra sau khi lap danh sach
```

Khoa file luc xoa **khong phai do thieu quyen Admin** ma do chinh phien
Claude Code dang dat working directory o folder do. Admin khong mo duoc file
dang bi tien trinh khac giu, va cung khong lien quan gi toi gioi han
`MAX_PATH`.

`C:\Users\ManhDS\worktree-cleanup\DatabaseManager-20261110-170340\`
(backup, bundle, zip, `99-rollback.md`) - **giu toi 2026-12-10**.

### Harness tu nang len 1.8.24 (`63f13c4`, 2026-11-11)

Trinh cai dat tu chay khi mo phien o thu muc clone moi, khong phai nguoi
sua tay. Da xem diff, quet secret (khong co), commit va push.

- **C16 "Worktree budget"** (moi): toi da 2 worktree phu moi repo; xong viec
  thi `harness-worktree finish` de merge + xoa. Them `harness-worktree`
  (.ps1/.sh/.py) va 2 hook SessionStart/Stop goi no.
- `harness-runtime-guard` ca 2 ban: chan tao worktree khi vuot han muc,
  **fail-open** neu check loi nen khong lam ket shell duoc.
- `sensitivity-enforce.ps1`: duong dan huong dan doi sang
  `E:\Develop\HarnessAI-ToolKIT` - da kiem, toolkit that su da chuyen cho.
- `tool-registry.json` va `contracts/project.yaml.new` hien "modified"
  nhung chi khac line-ending, noi dung y nguyen nen khong vao commit.

## OPEN

- **OPEN-6 — Next 15 da deploy, chua dang nhap that.**
  Da deploy + bao Ops (xem NOW muc 0). Con lai: dang nhap qua Cloudflare
  Access + Google bang tai khoan that, mo 1 saved connection, duyet 1 bang.
  *until:* owner lam xong buoc tren; hong -> `next15-upgrade-deploy.ps1 -Rollback`.
  Giu `dbmanager:rollback` (625c8130d175) toi khi buoc nay xong.

- **OPEN-7 — `next lint` deprecated o Next 15, bo o Next 16.**
  *until:* chuyen sang ESLint CLI (`npx @next/codemod@canary next-lint-to-eslint-cli .`)
  truoc khi len Next 16.

- **OPEN-1 — may dev khong chay noi Next.js.**
  Ca `next build` lan `next dev` deu crash `3221226505` (0xC0000409, stack
  buffer overrun) tren **Node v24.16.0 / Windows 11**. Next.js 14.2.35 ra
  truoc Node 24; production chay Node 22 va build trong Docker thi binh
  thuong, nen gan nhu chac la do lech phien ban Node.
  **Day khong phai phien toai vat — day la nguyen nhan cau truc cua 4,5
  thang mu.** Khong chay duoc app o local thi moi kiem tra bi day sang
  `curl` ban vao production, ma `curl` mu dung loai bug nay.
  Da them `engines` + `.nvmrc` ghim Node 22 de khoi lech tiep.
  *until:* cai Node 22 o local (nvm-windows: `nvm install 22 && nvm use 22`),
  chay duoc `npm run build` va `npm run e2e`.

- **OPEN-2 — 2 test e2e moi chua chay lan nao.**
  Chung dung logic da duoc chung minh bang tay (fetch trong trinh duyet that
  that bai tren production dang hong, trong khi HTML van OK), nhung **ban
  than file Playwright chua chay xanh o dau ca** vi may dev khong build duoc
  (OPEN-1). C12: chua chay thi chua phai gate.
  *until:* CI chay job `e2e` xanh tren PR nay, hoac chay duoc o local sau
  khi xu ly OPEN-1.

- **OPEN-3 — eval gate tu chan chinh no (catch-22).**
  `harness-runtime-guard.ps1:280` match `(?i)(deploy|release|...)` tren **ca
  command string**, roi PDP deny vi 3 suite `policy-ci`/`red-team`/`golden`
  stale (>24h). Hau qua: moi lenh shell co chu "deploy" trong **duong dan
  file** cung bi chan — ke ca `harness-release.ps1`, tuc la khong chay duoc
  chinh script sinh ra report de clear gate. Chay tay 3 suite thi pass
  (red-team 13/13, golden 44/44, policy-ci 49 pass / 1 fail) nhung report
  van stale vi chi `harness-release.ps1` moi ghi file report.
  FAIL duy nhat cua policy-ci la `H1:pointer-store: missing
  .harness/context/pipeline-context.yaml` — artifact cua worktree
  (`.harness/context/` bi gitignore o `.gitignore:59`, co trong main
  checkout, khong co trong worktree).
  *until:* chay `harness-release.ps1` tu main checkout, hoac sua regex dong
  280 cho phan biet mention vs invocation.

- **OPEN-5 — chua dang nhap that bang tai khoan thuc.**
  Toan bo luong da duoc xac nhan toi tan trang dang nhap Google (xem bang o
  muc 1), nhung buoc nhap credential + mo 1 saved connection thi assistant
  khong duoc lam tren production. Day la buoc duy nhat chung minh phan sau
  callback (tao session, giai ma AES saved-connections) con chay.
  *until:* operator login thanh cong VA mo duoc 1 saved connection.

- **OPEN-4 — CSP chan Cloudflare beacon.**
  `script-src 'self' 'unsafe-inline'` chan
  `static.cloudflareinsights.com/beacon.min.js`. Vo hai (chi analytics CF
  khong chay), ghi lai de khoi dieu tra lai.
  *until:* them CF vao CSP, hoac quyet dinh bo analytics.

## AVOID

- **Dung bao gio dat `Content-Encoding` lam header tinh** trong
  `next.config.mjs` hay nginx. Day la chuyen cua tang nen byte: ai nen thi
  nguoi do dat. Mot gia tri tinh khong the biet body that su la gi.
  `nextConfigHeaders.test.ts` chan viec nay.
- **Dung ket luan "API on" tu status code.** `curl`/`wget` khong `--compressed`
  bo qua Content-Encoding. Kiem bang `curl --compressed` hoac trinh duyet that.
- Dung chay `deploy/nginx/setup-nginx-site.sh` (tro server cu da xoa).
- Dung `docker compose up -d` tran — chi `up -d app`, khong dung
  `dbmanager-redis`.
- Dung recreate 2 volume `dbmanager_dbmanager_data` / `dbmanager_dbmanager_redis`.

## Lich su gan day

| Ngay | Viec |
|---|---|
| 2026-06-20 | `e6a8a84` dua vao header `Content-Encoding` gia — API chet tu day |
| 2026-10-31 | Node 20 -> 22, deploy + verify (v22.23.4) |
| 2026-11-09 | Tim ra bug Content-Encoding, fix + test chan tai phat |
| 2026-11-10 | Sua cac tang kiem tra de nhin vao body; cap nhat tai lieu |
| 2026-11-10 | **Deploy fix. API song lai, xac nhan bang trinh duyet that** |
| 2026-11-10 | **Don repo: 848 -> 386 MB, xoa worktree, commit 52 file** |
