# Server

Collects unread articles from FreshRSS, keeps the queue, takes in packages from the night worker and serves them to the phone. The design is in [`docs/design.md`](../docs/design.md).

The one thing it changes in FreshRSS is to mark read what was finished, skipped or removed on the phone. Starred articles are never touched.

## Running it

Only Docker is needed.

```sh
docker compose run --rm app bin/rails test
docker compose run --rm app bin/rubocop
docker compose up web        # http://localhost:3010
script/smoke-test            # builds the production image and starts it
```

## Settings

| Variable | For |
|---|---|
| `FRESHRSS_URL`, `FRESHRSS_USER`, `FRESHRSS_API_PASSWORD` | FreshRSS. The password is the API password, not the login one |
| `WORKER_TOKEN`, `APP_TOKEN` | One for the night worker, one for the phone. At least 32 characters each, and different |
| `DATABASE_HOST`, `DATABASE_USERNAME`, `DATABASE_PASSWORD` | Postgres. It makes two databases, so the user must be allowed to |
| `SECRET_KEY_BASE` | Rails needs one |
| `PACKAGE_ROOT` | Where audio and images are kept. `/data/packages` in the image |
| `DAILY_AUDIO_MINUTES` (90), `QUEUE_DAYS` (3) | How much to keep ready |

The sources, their briefs and the interest profile are personal, so they're loaded from a file kept out of git, in the form of [`config/settings.example.yml`](config/settings.example.yml):

```sh
script/load-settings settings.yml     # through the API, with RSSCAST_URL and WORKER_TOKEN set
bin/rails settings:load < settings.yml   # or on the server itself
```

The file is the whole list: a source it leaves out is switched off.

## The API

Each request needs `Authorization: Bearer <token>`. Neither token can use the other's part.

**Worker**

| Request | Does |
|---|---|
| `POST /api/worker/runs` `{version}` | Starts a night. A run still marked as running is taken to have died |
| `PUT /api/worker/settings` | Replaces the sources and profile with the YAML in the body |
| `GET /api/worker/candidates` | The profile, how much audio is needed, and what to choose from |
| `POST /api/worker/runs/:run/selection` `{prompt_version, model, answers}` | Records Claude's whole answer and reorders the queue. Each answer is `{article_id, fits, rank, description, reason}`: a rank for everything that fits, none for the rest |
| `GET /api/worker/articles/:id` | One article's HTML |
| `PUT /api/worker/runs/:run/packages/:uuid` | Multipart: `article_id`, `manifest`, `audio`, `images[]`. All or nothing, and safe to repeat. The worker makes up the UUID, which is also the manifest's `id` |
| `POST /api/worker/runs/:run/finish` `{status, error, skipped}` | `finished` or `failed`. `skipped` lists `{article_id, reason}` for those that couldn't be voiced |

**App**

| Request | Does |
|---|---|
| `GET /api/app/queue` | The queue in order, with each file's size and SHA-256 |
| `POST /api/app/events` `{events}` | What was heard. Each is `{id, kind, package_id, at, position_ms}`, with kind `finished`, `skipped` or `removed` (which says nothing about taste), and an id the phone makes up. Any of them takes the post out of the queue. The answer lists as `unknown` any whose package is gone |
| `GET /api/app/packages/:id/manifest` | A manifest |
| `GET /api/app/packages/:id/files/:name` | Audio or an image. Supports ranges, so downloads can resume |

**Either:** `GET /api/version`. **No token:** `GET /up` (it's running), `GET /ready` (it can reach its databases and storage).

## When something breaks

A problem that needs someone is one log line, `[Alert] <key>: <message>`, for the cluster to match:

| Key | Means |
|---|---|
| `night-run-missing` | At 04:50, no run had finished |
| `queue-low` | At 04:50, the queue held less than a day's audio |
| `collection-stale` | At 04:50, nothing had been collected for three hours |
| `collection-failing` | Three hourly collections in a row failed |
| `mark-read-failing` | Something heard over three hours ago still couldn't be marked read |
| `source-missing` | FreshRSS has no such category or feed, perhaps because it was renamed |

If the server itself is down it can't log anything, so the cluster's own checks have to cover that.
