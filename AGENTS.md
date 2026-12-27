---
description: MetaPOS Flutter mobile POS for Odoo 19 — architecture guardrails, backend ground truth, offline-first rules, and CI/CD release pipeline.
---

# MetaPOS Project Rules & Pipeline (`AGENTS.md`)

## 1. Project Identity & Current State
- **App:** MetaPOS — Flutter mobile POS client for Odoo 19 Book Fair POS (`com.metaposbd.metapos`).
- **Repo:** `/home/muhts/dev/work/metamorphosis/metapos` (`git@github.com:nasif43/metapos.git`).
- **Branches:** `main` (production) and `improvements` (active development — fast-forward `main` to `improvements` on release).
- **Latest Release:** `v1.1.6` (`version: 1.1.6+2017`) — always increment the build number monotonically (`+2018`, `+2019`, ...).
- **Odoo 19 Production Reference Server:** `https://zskm.metaposbd.com` (`db: zskm`). Never hardcode server URLs, database names, or demo credentials in app source code; connection details and optional saved credentials persist per-device in SQLite (`app_settings`).
- **Odoo Projects Tracking:** Project `MetaPOS BD` (`project_id: 206`), developer `Muhtasim Hossain` (`id: 93`) via `projects-odoo` MCP.

---

## 2. Non-Negotiable Engineering Guardrails
1. **Zero Simulations / Zero Fake Data:** MetaPOS is a real mobile frontend for an Odoo 19 backend. Never mock, simulate, or fabricate POS flows, hardware, receipts, metrics, or fallback demo stores in production code. Every feature must call real Odoo 19 JSON-RPC endpoints or real OS APIs (Android print/share/file picker/camera).
2. **Odoo Web/Desktop Is Ground Truth:** Dashboard KPIs, date/timezone boundaries (`Asia/Dhaka`, UTC+6), counter filters (`book.fair.dashboard`), return/replacement accounting, and the **ক্যাটালগ (Catalog)** menu structure must mirror Odoo Web 1:1.
3. **White-Label & User-Focused Errors:**
   - Never expose raw stack traces, Odoo tracebacks, or developer jargon to users — always format errors through `UserErrorMessage.format(...)` (bilingual Bangla/English).
   - Keep client-facing UI free of Odoo branding.
4. **Strict Architecture Layering (Enforced by `test/unit/architecture_compliance_test.dart`):**
   - `lib/presentation/` MUST contain **zero** direct imports of `data/remote/`, `data/local/`, `sqflite`, `http`, `dio`, or `dart:io`.
   - Route all RPC, SQLite, and file I/O through `lib/providers/`, `lib/data/repositories/`, and `lib/core/services/`.
5. **SQLite Schema & Test Fake Compatibility (Enforced by `test/unit/database_migration_v4_test.dart`):**
   - Keep `DatabaseHelper.currentDatabaseVersion = 4`.
   - Add new local tables/helpers via `extension` on `DatabaseHelper` (e.g., `DatabaseSettingsExt`, `DatabaseBookDraftsExt`) using `CREATE TABLE IF NOT EXISTS` lazily so existing `FakeDatabaseHelper` test doubles never break.
6. **UI & Accessibility Standards:**
   - **Camera Icon Standard:** Use `Icons.camera_alt_rounded` for all barcode/ISBN/receipt scanner buttons (enforced by `test/unit/add_book_and_camera_icon_test.dart`; never reintroduce `Icons.barcode_reader` or `Icons.qr_code_scanner_rounded`).
   - **Mobile-First Zero Overflow:** Verify every new/modified screen at `360×800`, `390×844`, and `412×915` with zero `RenderFlex` overflow. Always wrap bottom action bars in `SafeArea(top: false)` so Android 15+/16+ 3-button/gesture navigation bars never overlap buttons.
   - **Locale-Independent Decimals:** Format decimal metrics with `CurrencyFormatter.formatDecimal` (dot `.`, never comma `,`).
   - **Route Contract:** Whenever adding a route in `AppRoutes`, update `AppRoutes.allRoutes` and `test/unit/app_router_test.dart`.

---

