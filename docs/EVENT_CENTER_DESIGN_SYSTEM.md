# Event Center design system (E1)

Stylesheet: `assets/css/event-center.css` (loaded only by Event Center pages, after `styles.css`). Helpers: `assets/js/event-common.js` (`NP.ec`).
Identity: Navy (`--ec-navy`), Gold (`--ec-gold`), White, subtle Green (`--ec-green`); serif headings (existing `--serif`), existing body font.

| Component | Class / helper | Used in E1 | Reuse in |
|---|---|---|---|
| Hero | `.ec-hero`, `.ec-kicker`, `.ec-crumbs` | all pages | all |
| Card, grid | `.ec-card`, `.ec-grid(.three)` | yes | all |
| Statistic tiles | `.ec-stats`, `.ec-stat(.live)` | admin, student | E2 attendance |
| Tabs | `.ec-tabs`, `.ec-tab`, `.ec-panel` | admin | E2-E7 sections |
| Status pill | `.ec-pill.scheduled/live/ended/cancelled/gold`, `NP.ec.pill()` | yes | all |
| Event banner and card | `.ec-banner(.navy/.gold/.emerald/.royal)`, `.ec-event`, `NP.ec.card()` | yes | history, awards |
| Forms | `.ec-form`, `.ec-field`, `.ec-swatches`, `.ec-adv`, `.ec-form-status` | admin | all admin forms |
| Empty / loading | `.ec-empty`, `.ec-skel`, `NP.ec.empty()`, `NP.ec.skeleton()` | yes | all |
| Live room | `.ec-live`, `.ec-host`, `.ec-avatar`, `.ec-countdown` | student details | E6 chat |
| Award presentation (ready, unused in E1) | `.ec-award`, `.medal`, `.ec-winner` | no | E3, E4 |
| Chat bubbles (ready, unused in E1) | `.ec-chat`, `.ec-bubble(.me)` | no | E6 |
| Certificate frame (ready, unused in E1) | `.ec-cert` | no | E5 |
| Activity list | `.ec-list` | admin | all |

Rules: mobile first; every tappable control at least 44 px; motion is subtle and switched off by `prefers-reduced-motion`; all database text is inserted with `textContent`; icons come from the page-local `ec-*` sprite (no new files, no external requests); no audio or video elements anywhere.
