# Screen checklist

One row per screen. Write your name in **Assigned** when you take a screen, and keep **Status** up to date: `not started`, `in progress`, `pushed`, `done`. Each **Doc** link opens the screen block with the ViewModel calls it needs.

**Kind:** `screen` = a screen of its own; `menu item` = an action in a menu, not a screen; `shared part` = something every screen uses (build it once, reuse it); `app-wide` = a whole-app job.

## Examples to replace

These exist only to show how things fit together. Restyle or replace them in your own style:

- `ExampleScreen` (`lib/ui/example/example_screen.dart`): the worked example (Dashboard home). Debug build only, opened from the debug console. Replace it with the real screen.
- `BasaStartupErrorApp` (`lib/app_shell.dart`): shown when the data folder cannot be prepared. Keep what it does; restyle it freely.

The debug console (`lib/ui/debug/`) is a developer tool, not an app screen: leave it as it is.

## Current status

- **Core UI (rows 1–58):** All 58 items are implemented on branch `don` (with recent Bento, split-pane, and Google Classroom-style redesigns on rows **14** Schools, **15** Sections, **16** Learners, **21–22** CRLA by section & Start attempt, **24** CRLA thresholds, **25** Scoresheet export, and **26** Scoresheet import, plus widget tests under `test/ui/`).
- **Consultation / follow-up items (rows 59–73):** Tracked below; rows 72–73 (`Timed reading` and `Digitized CRLA marking`) are `pushed`, while rows 59–71 remain `in progress`.

## Screens