## 3. Odoo 19 Backend & Offline-First Architecture
- **Books (`product.template` / `product.product`):**
  - Create via `product.template.create` with `is_book: true`, `available_in_pos: true`, `type: 'consu'`, `book_qty_on_hand` (directly writable int), `isbn`, `barcode`, `author_ids`, `publisher_id`, `genre_id`, `pos_categ_ids`, `book_format`, `book_edition`, `book_publication_year`, `book_pages`, `book_language`, `book_subtitle`, then fetch `product.product` by `product_tmpl_id`.
  - Update via `product.product.write` (omitting `type`), then refresh `product.product`.
- **Catalog Dropdown (`ক্যাটালগ ▾` / `Catalog ▾` via `CatalogMenuButton`):**
  1. `বই` (Books) → `/catalog/books` (`BookListScreen`, search/camera ISBN/edit/Excel `.xlsx` import & export)
  2. `লেখকগণ` (Authors) → `/catalog/authors` (`book.author` full CRUD + Excel `.xlsx` import & export)
  3. `মজুদ বই` (In-Stock Books) → `/catalog/stock-books` (`BookListScreen(initialStockOnly: true)`)
  4. `প্রকাশকগণ` (Publishers) → `/catalog/publishers` (`book.publisher` full CRUD + Excel `.xlsx` import & export)
  5. `ধরন` (Genres) → `/catalog/genres` (`book.genre` full CRUD + Excel `.xlsx` import & export)
- **Implicit Offline-First Queues (Auto-Sync on Reconnection):**
  - **Orders:** `local_orders` (`SyncQueueNotifier`) with FIFO replay and automatic session re-binding.
  - **New Books:** `local_book_drafts` (`BookDraftNotifier`) queues new books when offline or on network failure, caches author/publisher/genre lookups, and auto-syncs on reconnection (`ConnectivityNotifier`) and manual Sync.
- **Excel (`.xlsx`) Import/Export:** Pure-Dart OOXML in `lib/core/services/book_excel_service.dart` using `archive` + `xml` (avoids `excel` vs `pdf` `xml` version conflict) + `file_picker` v13 (`FilePicker.pickFiles` + `PlatformFile.readAsBytes()`).

---

## 4. Verification & GitHub Release Pipeline

### Local Verification (Mandatory Before Every Commit/Release)
```bash
cd /home/muhts/dev/work/metamorphosis/metapos
flutter analyze --no-fatal-infos
flutter test test/widget_test.dart test/unit/ test/widget/
```
*(In `MockClient` tests returning Bangla UTF-8 JSON, always use `http.Response.bytes(utf8.encode(...), 200, headers: {'content-type': 'application/json; charset=utf-8'})`.)*

### Standard Release Pipeline
1. **Bump version** in `pubspec.yaml` (increment semantic version + monotonic build number, e.g. `1.1.6+2017`).
2. **Update `CHANGELOG.md`** with a `## [X.Y.Z] - YYYY-MM-DD` section (the CI workflow automatically extracts this exact section into the GitHub Release notes).
3. **Commit & push** (NEVER commit `android/key.properties` or `*.jks`):
   ```bash
   git add <files>
   git commit -m "feat(scope): summary (vX.Y.Z)"
   git branch -f main HEAD
   git tag -a vX.Y.Z -m "Release vX.Y.Z: summary"
   git push origin improvements main vX.Y.Z
   ```
4. **GitHub Actions (`.github/workflows/release.yml`):**
   - Runs `flutter analyze --no-fatal-infos` and `flutter test test/unit/`.
   - Signs with persistent production keystore (`CN=MetaPOS BD`, v1 + v2 signing) from GitHub Secrets.
   - Builds with R8 shrinking (`isMinifyEnabled = true`, `isShrinkResources = true`), `android:installLocation="auto"`, and publishes **only one signed APK**: `metapos-vX.Y.Z-arm64-v8a-release.apk`.
   - Watch via `gh run watch <RUN_ID> --exit-status` (if a transient Maven Central `429` occurs, run `gh run rerun <RUN_ID> --failed`).
5. **Android Install Troubleshooting:**
   - If a phone reports *"App not installed"* via ADB, check `adb shell df -h /data` first — Android blocks all APK installs below ~500 MB free (`Requested internal only, but not enough space`). Emptying `/sdcard/Android/.Trash/*` or trimming caches resolves it immediately.
