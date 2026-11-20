# Detecting contract changes by stack

Patterns to bucket files and spot changes. Grep the diff (`git diff $base...HEAD -- <path>`) for these.

## API routes

| Stack | Where | Signals in diff |
| --- | --- | --- |
| FastAPI | `routers/`, `api/`, `main.py` | `@router.get/post/put/patch/delete`, `APIRouter(prefix=`, `Depends(` (auth), `status_code=`, `response_model=` |
| Flask | `views/`, `routes/`, blueprints | `@app.route`, `@bp.route`, `methods=[` |
| Django / DRF | `urls.py`, `views.py`, `viewsets.py` | `path(`, `re_path(`, `router.register`, `@action`, `permission_classes` |
| Express / Koa | `routes/`, `controllers/` | `router.get(`, `app.post(`, middleware lists |
| NestJS | `*.controller.ts` | `@Controller(`, `@Get(`, `@Post(`, `@UseGuards(` |
| Hono / Elysia | `routes/`, `index.ts` | `app.get(`, `.route(` |
| Go (net/http, chi, gin, echo) | `handlers/`, `routes.go` | `HandleFunc(`, `r.Get(`, `r.POST(`, `e.GET(` |
| Spring | `*Controller.java/kt` | `@GetMapping`, `@PostMapping`, `@RequestMapping`, `@PreAuthorize` |
| Rails | `config/routes.rb`, `app/controllers/` | `resources`, `get '...'`, `before_action` |
| gRPC | `*.proto` | `rpc `, `service ` |
| GraphQL | `*.graphql`, resolvers | `type Query`, `type Mutation`, `@Resolver` |
| OpenAPI | `openapi.yaml/json` | `paths:` keys |

Route path often lives far from the handler (prefix in router mount). Resolve full path: grep for `include_router`, `app.use('/prefix'`, `@Controller('prefix')`, `Group("/prefix")`.

## Payloads / DTOs

| Stack | Signals |
| --- | --- |
| Pydantic | `class X(BaseModel)`, `Field(`, `Optional[`, `= None`, `model_config`, validators |
| Django REST | `serializers.Serializer`, `fields = [`, `read_only_fields` |
| Zod | `z.object(`, `.optional()`, `.default(`, `z.enum(` |
| class-validator (Nest) | `@IsString()`, `@IsOptional()`, DTO classes |
| TS types | `interface XRequest`, `type XResponse` |
| Go | struct tags `json:"field,omitempty"`, `binding:"required"` |
| Java/Kotlin | records/data classes, `@JsonProperty`, `@NotNull` |
| Protobuf | `message X {`, field numbers (reused number = breaking) |

Breaking payload changes: removed field, renamed field, type change, optional → required on request, required → optional on response, enum value removed, changed default, changed units/format (cents↔dollars, date format, timezone), proto field number reuse.

## Data schema

| Stack | Where | Signals |
| --- | --- | --- |
| Alembic | `alembic/versions/`, `migrations/versions/` | `op.add_column`, `op.drop_column`, `op.alter_column`, `op.create_index`, `op.create_table`, `downgrade()` |
| Django | `*/migrations/00*.py` | `AddField`, `RemoveField`, `AlterField`, `RunPython` |
| Prisma | `schema.prisma`, `prisma/migrations/*/migration.sql` | `model X {`, `@relation`, `@unique`, `@@index` |
| TypeORM / MikroORM | `migrations/*.ts`, `*.entity.ts` | `queryRunner.query(`, `@Column(`, `@ManyToOne` |
| Drizzle | `schema.ts`, `drizzle/*.sql` | `pgTable(`, `.references(` |
| Knex | `migrations/*.js` | `table.string(`, `dropColumn` |
| Rails | `db/migrate/`, `db/schema.rb` | `add_column`, `remove_column`, `change_column` |
| Go | `migrations/*.sql` (goose, migrate) | `-- +goose Up`, raw DDL |
| SQLAlchemy models | `models/` | `Column(`, `mapped_column(`, `relationship(` |
| Raw SQL | `*.sql` | `ALTER TABLE`, `CREATE INDEX`, `DROP` |

Migration risk checklist:
- `NOT NULL` added to existing column without default → fails or locks on big tables.
- Column type change → table rewrite in Postgres for many types.
- Index created without `CONCURRENTLY` (Postgres) → write lock.
- `DROP COLUMN` / `DROP TABLE` → irreversible; old code still deployed may read it.
- Data backfill inside migration → long transaction.
- Missing or empty `downgrade()` / down migration.
- Enum type alteration in Postgres.
- Foreign key added on large table → validation scan (`NOT VALID` + `VALIDATE` is safer).

## Async: workers, queues, events, cron

| Stack | Signals |
| --- | --- |
| Celery | `@app.task`, `@shared_task`, `apply_async`, `beat_schedule`, `autoretry_for`, `acks_late` |
| RQ / Dramatiq / Arq | `@job`, `@dramatiq.actor`, `enqueue(` |
| BullMQ | `new Queue(`, `new Worker(`, `queue.add(`, `repeat: { pattern` |
| SQS / SNS | `send_message`, `receive_message`, `publish(`, queue URLs/ARNs |
| Kafka | `producer.send`, `consumer.subscribe`, topic names, `group_id` |
| NATS | `publish(`, `subscribe(`, subjects, JetStream streams/consumers |
| RabbitMQ | `basic_publish`, `queue_declare`, routing keys |
| Temporal | `@workflow.defn`, `@activity.defn`, `workflow.execute_activity` |
| Dagster / Airflow | `@asset`, `@op`, `@job`, `ScheduleDefinition`, `DAG(`, `schedule_interval` |
| Cron | `crontab`, `schedule:` in k8s CronJob / serverless yaml |
| Cloudflare | `queues`, `scheduled(`, `triggers.crons` in `wrangler.toml` |

Check: payload shape, topic/subject/queue name, consumer group, retry count/backoff, DLQ, idempotency key, ordering, visibility timeout, concurrency, schedule.

## Core logic worth flagging

Grep added/removed lines for: `permission`, `authorize`, `is_admin`, `role`, `tenant`, `org_id`, `amount`, `price`, `balance`, `Decimal`, `round`, `transaction`, `atomic`, `lock`, `select_for_update`, `retry`, `idempot`, `timeout`, `except`, `catch`, `status =`, `state`, `cache`, `ttl`, `delete(`, `soft_delete`, `now()`, `utc`, `timezone`.

Removed lines matter as much as added: a deleted `if not user.can(...)` is the most important line in a PR.

## Config / ops

- Env vars: `os.environ`, `os.getenv`, `process.env.`, `Settings(BaseSettings)`, `.env.example`, k8s/compose `env:`.
- Feature flags: flag client calls, flag names.
- Infra: `Dockerfile`, `docker-compose*`, `*.tf`, `sst.config.ts`, `wrangler.toml`, Helm charts, CI workflows.
- Deps: `pyproject.toml`, `requirements*.txt`, `package.json`, `go.mod` — note major version bumps and new deps, ignore lockfile churn.
