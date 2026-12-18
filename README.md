# Voter CRM

Constituency office CRM for Uttar Pradesh, organised as **District → Tehsil → Village**: contacts (voters), villages, complaints, employee tasks and performance, meetings, development work, officials directory, reminders and reports. Bilingual (English / हिन्दी), light and dark mode.

```
backend/   Node.js 22 + TypeScript + Fastify REST API on PostgreSQL
app/       Flutter (GetX) mobile app for Android / iOS
docs/      DATABASE.md (database choice and costs), screenshots/
```

## Roles

| Role | Sees |
|---|---|
| Super admin | Everything; adds districts, tehsils, villages and admins; can export |
| Admin | Everything inside their area (a district or a tehsil); adds tehsils/villages and employees there; export only if a super admin allows it |
| Employee | A simplified app: only their own tasks, assigned complaints, and contacts linked to that work or that they added. No access to the full database. |

## What is in it (spec mapping)

| Spec section | Done |
|---|---|
| 1. Centralised database & filters | Contacts with name, father, gender, DOB/age, anniversary, mobile, address, booth, voter no., status, tags. Search by name/mobile/voter no.; filters for one or more areas at any level (ticked in a District → Tehsil → Village browser), gender, age range, status, booth, birthday/anniversary (today/7/31 days), has mobile, has open complaint. Saved lists. CSV export (permissioned, formula-injection safe). Excel/CSV import with English or Hindi headers, per-row errors, upsert by voter no. Export and import carry `district`, `tehsil` and `village` columns; a tehsil or village named in a row that doesn't exist yet is created in the right district (inside the importer's own area), and an admin's file may leave out their own district. |
| 2. Village management | Village directory and profile: contacts, gender split, complaints by status, completed / ongoing / proposed work, meeting history. Areas tab: open a district to add its tehsils, open a tehsil to add its villages (paste many at once, one per line); rename or delete from the ⋮ menu. Village search across your area. |
| 3. Complaints | Register (linked to contact + village), assign, department, authority, priority, due date, status Open → In progress → Resolved → Closed (resolution notes required), follow-up history, escalation to officials. |
| 4. Tasks & performance | Assign tasks; overdue tasks cannot be completed without a reason for the delay; monthly employee report (assigned, completed, pending, follow-ups, missed, completion rate) with previous-month comparison. |
| Development work | Per village, with budget, department, photos (upload). |
| 5. Reminders | Daily 8 AM IST job: pending complaints, follow-ups due, overdue tasks, tomorrow's meetings, birthdays & anniversaries, weekly summary (Mondays), fortnightly check-in. In-app notifications plus WhatsApp copies when a WhatsApp Cloud API number is configured. |
| 6. Employee app | Separate home: my tasks, today, overdue, complaints, follow-ups, completed, notifications. |
| 7. Calling | Call from the app, then log outcome/duration/notes; optional follow-up creates a task; history on the contact. |
| 8. Events & meetings | Calendar, village meetings/events, invite a whole village, attendance. WhatsApp reminder to invitees the day before. |
| 10. Reports | Dashboard, 30-day summary, complaints by category, top villages, performance. |
| 11. Officials directory | CM, DM, SDM, SSP/SP, CEO and others, verified flag, escalations count. |
| 12. QR selfie photo matching | **Not built.** The spec itself asks for a separate feasibility check and explicit biometric consent first. |

## Run it locally

Needs Node 22+, PostgreSQL 15+ and Flutter 3.38+.

```bash
# 1. API
cd backend
cp .env.example .env            # set DATABASE_URL
npm install
npm run seed -- --demo          # creates tables, 75 UP districts, demo data
npm run dev                     # http://localhost:8080/health

# demo logins: super@example.com / ChangeMe@123
#              admin@example.com / Admin@123      (Bulandshahr admin)
#              rohit@example.com / Employee@123   (employee)

npm test                        # 15 integration tests (use an EMPTY test database: they reset it)

# 2. App (Android emulator reaches your PC at 10.0.2.2)
cd ../app
flutter pub get
flutter run --dart-define=API_URL=http://10.0.2.2:8080
```

The server address can also be changed from the login screen (server icon, top left).

## Deploy

1. **Database:** create a Supabase project in the Mumbai region. Copy the connection string (Session pooler) into `DATABASE_URL`, set `DATABASE_SSL=true`. For photos, create a public Storage bucket `photos` and set `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY`.
2. **API:** push this folder to GitHub and create a Render Blueprint from `render.yaml` (or run `backend/Dockerfile` anywhere). Migrations run automatically on start.
3. **First admin:** run `npm run seed` once with `SEED_ADMIN_EMAIL` / `SEED_ADMIN_PASSWORD` set (without `--demo`), then change the password in the app.
4. **App:** `flutter build apk --release --dart-define=API_URL=https://<your-api>.onrender.com`. For the Play Store, set up signing (see Flutter docs) and change `applicationId` in `app/android/app/build.gradle.kts`.
5. **Reminders:** run in the API by default. If you run more than one API instance it is still safe (a DB lock makes it run once a day). Alternatively set `RUN_SCHEDULER=false` and call `POST /jobs/daily` with header `x-cron-secret` from any cron.
6. **WhatsApp:** create a WhatsApp Business number in Meta, get an approved template with one body variable, and set the `WHATSAPP_*` variables.

## Upgrading an existing database

Migrations run automatically when the API starts. `003_three_level_hierarchy.sql` converts the old District > City > Tehsil > Village tree into District > Tehsil > Village: a "city" that holds tehsils is removed and its tehsils move up under the district (same-name tehsils/villages are merged, with their contacts, complaints and users re-pointed). Areas added from the old app (district > "tehsil" > "village") already have the right shape and keep it. Take a Supabase backup before deploying, as with any migration.

## API overview

All routes are under `/api` and need `Authorization: Bearer <token>` except login.

```
POST /auth/login  GET|PATCH /auth/me  POST /auth/password
GET|POST /users  PATCH /users/:id
GET /areas?parent_id  GET /areas/search  GET|PATCH|DELETE /areas/:id  POST /areas/bulk
GET /contacts (filters, paging)  GET /contacts/summary  GET /contacts/export  POST /contacts/import
GET|PATCH|DELETE /contacts/:id  POST /contacts  GET|POST /filters  DELETE /filters/:id
GET /villages  GET /villages/:id  GET|POST /works  PATCH|DELETE /works/:id  POST /uploads
GET|POST /events  GET|PATCH|DELETE /events/:id  POST /events/:id/participants  PUT /events/:id/attendance
GET|POST /complaints  GET|PATCH /complaints/:id  POST /complaints/:id/updates  POST /complaints/:id/escalate
GET|POST /tasks  PATCH|DELETE /tasks/:id   GET|POST /calls
GET|POST /authorities  PATCH|DELETE /authorities/:id
GET /notifications  POST /notifications/:id/read  POST /notifications/read-all
GET /dashboard  GET /reports/performance?month=YYYY-MM  GET /reports/delayed  GET /reports/summary  GET /activity
```

## Notes

* Passwords are bcrypt-hashed; tokens are JWTs (7 days). Access rules are enforced in the API on every query, not in the app.
* `exceljs` (used for .xlsx import) currently carries moderate `npm audit` advisories in its zip dependencies; it is only used on uploads from signed-in admins.
* Your old APK talked to `voter-backend-y5n6.onrender.com`; this app uses the new API instead.
