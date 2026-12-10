# Which database, and why

**Recommendation: PostgreSQL, hosted on Supabase (Mumbai region `ap-south-1`).**
Start on the Free plan while you test; move to Pro ($25/month) before real use.

## Why PostgreSQL

| Need from the spec | How Postgres covers it |
|---|---|
| 2.5–3 lakh contacts, instant lists | Measured on this schema: 3,03,260 contacts take **86 MB** including indexes. Search, filter and paging returned in **0.16–0.42 s** through the API on a small machine. |
| Search by name / mobile / village | `pg_trgm` trigram index makes `ILIKE '%ram%'` fast on names; B-tree on mobile. |
| District > City > Tehsil > Village scoping | Each area stores its ancestor ids (`bigint[]` with a GIN index), so "everything inside Bulandshahr" is one indexed lookup. Admins and employees are limited to their subtree on every query. |
| Birthday / anniversary lists | Generated `month*100+day` columns with partial indexes; "birthdays this week" is an index scan. |
| Complaints, tasks, follow-ups, performance | Relational data with joins and monthly aggregates: exactly what SQL is good at. A document DB (Firebase/MongoDB) would need denormalised copies and is harder to report on. |
| Exports, imports, saved filters | Plain SQL with `COPY`-style batching; saved filters are JSON (`jsonb`). |
| No lock-in | Standard Postgres. The API runs unchanged on Neon, AWS RDS, DigitalOcean or a VPS. |

## Why Supabase for hosting

* **Postgres + file storage in one place.** Development-work and event photos go to Supabase Storage (already wired in `backend/src/lib/storage.ts`).
* **India region** (Mumbai) for low latency from UP.
* **Cost:** Free plan gives 500 MB database and 1 GB files, so the whole 3 lakh dataset fits about 5 times over. But free projects pause after a week of no activity and have no automatic backups, so for production use **Pro: $25/month** (8 GB disk, 100 GB files, daily backups kept 7 days).

## Total running cost (approx.)

| Piece | Option | Cost |
|---|---|---|
| Database + photos | Supabase Pro | $25 / month |
| API server | Render web service, 512 MB | $7 / month (free tier exists but sleeps when idle, so the app's first request is slow) |
| WhatsApp reminders | Meta WhatsApp Cloud API | Per message, per Meta's India rates |
| **Total** | | **about $32 / month (~₹2,700)** plus WhatsApp messages |

Cheaper alternative if budget is tight: Neon Postgres (free tier, scales to zero) + Render free tier: $0, but with cold starts and no photo storage (photos would need another service). The code works with it unchanged: set `DATABASE_URL` and `DATABASE_SSL=true`.

Sources: [Supabase pricing](https://supabase.com/pricing), [Render pricing](https://render.com/pricing).
