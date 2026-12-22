# Alembic design system: Optical Instrument

Alembic should feel like a calibrated pro media tool (in the line of Files, Halide or Blackmagic Camera): neutral surfaces, one accent used sparingly, and numbers set like readouts. Every token lives in `App/Views/Theme.swift`. Views use those tokens, never raw colours.

## Why the purple went

The old `#BF5AF2` accent and the `Backdrop` gradient wash:

- smeared behind iOS 26's translucent navigation and tab bars when scrolling;
- failed WCAG AA for small text (about 3.3:1 on white);
- coloured every control the same, so nothing read as the primary action.

Both are gone. Don't bring back gradients, glows or tinted page backgrounds. The one exception is the plain canvas fade behind the Download bar (below).

## Colour

| Token (`Color.`) | Light | Dark | Use |
|---|---|---|---|
| `bgCanvas` | `#F4F5F7` | `#0B0D10` | Page background on every tab |
| `bgSurface` | `#FFFFFF` | `#16191F` | Cards, list rows |
| `bgField` | `#ECEDF0` | `#20242C` | Text fields, thumbnail placeholders, inset wells |
| `textPrimary` | `#111318` | `#F2F4F8` | Titles, values |
| `textSecondary` | `#5A606D` | `#9BA2B0` | Metadata, footers, row icons |
| `hairline` | `#E2E4E9` | `#282C35` | 1 px borders and separators |
| `accentFill` | `#0B57D0` | `#1D6FE8` | Fills of prominent buttons, progress bars |
| `accentText` | `#0B57D0` | `#6BA8FF` | Tinted text, icons and links (≥ 4.5:1 on dark surfaces) |

`AccentColor` in the asset catalogue matches `accentText` (`#0B57D0` light / `#6BA8FF` dark), and the app sets `.tint(.accentText)` at the root.

Status colours are for real status only, never decoration:

| Token | Light | Dark |
|---|---|---|
| `statusSuccess` | `#18794E` | `#3DD68C` |
| `statusWarning` | `#B25000` | `#FFB224` |
| `statusError` | `#C62828` | `#FF6B6B` |

## Surfaces

- Each tab has a flat `bgCanvas` page (`.canvasBackground()`).
- Cards (`.card()`): a `bgSurface` fill with a 1 px `hairline` border, corner radius 20 (continuous). No drop shadows.
- Lists and forms: native inset-grouped rows with `.surfaceRows()` (surface fill, hairline separators).
- Keep the iOS 26 `TabView` Liquid Glass chrome and native `List`, `Form`, `NavigationStack`, `Menu` and `DisclosureGroup`. Don't make a custom control where a native one fits.

## Layout

- Spacing on a 4/8 pt rhythm: 16 pt page margins, 12 pt inner spacing, 20 pt between cards.
- Every touch target is at least 44 pt.
- Option rows (`PanelSection` + `RowLabel`) use one grammar: a 24 pt icon column in `textSecondary`, then the title, then the value or control on the right, with hairlines between rows.
- Advanced settings go in a `DisclosureGroup` styled with `RowDisclosureStyle`, which shows a short summary while closed (for example `Auto · Auto`).
- At accessibility text sizes, horizontal groups stack (`AnyLayout` / `ViewThatFits`), so no label breaks mid-word:
  - `OptionRow` puts the title above its value, and draws the value with `MenuLabel` (the native menu button clips wrapped text);
  - link actions and the loading row stack with full-width buttons (`PasteButton` is system-sized and can't stretch);
  - decorative row icons are dropped, so titles get the full width;
  - a disclosure summary sits under its title.
- A switch that the chosen format can't honour shows **off**, disabled, with a `.caption` reason under its title (`Cover art`: `Not supported in WebM` / `WAV`). The saved choice is kept.
- The player is always dark (`.preferredColorScheme(.dark)`), because its stage is black.

## Actions

- Each state has one prominent (`.glassProminent`, `accentFill`) action:
  - empty link field: **Paste**, inside the field;
  - link typed: **Look up**, under it;
  - link looked up: **Download**, in the bottom bar.
- Everything else is quiet: bordered, plain or icon-only.
- Once a link is looked up, the field shrinks to one row with a clear button. The picture leads the page, not the link.
- Quality is a row of tiles (`QualityTiles`), each with its download size, so choosing is a comparison. The picked tile has an accent outline, never a filled one: that's for Download. At accessibility text sizes it's a menu.
- Row buttons in the downloads list are grey; only Retry and Resume use the accent. Tapping a finished download plays it. Its details and log are in the context menu.
- The Download bar (`DownloadBar`) is pinned with `safeAreaBar`, so it's always reachable. Behind it, `.bottomBarFade()` runs clear → `bgCanvas` over 24 pt and the system scroll edge effect is hidden, so there's no rectangular backing or hard edge. At accessibility text sizes it sits inline under the media or playlist panel and scrolls with the page, because pinned it would cover most of the screen. It shows:
  - the format summary (`.caption`, secondary);
  - the size (`.headline`, `≈\u{00A0}…`, so `≈` never sits alone on a line);
  - any container problem and its one-tap fix (Use MP4 / Use MKV), directly above the button.

## Type and numbers

- System text styles only, so Dynamic Type works everywhere.
- Qualities use their standard names (1080p, 720p), never a stream's raw height. A 1920x804 film and a 1080x1920 Short are both 1080p (`_quality` in `api.py`). Raw pixels appear only in the exact stream list.
- `.monospacedDigit()` on every number: sizes, durations, bitrates, progress and counts.
- Units are joined with a non-breaking space (`9232\u{00A0}kbps`).
- Compact metadata such as `1080p MP4 · 81.5 MB` or `0:19 · 348 KB · 2 mins ago` must fit on one line: use `Date.compactAge`, and short summaries (`Job.shortSummary`).

## Copy and icons

- Plain, short British English.
- Raw yt-dlp errors are mapped to recovery advice on the row (`friendlyError`); the full raw text and the log stay in the job detail.
- Use SF Symbols or vector artwork only, never emoji.

## App icon

`docs/icon.svg` is the source:

- background: a Slate-Obsidian gradient, `#11151C` → `#0A0D12`, with no glow;
- alembic: a white glass outline, `#F4F7FB`;
- liquid: Optical Cobalt, `#3B82F6` → `#0B57D0`;
- drop: falling cyan, `#38BDF8` → `#0284C7`;
- no bubbles, which blur at small sizes.

To regenerate the PNGs, render the SVG at 1024 px (`qlmanage -t -s 1024 -o <dir> docs/icon.svg`), flatten it (`magick … -alpha remove -alpha off`), then copy the result to:

- `App/Resources/Assets.xcassets/AppIcon.appiconset/icon.png`
- `App/Resources/Assets.xcassets/AppIconImage.imageset/icon.png`
- `docs/icon-1024.png`

## Debug launch arguments (Debug builds only)

| Argument | Effect |
|---|---|
| `-AlembicTab download\|library\|settings` | Opens on that tab |
| `-AlembicTestLink <url>` | Looks up the link at launch |
| `-AlembicTestJobs <json>` | Queues sample jobs |
| `-AlembicAdvanced` | Opens "Codecs and streams" |
| `-AlembicScrollBottom` | Scrolls the Download page to the end once a link loads |
| `-AlembicScrollY <points>` | Scrolls it part of the way down instead |
| `-AlembicResumeAll` | Resumes downloads interrupted last time |
| `-AlembicPlay <file name>` | Opens that Library file in the player |
| `-AlembicNoPrompt` | Skips the notification permission prompt |

`@AppStorage` keys can also be set from the launch arguments, for example `-container webm`.
