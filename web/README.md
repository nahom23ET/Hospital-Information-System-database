# Hospital web app

A patient portal and a staff app built on the hospital database in this repository. Every person and record is made up. It is a demo, not for real patients or real medical decisions, and payments are pretend.

## What it does

- **Anyone** can look up departments and doctors, see open times, check a price with or without insurance (deductible, yearly limit and network included, all made up), and ask for an appointment. The front desk answers from its Requests page.
- **Walk-ins** need no appointment. The front desk checks the person in, a nurse takes the vital signs, and the Waiting room page shows them to the doctor within seconds, with high and low numbers marked and urgent patients first. Dangerous adult numbers (a score of 3 in NEWS2) set the urgency to High.
- **Audit log:** every change with its old and new values, every sign-in (also failed ones), and who opened a chart, a visit, a bill or waiting room vital signs. Auditors can search it by person, patient, kind and date. Internet addresses are not kept, and a sign-in name that matches no account is not stored.
- **Patients** book and cancel visits, check in, see results, medications and documents, pay bills, ask for refills and write to their care team. They can pay a bill in monthly parts and see a doctor by video. The video visit is a demo: the waiting room and the steps are real, the call is not, and no camera or microphone is used.
- **Caregivers** switch from their own record to the record of someone they care for. The front desk gives and removes access, an adult patient can stop it, and a parent's access ends on the child's 18th birthday. The server checks it on every request.
- **Doctors and nurses** open charts, record vital signs, write and sign notes, prescribe and order with safety checks, give medications, order labs and scans, and finish visits.
- **Other staff** have their own screens: front desk, pharmacy, lab, imaging, surgery, blood bank, beds and rooms, supplies, billing and claims, HR and payroll, research, safety, accounts, the audit log and a manager dashboard.
- **For everyone:** phone and computer layouts, light and dark colors, larger text, printable pages, an assistant, and Spanish and French. The screens for patients are fully translated. In the staff app the menu, headings and home page are translated and the detailed screens are in English.

Each role sees only its own pages, and the server checks the permission again on every change. Every demo account uses the password `demo1234`. The sign-in page lists them.

## Run it

You need Node.js 22 or newer and any PostgreSQL 15 or newer database.

```bash
npm install
export DATABASE_URL=postgres://user:password@localhost:5432/hospital
npm run db:reset   # loads the demo data into a schema called "his" (it replaces only that schema)
npm run dev
```

## How it is built

- Next.js, JavaScript, Tailwind and PostgreSQL. `db/tables.sql`, `db/data.sql` and `db/constraints.sql` are converted from the MySQL files by `tools/convert.py`. `db/logic.sql` holds the safety rules, ported from the MySQL triggers and procedures. `db/features.sql` adds the tables for public requests, caregivers, payment plans, prices and video visits.
- `db/shift.sql` moves the sample dates so that the hospital always looks busy today. `db/demo.sql` adds sign-ins, demo history, and roles that match each person's job. In the original sample data some roles don't match (for example, transport staff could submit claims).
- `npm run build` loads the demo data when the database is empty or older than `VERSION` in `db/setup.mjs`.

| Setting | What it is for |
|---|---|
| `DATABASE_URL` | The PostgreSQL connection. Required |
| `CRON_SECRET` | Lets the nightly job put the demo data back |
| `AI_ASSISTANT_MODEL` | Optional. A Vercel AI Gateway model name. Without it the assistant answers by looking things up, with no AI model and no cost |
| `AI_DAILY_LIMIT` | Optional. The most AI answers a day, 200 if not set |
