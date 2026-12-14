**Start here:** [How the BASA code works](docs/guides/BASA_How_the_code_works.pdf) · Why BASA does it this way: [CRLA](docs/guides/BASA_CRLA.pdf) · [Phil-IRI](docs/guides/BASA_Phil-IRI.pdf) · [ARAL](docs/guides/BASA_ARAL.pdf) (the `.html` beside each PDF is its source)

**Frontend UI status & checklist:** [Frontend Handoff & Current Status](docs/handoff/README.md#current-ui-status-branch-don) · [Screen Checklist](docs/handoff/checklist.md) (core UI rows 1–58 implemented on branch `don`, including recent redesigns for Schools, Sections, Learners, CRLA by section, CRLA thresholds, Scoresheet export, and Scoresheet import).

# BASA — Backend Setup Guide

This covers standing up the backend (users, schools, roster, CRLA, Phil-IRI,
ARAL) for a **new deployment** and bootstrapping its first superadmin. It assumes a fresh Supabase project —
cloud or self-hosted LAN — with nothing configured yet.

This backend is multi-school capable by design: one Supabase project can
host many schools (a shared regional deployment), or you can run one
project per school if a region prefers full isolation — nothing about the
schema or app forces either choice.

> **⚠ Hard requirement: keep the database and every device on the same BASA
> release.** Each release is an app version plus the migrations it needs. A
> school or division that hosts its own database must apply a release's
> migrations when it installs that app version, and update every device when
> the release notes say so. Running mixed versions makes pulls fail, refuses
> work entered on outdated devices, or has outdated devices work by old rules.
> See *Keeping BASA up to date* below before going live.

> **Schema status (2026-10-18).** The whole database schema is one file,
> `supabase/migrations/20261018040000_baseline.sql`, generated from the live
> project and checked to rebuild it exactly. The 29 older migrations it
> replaces are kept in `supabase/migrations_archive/` as history only; they
> cannot build a new database. Content (regions, check-in tools, IRIP targets,
> Phil-IRI passages) comes from `supabase/seeds/`.

## 1. Provision the backend

Create a new Supabase cloud project (supabase.com) or stand up a
self-hosted LAN instance. Note its **URL** and **anon key**.

## 2. Apply the schema

### 2a. Baseline

Run `supabase/migrations/20261018040000_baseline.sql` in the new project's SQL
editor (or `supabase db push` from a linked project). It creates every table,
view, function, trigger and RLS policy BASA uses. It is idempotent, so running
it twice does no harm. The API grants come last, from `20261025010000` in 2b:
until it runs, a project created after 2026-10-30 refuses every table.

An **existing** project that already has this schema (the original BASA
project) runs nothing here.

### 2b. Newer migrations

Run every file in `supabase/migrations/` that is **newer** than the baseline,
in filename order (the timestamps sort them). As of 2026-11-14 they are
`20261018050000` (ARAL readability log), `20261019010000` and `20261019020000`
(SRP classes), `20261019030000` (assessment calendar), `20261019040000`
(report settings), `20261019050000` (calendar round pairing),
`20261019060000` (ARAL idle session days; app update required: no) and
`20261020010000` (migrations ledger `basa_migrations`, for the version check at
sign-in; app update required: no) and `20261020020000` (sync uploads: upload,
review and apply of device work; app update required: **yes**, apply only when
every device has synced and every upload is decided) and `20261021010000`
(sync follow-up updates, so work completed or exited offline keeps its status;
app update required: **yes**, same rule) and `20261023010000` (restores the ARAL
roster rules of piece A1c that never reached the cloud: the 15-learner cap per
section, which reactivation needed, and the Foundational program; app update
required: no) and `20261023020000` (CRLA Part 2 words read follow the CRLA2
scoresheet, story words - miscues, when the story is known; app update
required: **yes**, apply only when every device has synced and every upload is
decided) and `20261023030000` (ARAL Key Stage 1 follows DepEd Memorandum 064
s. 2025: the new exit reason "classroom support" and the school switch
`ks1_extended`; app update required: **yes**, same rule) and `20261023040000`
(ARAL classes: 15 active learners per class, one program and grade band,
sessions per class, teacher referrals; removes `aral_enrollments.tutor_id`,
the 15-per-section cap and `aral_tutor_settings`; existing ARAL learners wait
for a class; app update required: **yes**, same rule) and `20261024010000`
(ARAL class home grade: every class has a grade 1-10 and one program or mixed
programs; the grade band is removed and grades are no longer checked by the
database (the app asks the coordinator to confirm a learner of another grade);
app update required: **yes**, same rule) and `20261024020000` (repair:
uploaded ARAL sessions were refused by the sessions read policy; app update
required: no) and `20261024030000` (a duplicate ARAL class name is refused
with a readable message naming the class; app update required: no) and
`20261024040000` (a class tutor assesses their class learners only in that
school year and school, and marks attendance in a class session only for that
class's learners; app update required: no) and `20261024050000` (an upload is
checked against the 15-learner class cap and one session per class per date
as a whole, so offline swaps of places or dates apply; app update required:
no) and `20261025010000` (explicit Data API grants on every table, view and
sequence: since 2026-10-30 Supabase no longer grants new tables to the API
roles, so a database built from these files refuses every table without it;
anon keeps only the failed sign-in log; app update required: no),
`20261029010000` (Phil-IRI word recognition bands from DepEd: Non-Reader
<= 35%, a new Struggling level 36-55%, Frustration 56-89%, and profiles from
Table 8; saved non-reader cut-offs are removed; app update required: **yes**,
apply only when every device has synced and every upload is decided) and
`20261109010000` (Phil-IRI import: imported sessions marked by an admin or
coordinator, miscues without a word position, the workbook's correct count,
and the one-time workbook import lock `phil_iri_workbook_imports`, synced;
app update required: **yes**, same rule) and `20261109020000` (Phil-IRI rules
update: comprehension gets a Struggling level, <= 40%; "not assessed" labels
and who counts as assessed change in the app; app update required: **yes**,
same rule) and `20261110010000` (report setting `no_comprehension_counts_FLT`,
true/false, off by default: a Phil-IRI reading from a collection without
comprehension questions, such as the FLT, counts as assessed; app update
required: no) and `20261110020000` (Phil-IRI readings imported from the
workbook without a passage, shown as "Untitled", with a typed word count and
comprehension total; imported readings may have comprehension only; app
update required: **yes**, same rule) and `20261110030000` (Phil-IRI: any
grade-level passage may be read in any round; a passage's test type is only
a label; app update required: **yes**, same rule) and `20261112010000`
(SF1 leavers: a learner's enrollment can be archived as transferred out or
dropped out, restored, and later anonymized, only through server functions;
the section move history `enrollment_moves` and each section's last imported
LRN set `sf1_last_imports`; report setting `archive_keep_months`; app update
required: **yes**, same rule) and `20261112020000` (SF1 leavers, part 2: a
learner moves to another section of the same grade with this school year's
CRLA, Phil-IRI and GST records, finalized rounds included; restoring into
another section moves too; the old section's tutor can still upload work
done before the move, and the upload puts it in the new section and says so
in its note; an archived learner's records stop an upload; the upload's
shape check is back in `sync_apply`; app update required: **yes**, same
rule) and `20261113010000` (SF1 leavers fixes: a device can see which of its
new records belong to an archived learner and drop them with `sync-resolve
<table> <key> server`; anonymizing also clears the archive note and closes the
learner's pending import conflicts; an anonymized learner can't be enrolled
again; app update required: no) and `20261113020000` (SF1 leavers, same-server
transfer: `resolve-conflict <id> update` moves a learner archived at
another school (a learner still active there: the superadmin only) into this
school's section of the same grade if the SF1's name and birth date match, keeps
that school's records of the year there and writes a transfer line in the
learner history; only the server functions change a learner's section; a
tutor's view of an archived learner is this school year's; app update
required: **yes**, same rule) and `20261114010000` (report settings: six
switches for which Phil-IRI values a list shows, carried or actual
(`values_aral`, `values_bosy_masterlist`, `values_form2b`, `values_srp`,
`values_learner_pages`, `values_ranking`; console `value-sources`,
`value-source-set`); app update required: no) and `20261118010000` (ARAL memo
settings: class size, session rules, basis round, check-in sessions and IRIP
length as school settings, today's values by default; console `aral-setting`,
`aral-setting-set`; app update required: **yes**, apply only when every device
has synced and every upload is decided) and `20261118020000` (the server's
ARAL setting reader leaves the API: `aral_setting` moves to `basa_private`;
app update required: no) and `20261118030000` (ARAL memo, people: section
advisers, tutor type and class session type; an adviser does not tutor their
own learners and daily tutor limits (an internal tutor's sessions, an external
tutor's minutes), as school settings, off by default; app update required:
**yes**, apply only when every device has synced and every upload is decided)
and `20261119010000` (ARAL memo review: the adviser rule on placement is
checked at the end of an upload, so an offline tutor change followed by
placing the old tutor's advisees uploads; on the same day the daily tutor
limits check only a longer session; app update required: no) and
`20261125010000` (faster reads of the CRLA and Phil-IRI assessments and their
parts: the same rows for every user, checked once per query instead of once
per row, so a pull no longer times out; app update required: no) and
`20261125020000` (the same reads, with each assessment part looking up its
own session, so applying an upload no longer times out; app update required:
no) and `20261125030000` (applying an upload may take up to 60 s instead of
8 s, so a whole section's round can be approved at once; app update required:
no) and `20261126010000` (a Phil-IRI reading can be timed in BASA: start, pause,
resume, stop and restart are kept as the reading's timing log, and an upload
whose time doesn't match its timer is refused; app update required: **yes**) and
`20261126020000` (faster reads of ARAL, learners, sections, the assessment
headers, content and settings: the same rows for every user, checked once per
query instead of once per row, so a pull after a school year of ARAL no longer
times out; app update required: no) and `20261126030000` (the reading timer can
be restarted after the device clock jumped back, and taps need an in-progress
session; app update required: no) and `20261127010000` (digitized CRLA: the
forms' Part 1 items, story texts and questions, and an attempt marked in BASA
item by item and word by word with its timer, an upload whose totals don't
match its marks is refused; app update required: **yes**; then load
`supabase/seeds/crla_content_region10.sql`).
Each is idempotent.
Do **not** run
`supabase/migrations_archive/`.

**Rule for every new migration:** its header says `App update required on all
devices: yes/no`, and its **last statement** records it in the ledger, with the
same yes/no:

```sql
insert into public.basa_migrations (id, name, app_update_required)
values ('<id>', '<name>', <true|false>) on conflict (id) do nothing;
```

A migration marked **yes** also says, in its header, `Apply only when all work
is finalized: every device synced, every upload decided (README "Keeping BASA
up to date")`, and its line in the list above says the same.

A migration that creates a table or view also **grants it** in the same file
(select, insert, update, delete to `authenticated` and `service_role`, select
only for a view; nothing to `anon`): Supabase no longer does it automatically
(2026-10-30). `flutter test` fails on a newer migration that forgets
(`test/supabase/migration_grants_test.dart`).

The same commit adds `'<id>': '<name>'` to `lib/core/release.dart`. Without the
ledger row, every app built with that migration refuses to sign in to the
database ("the database is older than this BASA app").

### 2c. Seeds (content)

Run in the SQL editor, in this order (each is idempotent; `supabase db reset`
also loads them, see `supabase/config.toml`):

1. `supabase/seeds/regions.sql` — the 18 Philippine regions (`schools.region_id`)
2. `supabase/seeds/aral_checkin_tools.sql` — ARAL check-in assessment tools
3. `supabase/seeds/aral_irip_targets.sql` — IRIP weekly reading targets
4. `supabase/seeds/phil_iri_graded_passages_pool.sql` — the Phil-IRI passage
   pool used for assessments (active)
5. `supabase/seeds/phil_iri_pool_social_media_spectrum.sql` — one more pool
   passage (Grade 8, MOSY)
6. optional, older sets kept inactive: `phil_iri_2018_english.sql`,
   `phil_iri_jhs_2024_english_pretest.sql`, `phil_iri_jhs_2024_english_posttest.sql`

ARAL learning materials are **not** seeded and their files are not stored in
Supabase; see *ARAL learning materials* below.

**CRLA stories are not seeded either.** No file here adds rows to
`crla_stories`, and the console only lists them (`crla-stories`). A new project
has none, so CRLA's "% correct words read" and the reading profile stay empty
until its region's stories are added (the original project has Region X,
Grades 1-3). Story import from the source workbooks is planned.

### Deliberately missing policies

An absent policy means "denied":

- `users` INSERT/DELETE — accounts are created only through the
  `create-user` Edge Function (service role key, bypasses RLS). An
  INSERT policy would let an admin/coordinator write profile rows
  directly, around that function's checks. Accounts are deactivated with
  `is_active`, not deleted: deleting the `public.users` row would leave
  the `auth.users` login behind (the cascade only runs the other way).
- `login_logs` UPDATE/DELETE — logs are append-only.
- `tutor_section_assignments` UPDATE — an assignment is removed and re-added,
  not edited.
- `schools` DELETE is allowed to the superadmin only (`schools_delete_superadmin`).

## 3. Deploy the Edge Functions

```
supabase login
supabase init
supabase link --project-ref <your-project-ref>
supabase functions deploy create-user
supabase functions deploy bootstrap-admin
```

`create-user` now requires `school_id` on every request except a
superadmin creating another admin (send `school_id: null` for that
case). A school-bound admin/coordinator can only create users for their
own school — enforced server-side, not just client-side.

## 4. Point the app at this project

Use the project's **anon / publishable** key only — never the `service_role`
key. Either set it at runtime in the console (saved to
`<data dir>/supabase_config.json`):

```
config-set-cloud-url <your-project-url>
config-set-cloud-key <your-anon-key>
config-set-lan-url <lan-url>          (self-hosted LAN Supabase, optional)
config-set-lan-key <lan-anon-key>
config-show
```

or bake defaults into a build. They are used only when the device has no
saved config yet (nothing is hardcoded in the source):

```
flutter build <target> --dart-define=BASA_CLOUD_URL=<url> --dart-define=BASA_CLOUD_KEY=<anon-key>
dart run -DBASA_CLOUD_URL=<url> -DBASA_CLOUD_KEY=<anon-key> lib/console/main.dart
```

(`BASA_LAN_URL` / `BASA_LAN_KEY` likewise.)

## 4b. Build the two apps (admin and tutor)

BASA ships as two apps from this one codebase. Coordinators and admins use the
**admin** app; tutors get the **tutor** app, which does not contain the admin
code at all (user management, imports, the sync approver, the report and
settings commands, roster changes, Phil-IRI finalizing). The server's RLS
still decides what each user may do; the split only keeps admin code off
tutors' devices.

| | Admin app | Tutor app |
|---|---|---|
| Entry point | `lib/main.dart` | `lib/main_tutor.dart` |
| Android | flavor `admin`, `enn5.basa.admin`, "BASA" | flavor `tutor`, `enn5.basa.tutor`, "BASA Tutor" |
| Data folder | `<documents>/BASA/admin/` | `<documents>/BASA/tutor/` |
| Console (debug only) | `dart run lib/console/main.dart` (`./data`) | `dart run lib/console/main_tutor.dart` (`./data_tutor`) |

Both can be installed on one phone or computer; each keeps its own data. On
Windows the admin app moves the files an older build left directly in
`Documents` into `Documents\BASA\admin\` once, the first time it starts.

**Release builds have no console**, so the server must be built in. Build both
apps, for Android and Windows, with the script (from the repo root):

```
powershell -ExecutionPolicy Bypass -File tool\build_release.ps1 -CloudUrl <url> -CloudKey <anon-key>
```

(or `-LanUrl` / `-LanKey` for a school on its own LAN server; it refuses to
build with no server). It also proves the split: it checks that no admin file is
reachable from the tutor app, builds two extra "scan" APKs (never shipped), and
fails if any admin-only string from `tool/admin_markers.txt` is in a tutor
build, or missing from an admin build. The apps land in `build\dist\`:
`basa-admin.apk`, `basa-tutor.apk`, `windows-admin\`, `windows-tutor\`.

For development, Android needs the flavor:

```
flutter run --flavor admin -t lib/main.dart
flutter run --flavor tutor -t lib/main_tutor.dart
```

(Windows: `flutter run -d windows -t lib/main_tutor.dart`, no flavor.) Debug
builds keep the console: tilde three times on a keyboard, or five quick taps in
the top-left corner on a phone. An older test install named
`com.example.basa_capstone` is a separate app now; uninstall it.

## 5. Bootstrap the first (super)admin

```
bootstrap-admin cloud <admin-email> <admin full name>
```

This is the debug console. A release build has no console: use the admin app's
**First admin** screen (Manage), which does the same through the
`bootstrap-admin` Edge Function on the server set in Server settings.

Only works once per project. The bootstrapped admin has `school_id =
NULL`, making them a **superadmin** by definition — the account meant to
create schools and other admins. The command prints a random **temporary
password once**; it must be changed on first login.

## 6. Verify the policies

Run this after applying the schema, and again any time a table or policy
is touched. There should be no policy you didn't write, and no `true`
qualifier except the `regions` SELECT (the region list is public reference
data).

```sql
-- every live policy
select tablename, policyname, cmd, roles, qual, with_check
from pg_policies
where schemaname = 'public'
order by tablename, cmd, policyname;

-- RLS switched on for every table?
select c.relname, c.relrowsecurity
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public' and c.relkind = 'r'
order by c.relname;

-- API grants (migration 20261025010000): every row false = OK.
-- anon may only insert into login_logs; authenticated must read every
-- table and view.
select c.relname,
       has_table_privilege('anon', c.oid, 'select') as anon_reads,
       c.relname <> 'login_logs' and has_table_privilege('anon', c.oid, 'insert') as anon_writes,
       not has_table_privilege('authenticated', c.oid, 'select') as auth_cannot_read
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public' and c.relkind in ('r', 'v') and c.relname <> 'testTable'
order by c.relname;
```

Watch for leftover "allow all" / "authenticated users can read X"
placeholder policies — they have caused false-passing tests before
(schools, students, testTable).

## 7. Day-to-day commands

**Auth**

```
sign-in cloud <email> <password>
whoami
change-password <new password>
sign-out
```

**Users** (superadmin: any school, incl. school_id "-" for another admin;
school-bound admin/coordinator: own school only)

```
user-create <email> <admin|coordinator|tutor> <schoolId|-> <full name>
user-list
user-set-active <userId> <true|false>
user-tutor-type <userId> <internal|external|->
```

A tutor's type (internal = a teacher of the school, external = from outside,
`-` = not set) is shown on the ARAL forms and drives the daily tutor limits
below; a tutor without a type has no daily limit.

**Schools** (create: superadmin only; list/update: own school, or all for superadmin)

```
school-create <schoolIdCode> <region|-> <division|-> <full school name>
school-list
school-update <id> <schoolIdCode> <region|-> <division|-> <full school name>
```

**Sections** (own school only, or all for superadmin)

```
section-create <schoolId> <schoolYear> <gradeLevel> <sectionName>
section-list
section-update <id> <schoolYear> <gradeLevel> <sectionName>
section-adviser <sectionId> <"name"|-> [userId|-]
section-delete <id>
```

`section-adviser` records the section's adviser: a typed name, a BASA account of
the school, or both (an account left out is kept, `-` removes it; a linked
adviser without a name gets the account's name). The name shows on ARAL Form 1;
the account is what the adviser rule below checks.

**Tutor-section assignments** (admin/coordinator, own school; superadmin: all)

```
assign-section <tutorId> <sectionId>
unassign-section <assignmentId>
list-tutor-sections <tutorId>
list-section-tutors <sectionId>
```

**Roster import** (admin/coordinator; requires sign-in)

```
import-preview <file.xlsx> <rowIndex>
import-students <file.xlsx>
list-conflicts
show-conflict <id>
resolve-conflict <id> <skip|update>
resolve-conflicts-all <skip|update>
```

`resolve-conflicts-all` is bulk, with no per-row review — testing
convenience only, not meant for unsupervised real use.

**Students, live from Supabase** (RLS-scoped — a tutor sees only their
assigned students)

```
student-list
student-list-section <sectionId>
```

**Offline sign-in** (only the device's owner = the last user who ran
`pull-cloud` here; within the offline window; the password is typed every time)

```
sign-in-offline <email> <password>
offline-status
```

**Sync, tutor side** (online sign-in; the device owner only)

```
pull-cloud yes [discard-local]
sync-preview
sync-resolve <table> <key> mine|server
sync-upload yes
sync-status
sync-withdraw <id>|latest
```

`pull-cloud` merges: it refreshes the local copy but keeps this device's
unsent and pending work (`discard-local` deletes that work first). Sending
work is `sync-preview` (what would go, and conflicts to resolve first) →
`sync-upload yes` (one upload) → after the decision, `sync-status` takes the
result in → `pull-cloud yes`. Records in a pending upload are read-only until
it is decided; `sync-withdraw` takes it back to change them.

**Sync, approver side** (admin/coordinator: own school; superadmin: all
schools, or one with `sync-pending <schoolId>`; online)

```
sync-pending [schoolId]
sync-show <id>|latest
sync-approve <id>|latest
sync-reject <id>|latest <reason...>
sync-auto-approve <region|schoolId> [on|off]
offline-days <region|schoolId>
offline-days-set <region|schoolId> <1-60>
```

Approving applies the upload on the server; run `pull-cloud yes` to see it on
the approver's device. With auto-approve on for a school, its tutors' uploads
apply as they arrive (uploads already waiting still need `sync-approve`);
admin/coordinator uploads always apply at once. Settings reach the tablets at
their next pull. `report-settings-reset <schoolId>` drops the school's done
threshold, auto-approve, offline window, FLT setting, archive period and
Phil-IRI value switches so the region's apply.

**ARAL school rules** (read: any signed-in user; set: admin/coordinator for
their school, superadmin for the region; online). Each rule is a school
setting; nothing set = today's rule. `-` removes a value so the region value or
the default applies again.

```
aral-setting [key] [schoolId]                     (no key = every rule: school / region / default)
aral-setting-set <key> <region|schoolId> <value|->
```

Keys: `class_max_learners` (1-50, default 15), `class_min_learners` (0-50,
0 = none; a notice only), `session_max_minutes` (1-120; not set = warn above 60
on weekdays), `sessions_weekdays_only` (on/off), `class_min_sessions_per_week`
(0-7; a reminder from Wednesday), `basis_round` (`bosy`/`mosy`: the round new
ARAL learners are chosen from), `checkin_after_sessions` (two sessions, e.g.
`16,32`), `irip_weeks` (1-26, default 8). A school following Division
Memorandum 180 s. 2026 (Valencia City) sets `class_max_learners 10`,
`class_min_learners 5`, `session_max_minutes 60`, `sessions_weekdays_only on`,
`class_min_sessions_per_week 3`, `basis_round mosy`, and turns on
`aral-ks1-extended-set <schoolId> on` (the memo takes Developing and
Transitioning KS1 learners too).

Three more keys (ARAL memo, people): `adviser_tutors_own_class` (on/off,
default on; off = a learner is not placed in a class whose tutor advises their
section, and an adviser can't become the tutor of a class holding their own
learners), `internal_tutor_max_sessions_per_day` (1-10, not set = no limit) and
`external_tutor_max_minutes_per_day` (1-600, not set = no limit), by the
tutor's type (`user-tutor-type`). A class's session type (pull-out or
before/after class) is set with `aral-class-edit <classId> session
<pull_out|before_after|->`; `aral-class-add` without a name gives the class
the next free `ARAL-R-G<grade>-<nn>`.

**ARAL Forms 1, 2 and 4 (Reading)** (admin/coordinator of the school,
superadmin; from this device's copy). BASA's own .xlsx layout with the
Division Memorandum 180 s. 2026 forms' header fields and columns; fields BASA
doesn't hold are left blank for hand entry and listed at the foot of each form.

```
aral-form1 <schoolId> <schoolYear> <out.xlsx> [classId]       (one sheet per class: the class list)
aral-form2 <schoolId> <schoolYear> <out.xlsx>                 (one row per class)
aral-form4 <schoolId> <schoolYear> <out.xlsx> [asof=YYYY-MM-DD] (learners per grade; classes, tutors, sessions, hours)
```

Forms 3, 5 and 6 are not in BASA: tutor details, printing and overload pay
are kept in the separate tutor-management system. BASA's session records give
each tutor's ARAL hours for them.

**Local cache only** (offline reads — may lag behind Supabase)

```
list-sections
list-students <sectionId>
export-section <sectionId> <outputPath.csv>
```

## ARAL learning materials (files are not stored in BASA)

BASA recommends ARAL learning materials but never stores the files, so any
school can run its own Supabase at little or no cost. The material set (DepEd
ARAL-Reading learner's workbooks and tutor's guides for KS1-KS3, and the
SHARP / Alpha-Phonics materials) is over 1 GB, with several files above
Supabase's 50 MB per-file limit on the free plan.

**Installing the files.** The reading coordinator gets the files (they are
free resources) and either:

- shares them through Google Drive (a folder per program is easiest), or
- copies them into the installation package, so every device has them.

**Cataloguing them.** Each catalog entry names the document and where to find
it; nothing else is uploaded:

```
aral-material-add <region|schoolId> <foundational|ks1|ks2|ks3> <basic|plus|any> <learner|tutor|supplementary> <English|Filipino> "<title>" [grades=7-10] ["file=<file name>"] [link=<url>]
aral-material-set <id|"title"> file "<file name>"
aral-material-set <id|"title"> link <url>
```

The superadmin keeps the region-wide catalog; a school's admin/coordinator adds
the school's own materials.

**Keeping links alive.** Google Drive links can expire or move. Each school's
coordinator can set their own link for any material their school sees,
including region-wide ones; their learners' recommendations then use it:

```
aral-material-school-link <id|"title"> <schoolId> <url>      (or "-" to remove it)
```

Recommendations (`aral-recommend <enrollmentId>`, `aral-recommend-section
<sectionId> <schoolYear>`) show each document's title, file name and the link
that applies to the learner's school, and work offline once the catalog is on
the device (`pull-cloud`).

## Demo data (Night City)

`tool/demo_data/` builds a readable demo world on a BASA server: Night City Elementary School (Grades 1-6) and Night City High School (Grades 7-10) in Region X, 10 accounts on `nightcity.test`, about 40 learners per section, school year 2025-2026 complete (CRLA, Phil-IRI, ARAL, SRP) and 2026-2027 up to the run date (ARAL class tutors give MOSY, timed readings, SF1 leavers, deliberate gaps for the reminders). Every record goes through the app's ViewModels, so it passes the same rules a tutor's would.

```
dart run tool/demo_data/build.dart --config D:\0_CAPSTONE\verify\demo\supabase_config.json
```

- `--config` is required (no default server); it shows the server and waits for `yes`.
- The first run signs in once as an existing superadmin (`D:\0_CAPSTONE\verify\pass\accounts.json`, see step 5) to create `demo.super`.
- Passwords are generated and kept only in `<dir>\accounts.json` (default `D:\0_CAPSTONE\verify\demo`), never in the repo or the report.
- Resumable: finished steps are recorded in `<dir>\state.json`; run the same command again after a stop. A full build takes 12-15 hours on a laptop.
- `--only report` rewrites `<dir>\report.md` (coverage of every feature, profile mismatches, who administered what) and `<dir>\walkthrough.md` (what to open as which account).

## Keeping BASA up to date (hard requirement)

A BASA **release** is an app version plus the database migrations it needs.
The database and every device must run the same release.

**What does NOT need an update:** everyday data. Calendar windows, done
thresholds, ARAL settings, users, schools, sections, learners and assessments
are changed through the app at any time.

**What does:** a new release. In this order:

1. **Apply the release's new migrations first** (section 2b), in filename
   order, before or together with installing the new app. A new app on an
   older database fails wherever it needs something new; for example,
   `pull-cloud` stops when a table it copies doesn't exist yet.
2. **Update every device** when the release notes say so. An older app on a
   newer database is safe only for additions (new tables or columns: it
   ignores them). When a release **changes rules**, every device must update.
   Examples: an instrument's assessment rounds, a value that becomes required,
   a renamed or removed column. Until a device is updated:
   - its `pull-cloud` rolls back and keeps its old copy (nothing is lost, but
     it can't get new data);
   - work entered on it can be refused by the database;
   - it keeps computing with the old rules.

**Pre-update checklist** (for every release with a migration marked `App
update required on all devices: yes`). Uploads are checked against the
release that made them, so finish the open work first:

1. **Every device syncs** (`sync-upload yes`, then `sync-status`).
2. **Approvers decide every upload**: `sync-pending` (superadmin: per school)
   must show none still pending and none sent back in conflict.
3. **Only then** apply the migrations (section 2b) and update every device.

Safety net: an upload made by the older release that is still pending after
the migration is refused by `sync-approve` ("made by an older BASA
release"). Nothing is lost; its records are still on the tablet, locked. The
approver rejects it (or the tutor withdraws it), the tutor updates BASA and
syncs again.

What protects the data: the database checks refuse rows that break the
current rules, so an outdated device cannot store invalid data in the cloud.
What it does NOT protect against is an outdated device working by old rules
until it is updated. That is why updating is a requirement, not a
recommendation.

**Before going live, decide who applies migrations** on a self-hosted
database, and **how devices get updated** (installation package, app store,
or manual install). Re-check this every school year.

**The version check at sign-in** compares the migrations the app was built for
(`version-app` in the console lists them) with the database's `basa_migrations`
ledger. Every online sign-in (cloud and LAN) runs it:

- **The database is older than the app**: sign-in is refused and the message
  lists the files to apply, in order. The person who manages the database
  applies them (section 2b), then sign in again. A database without the ledger
  at all asks for `20261020010000_basa_migrations.sql` and any earlier file
  not yet applied.
- **The app is older and the database has a change marked "app update
  required"**: sign-in is refused ("this BASA app is too old"). Update BASA on
  that device.
- **The app is older but the database only has additions**: sign-in works,
  with a note to update when you can.
- **The ledger can't be read** (a connection error after the password was
  accepted, or a broken select permission): sign-in is refused; try again, and
  if it repeats, check the ledger's select policy.

`version-check` in the console runs the same comparison for the signed-in
database at any time (e.g. after migrations were applied mid-session).
Refused sign-ins are recorded in the login log with a `version check: ...`
reason.

## Known gaps (not yet built)

- **The baseline is generated, not hand-written** — after a schema change,
  add a new migration file (newer than the baseline) rather than editing the
  baseline. To refresh the baseline later, re-dump the live schema
  (`pg_dump --schema-only --schema=public --no-owner --no-privileges`, session
  pooler connection) and regenerate it.
- **A lost device keeps its offline sign-in and its data** — deactivating
  the account or changing the password can't reach a device that stays
  offline; the old password keeps working there until the offline window
  (`offline-days`, default 14) runs out. The stored password hash is salted
  and slow, but the local database is not encrypted. Unsent work on a lost
  device is lost; its pending uploads can still be approved or rejected.
- **The offline window trusts the device clock**, which a user can change.
- **Offline sign-in attempts stay on the device** — they are written to the
  local login log only, never pushed to the server.
- **Every sync does a full pull** — fine for a tutor's sections, slow for a
  superadmin's whole region.
- **Cloud login-log sync has no retry** — an attempt logged locally while
  offline never gets flushed to the cloud once connectivity returns.
- **`login_logs` INSERT is open to `anon` for failed attempts** — required
  so failed attempts can be logged before sign-in (`login_logs_insert_own`:
  anon may insert only failed attempts without a user; a signed-in user only
  their own). Side effect: anyone holding the anon key can insert fake
  *failed* attempts. Accepted trade-off (reading real data would still
  require compromising an account).
- **Unknown-email login attempts are superadmin-only** — they have no
  `user_id`, so no school can claim them; school-bound admins never see
  them.
- **Orphaned students** (`school_id` NULL, never enrolled) can be updated
  by any admin/coordinator but deleted only by a superadmin.
- **A device has one owner** (the last user who pulled). An online sign-in by
  anyone else first clears the owner's copy from the device (that user then
  downloads their own data). While the owner has work not on the server yet
  (new, edited, pending or being sent), that sign-in is refused with no
  override: the owner signs in and uploads first. Tablets are handed over,
  not shared.
- **Phil-IRI results are recomputed with the current rules** — only the
  threshold numbers are saved with a finalized round, not its levels. Before
  any release that changes a Phil-IRI rule, finalized rounds must be built
  from their stored levels, or old results shift.
- **No record transfer between BASA servers** — a learner who moves to a
  school on another server (another division, or a school LAN server) can't
  take their records along. A coordinator answers by hand from
  `learner-history-lrn` until a transfer file is built.
- **No CRLA stories in a new project** — see 2c.
- **LAN/self-hosted profile is untested end-to-end.**
- **The version check runs only at online sign-in** — a database migrated
  while someone is signed in is noticed at their next sign-in (or with
  `version-check`). Offline sign-in trusts the release recorded at the last
  online sign-in.
- **Sf1Importer's Supabase write and local mirror aren't atomic** — a
  crash mid-import can leave the local cache stale (Supabase stays
  correct; local needs a manual re-sync in that case).
- **Two tutors editing the same record** — an upload is stopped when a
  record it changes was changed on the server since the device pulled it;
  the tutor picks which copy to keep (`sync-resolve`). Nothing merges two
  edits of the same record field by field.
- **`resolve-conflicts-all`** applies its action to every pending
  conflict with no individual review — fine for seeded test data, risky
  if ever exposed for real admin use without a confirmation step.
- **No user hard-delete** — accounts are deactivated (`is_active`), never
  removed; a real delete would need an Edge Function that also removes
  the `auth.users` row.
