# Berserk Market — инвентарь production Railway

Дата проверки инфраструктуры: 26 декабря 2026 года  
Обновление сведений о копии GitHub: 27 декабря 2026 года.

Назначение: сведения для восстановления инфраструктуры. Этот файл содержит метаданные, а не само содержимое томов.

## Project и environment

- Project name: `giving-embrace`
- Project ID: `b28dd319-b690-4e59-af4f-814d1d2354d2`
- Environment: `production`
- Environment ID: `d752e469-f327-452e-a414-77f5df02847c`
- Region обоих сервисов: `iad`
- Staged changes на момент проверки: отсутствовали.

## Сервис Berserk Market

- Name: `dkdkf`
- Service ID: `9aada62f-3a1a-4bb9-a99e-5387faef1848`
- Source repository: `kesoidik/dkdkf`
- Start command: `node server.js`
- Healthcheck path: `/api/health`
- Public domain: `dkdkf-production-3190a98f.up.railway.app`
- Latest deployment ID на момент проверки: `e05b64f6-27ea-488d-a025-b9af6e9f82e5`
- Latest deployment: `SUCCESS`, created `2026-12-25T09:51:02.737Z`
- Volume name: `berserk-market-data`
- Volume ID: `7750e3b6-2c37-4cd2-914b-1d3bc993e4ac`
- Volume size: 500 MB
- Mount path: `/data`

### Имена Railway variables

`APP_BASE_URL`, `BM_DATA_DIR`, `BREVO_API_KEY`, `HOST`, `MAIL_FROM`, `MATRIX_BASE_URL`, `MATRIX_BOOTSTRAP_TOKEN`, `MATRIX_REGISTRATION_TOKEN`, `MATRIX_SERVER_NAME`, `MATRIX_USER_SECRET`, `OWNER_EMAIL`, `SMTP_HOST`, `SMTP_PASS`, `SMTP_PORT`, `SMTP_SECURE`, `SMTP_USER`, `TOTP_ENCRYPTION_KEY`.

Здесь записаны только имена. Фактические значения в GitHub-копию не переносились.

## Сервис Matrix / Continuwuity

- Name: `Continuwuity`
- Service ID: `335a4d14-1beb-4b06-b000-8efc657155b8`
- Container image: `ghcr.io/continuwuity/continuwuity:v26.11.1`
- Public domain: `continuwuity-production-58b55598.up.railway.app`
- Latest deployment ID на момент проверки: `4209dca8-eb00-4d0e-a249-4c839dfe1289`
- Latest deployment: `SUCCESS`, created `2026-12-25T08:32:55.204Z`
- Volume name: `continuwuity-volume`
- Volume ID: `030de6c8-3208-4e72-a4e2-9f8f82fcc36d`
- Volume size: 500 MB
- Mount path: `/var/lib/continuwuity`

### Имена Railway variables

`CONTINUWUITY_ADDRESS`, `CONTINUWUITY_ALLOW_ENCRYPTION`, `CONTINUWUITY_ALLOW_FEDERATION`, `CONTINUWUITY_ALLOW_REGISTRATION`, `CONTINUWUITY_DATABASE_PATH`, `CONTINUWUITY_DB_POOL_AFFINITY`, `CONTINUWUITY_DB_POOL_WORKERS`, `CONTINUWUITY_DB_POOL_WORKERS_LIMIT`, `CONTINUWUITY_PORT`, `CONTINUWUITY_REGISTRATION_TOKEN`, `CONTINUWUITY_ROCKSDB_PARALLELISM_THREADS`, `CONTINUWUITY_SENDER_WORKERS`, `CONTINUWUITY_SERVER_NAME`, `CONTINUWUITY_WELL_KNOWN__CLIENT`, `CONTINUWUITY_WELL_KNOWN__SERVER`, `MATRIX_BOOTSTRAP_TOKEN`, `MATRIX_USER_SECRET`, `PORT`, `TOKIO_WORKER_THREADS`.

Здесь записаны только имена, не значения.

## Что уже скопировано в GitHub (обновлено 27 декабря)

В репозиторий `kesoidik/berserk-market-recovery` перенесены из `kesoidik/fffast-`:

- SQLite-снимок Berserk Market от 26 декабря и два сопутствующих файла: `recovery-data/berserk-recovery-cli/`.
- 100 файлов Matrix / Continuwuity backup: `recovery-data/continuwuity-backup-20261226/`.
- Все 103 исходных файла сверены с копиями: Git SHA и размеры совпали.
- `recovery-data/IMPORT-SOURCE.txt` описывает источник.

Это не означает, что весь текущий том `/data` или весь активный том `/var/lib/continuwuity` скопирован целиком. В репозитории лежат найденные снимок SQLite и архив Matrix от 26 декабря.

## Что ещё не скопировано

- Полное содержимое live volume Berserk Market `/data`.
- Полное актуальное содержимое live volume Continuwuity `/var/lib/continuwuity` сверх имеющегося backup.
- Фактические значения Railway variables, файл `.env`, пароли, ключи и токены.

## Состояние Railway backup и object storage на 26 декабря

- Railway buckets: отсутствовали.
- Ручные/запланированные Railway backups для `dkdkf`: 0.
- Ручные/запланированные Railway backups для `Continuwuity`: 0.
- Backup schedules: отсутствовали.
- В рамках текущего GitHub-переноса новые Railway backup jobs не запускались.

## Важное для восстановления

Нельзя генерировать новые значения вместо существующих секретов, особенно `TOTP_ENCRYPTION_KEY`, SMTP/API secrets и Matrix tokens. Изменение ключей может сделать существующие зашифрованные данные нечитаемыми или нарушить работу интеграций.

## Изменения production

В рамках переноса из GitHub:
- сайт и Matrix не перезапускались и не деплоились;
- Railway volumes не создавались, не удалялись, не отсоединялись и не изменялись;
- переменные окружения не изменялись.
