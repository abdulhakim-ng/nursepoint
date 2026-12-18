> **Payments phase (Paystack) added** - see `docs/PHASE5_REPORT.md`. Not yet applied to the live database; Paystack test/live mode not yet tested.

# NURSEPOINT ACADEMY - Phase 4 (Book Management and Online Bookstore, on top of Phases 1-3)

Phase 4 start here: `docs/APPLY_PHASE4_MIGRATIONS.md`, then `docs/LIVE_TEST_CHECKLIST_PHASE4.md`, `docs/PHASE4_REPORT.md`.

## Phase 3 notes (still valid)

Phase 3 start here: `docs/APPLY_PHASE3_MIGRATIONS.md`, then `docs/LIVE_TEST_CHECKLIST_PHASE3.md`, `docs/PHASE3_REPORT.md`.

## Phase 2 notes (still valid)

Knowledge - Skills - Excellence. Static HTML/CSS/JS site + Supabase (your own separate project).

## Start here
1. `docs/SETUP_SUPABASE.md` - connect your own Supabase account (run migrations 0001-0005, set Auth URLs, paste the Project URL + publishable key into `assets/js/supabase-config.js`, create first admin).
2. `docs/LIVE_TEST_CHECKLIST.md` - tests YOU must run against the real project (none were possible here).
3. `docs/SECURITY_REPORT.md`, `docs/TEST_REPORT.md`, `docs/PHASE2_REPORT.md`.

## Folders
- `*.html`, `assets/` - website (Phase 1 design unchanged; Midwifery preserved).
- `supabase/migrations/` - SQL 0001-0005.  `supabase/tests/` - local DB tests and live audit queries.
- `tests/` - mock-based browser tests.  `docs/` - reports and guides.

Never put the service-role / secret key in any website file.

---
# (Earlier) Phase 1 notes
# NursePoint Academy - Phase 1 (Revision 2: Midwifery added)

Static HTML/CSS/JS, frontend only. No build step. Open `index.html`, or deploy to GitHub Pages
(repo Settings > Pages > deploy from branch `main`, folder `/ (root)`).
Authentication, database, payments and file storage are NOT implemented yet (Phases 2-8).

## Departments (three)
| Department | ID (use everywhere) | Page |
|---|---|---|
| General Nursing | `general-nursing` | `general-nursing.html` |
| Community Nursing | `community-nursing` | `community-nursing.html` |
| Midwifery | `midwifery` | `midwifery.html` |

- Resource pages filter with `?dept=` (e.g. `books.html?dept=midwifery`); no parameter or an unknown value = All Departments.
  Works on: `books`, `lecture-notes`, `study-guides`, `past-questions`, `cbt-practice`, `courses`.
- The department list lives in ONE place: `assets/js/site-config.js` (`departments`). The Register form only accepts those IDs.
  In Phase 2 the same three IDs become the allowed values of the `departments` table / `profiles.department` column.
- A book with department `all` is shown to every department.

## Edit these
- `assets/js/site-config.js` - phone, email, location, social links. Phone and email are set; location and social links are still to be added (empty social links open the Contact page). No secrets here, ever.
- `assets/img/hero-placeholder.jpg` - PLACEHOLDER image (see `assets/img/README.txt`); replace with an appropriately licensed photo.
- `assets/js/books-data.js` - DEMONSTRATION books (marked SAMPLE) for layout review only; replaced by Supabase in Phase 5.
- `privacy.html`, `terms.html` - DRAFT outlines, not legal documents; needs final written and reviewed text.

## Notes
- Pages are plain HTML. The shared header/footer are repeated in each file, so a navigation change must be made in every page.
- Fonts (Poppins, Playfair Display) load from Google Fonts when online, with system-font fallbacks.
- Accessibility: skip link, labelled form fields with linked error messages, `aria-expanded` dropdowns that open with Enter/Space and close with Escape or when focus leaves, `aria-current` on the active page.

## Testing status (headless Chrome on local files)
Verified: all 18 pages and internal links, three department pages, Midwifery in desktop and mobile menus, filters for all three departments, register department whitelist, keyboard dropdown, no JS errors, no horizontal scroll at 360/390/430/768/1024/1440 px.
NOT tested: physical Android/iPhone devices, Safari, screen readers, anything against a live Supabase project.
