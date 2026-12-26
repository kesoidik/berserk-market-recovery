# Berserk Market — инвентарь production Railway

Дата проверки: 26 декабря 2026 года  
Назначение: сведения для восстановления инфраструктуры. Это НЕ копия содержимого томов.

## Project и environment

- Project name: `giving-embrace`
- Project ID: `b28dd319-b690-4e59-af4f-814d1d2354d2`
- Environment: `production`
- Environment ID: `d752e469-f327-452e-a414-77f5df02847c`
- Region обоих сервисов: `iad`
- Staged changes: отсутствуют.

## Сервис Berserk Market

- Name: `dkdkf`
- Service ID: `9aada62f-3a1a-4bb9-a99e-5387faef1848`
- Source repository: `kesoidik/dkdkf`
- Start command: `node server.js`
- Healthcheck path: `/api/health`
- Public domain: `dkdkf-production-3190a98f.up.railway.app`
- Latest deployment ID: `e05b64f6-27ea-488d-a025-b9af6e9f82e5`
- Latest deployment: `SUCCESS`, created `2026-12-25T09:51:02.737Z`
- Volume name: `berserk-market-data`
- Volume ID: `7750e3b6-2c37-4cd2-914b-1d3bc993e4ac`
- Volume size: 500 MB
- Mount path: `/data`

### Имена Railway variables (значения намеренно не записаны)

`APP_BASE_URL`, `BM_DATA_DIR`, `BREVO_API_KEY`, `HOST`, `MAIL_FROM`, `MATRIX_BASE_URL`, `MATRIX_BOOTSTRAP_TOKEN`, `MATRIX_REGISTRATION_TOKEN`, `MATRIX_SERVER_NAME`, `MATRIX_USER_SECRET`, `OWNER_EMAIL`, `SMTP_HOST`, `SMTP_PASS`, `SMTP_PORT`, `SMTP_SECURE`, `SMTP_USER`, `TOTP_ENCRYPTION_KEY`.

Наличие имени означает, что переменная настроена; её фактическое значение в текущем OAuth-подключении не раскрывается. Секреты не выгружались.

## Сервис Matrix / Continuwuity

- Name: `Continuwuity`
- Service ID: `335a4d14-1beb-4b06-b000-8efc657155b8`
- Container image: `ghcr.io/continuwuity/continuwuity:v26.11.1`
- Public domain: `continuwuity-production-58b55598.up.railway.app`
- Latest deployment ID: `4209dca8-eb00-4d0e-a249-4c839dfe1289`
- Latest deployment: `SUCCESS`, created `2026-12-25T08:32:55.204Z`
- Volume name: `continuwuity-volume`
- Volume ID: `030de6c8-3208-4e72-a4e2-9f8f82fcc36d`
- Volume size: 500 MB
- Mount path: `/var/lib/continuwuity`

### Имена Railway variables (значения намеренно не записаны)

`CONTINUWUITY_ADDRESS`, `CONTINUWUITY_ALLOW_ENCRYPTION`, `CONTINUWUITY_ALLOW_FEDERATION`, `CONTINUWUITY_ALLOW_REGISTRATION`, `CONTINUWUITY_DATABASE_PATH`, `CONTINUWUITY_DB_POOL_AFFINITY`, `CONTINUWUITY_DB_POOL_WORKERS`, `CONTINUWUITY_DB_POOL_WORKERS_LIMIT`, `CONTINUWUITY_PORT`, `CONTINUWUITY_REGISTRATION_TOKEN`, `CONTINUWUITY_ROCKSDB_PARALLELISM_THREADS`, `CONTINUWUITY_SENDER_WORKERS`, `CONTINUWUITY_SERVER_NAME`, `CONTINUWUITY_WELL_KNOWN__CLIENT`, `CONTINUWUITY_WELL_KNOWN__SERVER`, `MATRIX_BOOTSTRAP_TOKEN`, `MATRIX_USER_SECRET`, `PORT`, `TOKIO_WORKER_THREADS`.

## Состояние backup и object storage

- Railway buckets: отсутствуют.
- Ручные/запланированные Railway backups для `dkdkf`: 0.
- Ручные/запланированные Railway backups для `Continuwuity`: 0.
- Backup schedules: отсутствуют.
- Ручные volume backups доступны на Railway Pro и расходуют quota; тариф/квота не были доступны для подтверждения через подключение. Backup jobs не запускались.

## Не скопировано

Этот файл сохраняет только метаданные конфигурации. Он не содержит:
- SQLite базы, WAL/SHM и пользовательских файлов сайта;
- RocksDB/Matrix базы и вложений;
- фактических значений переменных, паролей, ключей и токенов;
- аккаунтов, заказов, балансов, товаров или сообщений.

## Что важно сохранить отдельно

При восстановлении нельзя генерировать новые значения вместо существующих секретов, особенно `TOTP_ENCRYPTION_KEY`, SMTP/API secrets и Matrix tokens. Изменение ключей может сделать существующие зашифрованные данные нечитаемыми или нарушить работу интеграций.