| # | Screen | Kind | Build | Doc | Assigned | Status |
|---|--------|------|-------|-----|----------|--------|
| 1 | Signed-in user | shared part | both | [common.md](screens/common.md#signed-in-user) | Andre | pushed |
| 2 | Pickers | shared part | both | [common.md](screens/common.md#pickers) | Andre | pushed |
| 3 | Online / offline and pending work | shared part | both | [common.md](screens/common.md#online--offline-and-pending-work) | Andre | pushed |
| 4 | Version refusal | shared part | both | [common.md](screens/common.md#version-refusal) | Andre | pushed |
| 5 | Error display | shared part | both | [common.md](screens/common.md#error-display) | Andre | pushed |
| 6 | Sign in (online), with the server settings dropdown | screen | both | [auth.md](screens/auth.md#sign-in-online) | Andre | pushed |
| 7 | Sign in offline | screen | both | [auth.md](screens/auth.md#sign-in-offline) | Andre | pushed |
| 8 | Change password | screen | both | [auth.md](screens/auth.md#change-password) | Andre | pushed |
| 9 | Sign out | menu item | both | [auth.md](screens/auth.md#sign-out) | Andre | pushed |
| 10 | Server settings | screen | both | [auth.md](screens/auth.md#server-settings) | Andre | pushed |
| 11 | About / version | menu item | both | [auth.md](screens/auth.md#about--version) | Andre | pushed |
| 12 | Users | screen | admin | [admin.md](screens/admin.md#users) | Andre | pushed |
| 13 | Tutor assignments | screen | admin | [admin.md](screens/admin.md#tutor-assignments) | Andre | pushed |
| 14 | Schools | screen | both (list) / admin (edit) | [admin.md](screens/admin.md#schools) | Andre | pushed |
| 15 | Sections | screen | both (list) / admin (edit) | [admin.md](screens/admin.md#sections) | Andre | pushed |
| 16 | Learners and roster CSV | screen | both | [admin.md](screens/admin.md#learners-and-roster-csv) | Andre | pushed |
| 17 | Learner history | screen | admin | [admin.md](screens/admin.md#learner-history) | Andre | pushed |
| 18 | SF1 import (also in the hub) | screen | admin | [admin.md](screens/admin.md#sf1-import) | Andre | pushed |
| 19 | Login logs | screen | admin | [admin.md](screens/admin.md#login-logs) | Andre | pushed |
| 20 | First admin (bootstrap) | screen | admin | [admin.md](screens/admin.md#first-admin-bootstrap) | Andre | pushed |
| 21 | Section CRLA list | screen | both | [crla.md](screens/crla.md#section-crla-list) | Andre | pushed |
| 22 | Start a CRLA attempt | screen | both | [crla.md](screens/crla.md#start-a-crla-attempt) | Andre | pushed |
| 23 | Part 1 and Part 2 entry | screen | both | [crla.md](screens/crla.md#part-1-and-part-2-entry) | Andre | pushed |
| 24 | CRLA thresholds | screen | both (view) / admin (edit) | [crla.md](screens/crla.md#crla-thresholds) | Andre | pushed |
| 25 | Scoresheet export (CRLA2 template) | screen | both | [crla.md](screens/crla.md#scoresheet-export-crla2-template) | Andre | pushed |
| 26 | Scoresheet import (also in the hub) | screen | admin | [crla.md](screens/crla.md#scoresheet-import) | Andre | pushed |
| 27 | GST (Group Screening Test) | screen | both | [phil-iri.md](screens/phil-iri.md#gst-group-screening-test) | Andre | pushed |
| 28 | Section Phil-IRI sessions | screen | both | [phil-iri.md](screens/phil-iri.md#section-phil-iri-sessions) | Andre | pushed |
| 29 | Assessment session (reading, miscues, answers, rubric) | screen | both | [phil-iri.md](screens/phil-iri.md#assessment-session-reading-miscues-answers-rubric) | Andre | pushed |
| 30 | Learner results | screen | both | [phil-iri.md](screens/phil-iri.md#learner-results) | Andre | pushed |
| 31 | Finalize | screen | admin | [phil-iri.md](screens/phil-iri.md#finalize) | Andre | pushed |
| 32 | Content (collections, passages, questions, rubric) | screen | both (read) / admin (edit) | [phil-iri.md](screens/phil-iri.md#content-collections-passages-questions-rubric) | Andre | pushed |
| 33 | Phil-IRI thresholds | screen | both (view) / admin (edit) | [phil-iri.md](screens/phil-iri.md#phil-iri-thresholds) | Andre | pushed |
| 34 | Roster (section / school / tutor) | screen | both (view) / admin (edit) | [aral.md](screens/aral.md#roster-section--school--tutor) | Andre | pushed |
| 35 | Tutors | screen | both | [aral.md](screens/aral.md#tutors) | Andre | pushed |
| 36 | Classes | screen | both (view) / admin (edit) | [aral.md](screens/aral.md#classes) | Andre | pushed |
| 37 | Sessions and attendance | screen | both | [aral.md](screens/aral.md#sessions-and-attendance) | Andre | pushed |
| 38 | IRIP | screen | both | [aral.md](screens/aral.md#irip) | Andre | pushed |
| 39 | Check-ins | screen | both (take) / admin (report, cut-off) | [aral.md](screens/aral.md#check-ins) | Andre | pushed |
| 40 | ARAL settings | screen | both (view) / admin (set) | [aral.md](screens/aral.md#aral-settings) | Andre | pushed |
| 41 | Materials and recommendations | screen | both (read, recommend) / admin (catalog) | [aral.md](screens/aral.md#materials-and-recommendations) | Andre | pushed |
| 42 | Readability log (SHARP only) | screen | both | [aral.md](screens/aral.md#readability-log-sharp-only) | Andre | pushed |
| 43 | Implementation report and roster files (also in the hub) | screen | admin | [aral.md](screens/aral.md#implementation-report-and-roster-files) | Andre | pushed |
| 44 | NLA portal report (Phil-IRI JHS Form 2b + Division ARAL) | screen | admin | [reports.md](screens/reports.md#nla-portal-report-phil-iri-jhs-form-2b--division-aral) | Andre | pushed |
| 45 | Progress monitoring | screen | admin | [reports.md](screens/reports.md#progress-monitoring) | Andre | pushed |
| 46 | BOSY masterlist | screen | admin | [reports.md](screens/reports.md#bosy-masterlist) | Andre | pushed |
| 47 | SRP (Summer Remediation Program) | screen | both (own classes) / admin (build, edit) | [reports.md](screens/reports.md#srp-summer-remediation-program) | Andre | pushed |
| 48 | Report settings (done threshold, auto-approve, offline days) | screen | admin | [reports.md](screens/reports.md#report-settings-done-threshold-auto-approve-offline-days) | Andre | pushed |
| 49 | Reports & files (hub) | screen | admin | [reports.md](screens/reports.md#reports--files-hub) | Andre | pushed |
| 50 | Dashboard home | screen | both | [dashboard.md](screens/dashboard.md#dashboard-home) | Andre | pushed |
| 51 | Round calendar | screen | both (view) / admin (set) | [dashboard.md](screens/dashboard.md#round-calendar) | Andre | pushed |
| 52 | Reminders | screen | tutor reminders both; coordinator reminders admin | [dashboard.md](screens/dashboard.md#reminders) | Andre | pushed |
| 53 | Trends | screen | tutor activity both; the others admin | [dashboard.md](screens/dashboard.md#trends) | Andre | pushed |
| 54 | Get the latest from the server (pull) | screen | both | [sync.md](screens/sync.md#get-the-latest-from-the-server-pull) | Andre | pushed |
| 55 | Send my work (upload) | screen | both | [sync.md](screens/sync.md#send-my-work-upload) | Andre | pushed |
| 56 | Review uploads (approver) | screen | admin | [sync.md](screens/sync.md#review-uploads-approver) | Andre | pushed |
| 57 | Light and dark mode (whole app) | app-wide | both | [README.md](README.md#light-and-dark-mode) | Andre | pushed |
| 58 | Colours (customize light and dark, defaults preset) | screen | both | [auth.md](screens/auth.md#colours-light-and-dark-mode) | Andre | pushed |
| 59 | Phil-IRI import (workbook and scoresheet file; also in the hub) | screen | admin | [phil-iri-import.md](screens/phil-iri-import.md#import-pick-a-file) | Ethan | in progress |
| 60 | Download Phil-IRI scoresheet template (per section) | menu item | admin | [phil-iri-import.md](screens/phil-iri-import.md#download-template-per-section) | Ethan | in progress |
| 61 | SF1 trial: moving, returning, not on this SF1 (decisions per learner) | screen | admin | [sf1-leavers.md](screens/sf1-leavers.md#sf1-import-trial-moving-returning-not-on-this-sf1) | Ethan | in progress |
| 62 | Undecided learners (school-wide; archive, move, restore) | screen | admin | [sf1-leavers.md](screens/sf1-leavers.md#undecided-learners-school-wide) | Ethan | in progress |
| 63 | Anonymize archived learners (preview, confirm) | screen | admin | [sf1-leavers.md](screens/sf1-leavers.md#anonymize-archived-learners) | Ethan | in progress |
| 64 | Cross-school transfers, superadmin only (transfer conflicts across schools, incl. learners still active at the other school; detailed refusals) | screen | admin (superadmin) | [sf1-leavers.md](screens/sf1-leavers.md#cross-school-transfers-superadmin-only) | Ethan | in progress |
| 65 | Report settings: archive period + Phil-IRI value switches (carried / actual per list) | screen part | admin | [value-sources.md](screens/value-sources.md#phil-iri-value-switches-in-report-settings), [sf1-leavers.md](screens/sf1-leavers.md#archive-period-report-setting) | Ethan | in progress |
| 66 | Phil-IRI ranking list (lowest N by accuracy / wpm / comprehension) | screen | admin | [value-sources.md](screens/value-sources.md#ranking-list) | Ethan | in progress |
| 67 | "Values:" label on Form 2b, BOSY masterlist, SRP, ARAL report and learner pages | screen part | admin / both (learner pages) | [value-sources.md](screens/value-sources.md#lists-that-now-show-the-label) | Ethan | in progress |
| 68 | ARAL settings: school ARAL rules (class size, sessions, basis round, check-ins, IRIP, adviser rule, daily tutor limits) | screen part | both (view) / admin (set) | [aral.md](screens/aral.md#aral-settings) | Ethan | in progress |
| 69 | Tutor type (Users) and section adviser (Sections) | screen part | admin (set) / both (adviser shown) | [admin.md](screens/admin.md#users) | Ethan | in progress |
| 70 | ARAL class session type and suggested class names | screen part | both (view) / admin (edit) | [aral.md](screens/aral.md#classes) | Ethan | in progress |
| 71 | ARAL Forms 1, 2 and 4 (Reading; also in the hub) | screen | admin | [aral.md](screens/aral.md#aral-forms-1-2-and-4-reading) | Ethan | in progress |
| 72 | Timed reading: timer bar and miscue drawer on the reading screen (digitized Phil-IRI) | screen part | both | [phil-iri.md](screens/phil-iri.md#timed-reading-the-digitized-oral-reading-2026-11-26-consultation-item-m1-01) | Ethan | pushed |
| 73 | Digitized CRLA marking ("Mark in BASA" from the attempt) | screen | both | [crla.md](screens/crla.md#digitized-crla-mark-it-in-basa-2026-11-27-consultation-item-m1-02) | Ethan | pushed |
