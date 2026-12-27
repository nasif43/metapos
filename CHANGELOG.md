# Changelog

All notable changes to MetaPOS are documented in this file.
The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## [1.1.6] - 2026-12-27

### Added
- **Excel (`.xlsx`) Import, Export & Templates for All Catalog Categories**:
  - Extended Excel import, export, sample `.xlsx` template download, and native Share support from Books to **Authors (`লেখকগণ`)**, **Publishers (`প্রকাশকগণ`)**, and **Genres (`ধরন`)** inside `CatalogEntityScreen`.
  - Pure-Dart OOXML `.xlsx` readers/writers with full Bangla UTF-8 and English column alias support:
    - **Authors:** `Name`, `Birth Year`, `Website`, `Books Count`
    - **Publishers:** `Name`, `Website`, `Note`, `Books Count`
    - **Genres:** `Name`, `Parent Genre`, `Full Name`, `Books Count` (automatically resolves or creates parent genres during import)
  - Bulk import matches existing records by name to update them in Odoo 19 while creating new entries, preserving existing optional fields when blank.

---

## [1.1.5] - 2026-12-27

### Added
- **Odoo Web-Aligned `ক্যাটালগ` (Catalog) Dropdown Menu**:
  - Replaced separate `নতুন বই` buttons on the Dashboard and POS Register with a single **ক্যাটালগ ▾ / Catalog ▾** dropdown mirroring Odoo Web POS 1:1:
    - **বই (Books)** — Full book list with search, camera ISBN lookup, stock filters, tap-to-edit, and Excel Import/Export.
    - **লেখকগণ (Authors)** — Live Odoo 19 `book.author` management (list, search, create, edit, delete with birth year, website, and book counts).
    - **মজুদ বই (In-Stock Books)** — Book list pre-filtered to currently in-stock titles (`book_qty_on_hand > 0`) for fast stock auditing and edits.
    - **প্রকাশকগণ (Publishers)** — Live Odoo 19 `book.publisher` management (list, search, create, edit, delete with website, notes, and book counts).
    - **ধরন (Genres)** — Live Odoo 19 `book.genre` management (list, search, create, edit, delete with parent genre hierarchy and book counts).
- **Book List & Edit Book Flow**:
  - Added `BookListScreen` (`/catalog/books` and `/catalog/stock-books`) where users can browse all books, filter by stock status (`All`, `In Stock`, `Low Stock`, `Out of Stock`), scan an ISBN to jump straight to a book, and tap any book to edit its title, price, stock quantity, ISBN/barcode, author(s), publisher, genre, categories, format, edition, year, pages, language, and SKU directly in Odoo 19 (`product.product.write`).
- **Excel (`.xlsx`) Import & Export**:
  - Added **Import Excel** and **Export Excel** buttons (plus sample `.xlsx` template download & native Share) directly on the Book List screen.
  - Pure-Dart OOXML `.xlsx` writer/reader with full UTF-8 Bangla script support (`Title`, `ISBN`, `Barcode`, `Price (BDT)`, `Stock Qty`, `Authors`, `Publisher`, `Genre`, `Format`, `Edition`, `Year`, `SKU`).
  - Importing automatically matches existing books by ISBN/barcode/title to update them in Odoo and creates new books (or queues them to the SQLite offline draft queue when disconnected).

### Changed & Improved
- **Android Packaging & Low-Storage Resilience**:
  - Set `android:installLocation="auto"` in `AndroidManifest.xml` and enabled R8 code & resource shrinking (`isMinifyEnabled = true`, `isShrinkResources = true`) with tailored ProGuard rules.
  - Simplified GitHub Releases to publish a single signed **`arm64-v8a`** APK download to avoid multi-APK confusion.

---

## [1.1.4] - 2026-12-27

### Added & Changed
- **Camera Icon Standardization**:
  - Replaced all barcode/QR scanner icons (`Icons.barcode_reader`, `Icons.qr_code_scanner_rounded`) across Catalog, Order History, Book Scanner, and Receipt Scanner with the camera icon (`Icons.camera_alt_rounded`).
- **Add New Books to Odoo 19 from Mobile (with Offline Draft Queue)**:
  - Added `AddBookScreen` (`/catalog/add-book`) with inline camera ISBN scanning, duplicate ISBN detection, searchable & inline-creatable Author/Publisher/Genre pickers, POS category chips, and direct Odoo 19 `product.template` creation (`is_book = true`, `available_in_pos = true`, `book_qty_on_hand`).
  - Added SQLite offline book draft queue (`local_book_drafts`) that saves new books locally when offline (or on network failure) and auto-syncs to Odoo on reconnection or manual Sync.
  - Added *"Add New Book with this ISBN"* CTA directly inside the Barcode Scanner when a scanned ISBN is not yet in the catalog, plus *"Add New Book"* in Catalog empty search results.

---

## [1.1.3] - 2026-12-21

### Changed & Fixed
- **No Hardcoded Login Defaults**:
  - Removed the baked-in `https://zskm.metaposbd.com` server and `zskm` database defaults from the login screen, the shared JSON-RPC client, and placeholder hints.
  - Login fields now start empty with generic hints; no demo username/password (`admin@admin.com` / `admin`) remain.
- **Device-Wise Connection Persistence**:
  - Server URL and Database Name are now saved to local SQLite as soon as databases are loaded, a field is submitted, or sign-in / "Load from Web" is attempted.
  - Previously saved server/DB/credentials are restored on the next launch; credentials still save only after a successful login with "Save login info" enabled.

---

## [1.1.2] - 2026-12-19

### Changed & Fixed
- **Direct Server & DB Fields on Login (5-Tap Quirk Removed)**:
  - Removed the hidden 5-tap Server & DB popup modal.
  - Restored **Server URL** (`https://zskm.metaposbd.com`), **Load Available Databases** (with inline selectable DB list and manual fallback), and **Database Name** (`zskm`) directly in the login **Connection** card alongside **Username** (`admin@admin.com` placeholder) and **Password** (`admin` placeholder).
- **Functional Save Login Info**:
  - Added a working **Save login info (`লগইন তথ্য সংরক্ষণ করুন`)** checkbox backed by SQLite.
  - Credentials are saved **only after a successful login** and pre-filled automatically on the next launch so users can tap **Sign In** and enter directly.
  - Unchecking **Save login info** immediately clears stored credentials; failed logins never persist credentials.

---

## [1.1.1] - 2026-12-19

### Fixed & Changed
- **5-Tap Server & DB Modal Stays Open Until Explicitly Closed**:
  - Set `barrierDismissible: false` and `PopScope(canPop: false)` on the 5-tap Server & DB Connection modal (plus a guard against duplicate taps) so an extra 6th tap or outside tap no longer dismisses it.
  - Added an explicit **close (`×`)** button in the modal header to dismiss it intentionally.
- **Updated Default Server, Database & Login Placeholders**:
  - Changed the default server URI to `https://zskm.metaposbd.com` and default database to `zskm`.
  - Updated login input placeholders (`hintText`) to `admin@admin.com` (username) and `admin` (password) while keeping the fields empty (no pre-filled values).

---

## [1.1.0] - 2026-12-17

### Changed & Added
- **Production Readiness & Live Server Database Selection**:
  - Updated the 5-tap Server & DB Connection dialog so entering a Connection URI discovers and lists available databases from the server (`/web/database/list`, `/jsonrpc`, or subdomain probe fallback) for selection.
  - Replaced all pre-filled demo login and server defaults (`demostore.metaposbd.com`, `demostore`, `admin`) with empty production inputs and clean `hintText` placeholders.
  - Replaced remaining demo labels across Dashboard (`Cloud Synced`, live store name), Catalog (`Counter` / live config name), Receipts (`userName`, live POS name), Order Detail, and Thermal Printer headers (`MetaPOS BD`).

---

## [1.0.9] - 2026-12-17

### Changed & Fixed
- **Simplified Login Screen & Web Book Store Sync**:
  - Simplified `SessionLoginScreen` to show only **Username**, **Password**, and **Book Store** (`বুক স্টোর`).
  - Removed hardcoded previous fallback store/register names (`বইমেলা স্টল ১`, `Book Fair Stall 1`, `নীলক্ষেত শাখা`, `Nilkhet Branch`, `অমর একুশে বইমেলা`); Book Stores (`pos.config`) and company name are now dynamically fetched from Odoo Web and cached locally in SQLite.
  - Hidden **Server URL** and **Database Name** fields from the login screen — revealed only inside a modal settings dialog after tapping the header/logo **5 times**.
  - Removed Opening Float input and the non-functional Remember Login checkbox from the login screen.

---

## [1.0.8] - 2026-12-15

### Fixed & Added
- **BUG-016 — Decimal Dot Formatting (`2.05`)**:
  - Added locale-independent `CurrencyFormatter.formatDecimal(...)` so **অর্ডার প্রতি বই (Books per Order)** and decimal metrics always render with a dot (`.`) separator (e.g. `2.05`), never a comma (`,`), across the Dashboard, Sales Report sheet, print summary, and PDF report.
- **BUG-017 — Automatic Customer Account Adjustment on Product Replacement**:
  - Dynamically resolved Odoo `pos.payment.method` types (`Cash`, `Card`, `Customer Account` / `pay_later`) instead of hardcoded return tenders.
  - Added **Refund vs Replace Product (পণ্য পরিবর্তন)** mode to `ReturnProcessBottomSheet` — selecting replacement automatically credits Odoo's `Customer Account` and starts a replacement cart carrying the returned balance.
  - Updated `CheckoutPaymentScreen`, `CatalogMasterScreen`, and `CartOrderScreen` to auto-adjust the Customer Account balance against the replacement order total (with automatic split payment for any difference and zero manual amount entry).
- **BUG-018 — Clean Inline Fixed-Amount Discount & BDT Discount on Invoice**:
  - Added a non-scrambling inline **Fixed Discount (`৳` BDT)** counter input (and `%` / `৳` line-discount toggle) in `CartOrderScreen` using a persistent controller that preserves typed digits and cursor position.
  - Added `OrderModel.totalDiscountAmount` & `grossSubtotal` (covering both line `%` discounts and Odoo Web negative `[DISC]` lines) and rendered the **Total Discount (`মোট ছাড়`) BDT** amount clearly across digital receipts, printable/downloadable PDF invoices, Order Detail, and thermal printouts.

---

## [1.0.7] - 2026-12-09

### Fixed
- **Consistent Production Release APK Signing**:
  - Replaced ephemeral per-runner `debug.keystore` signing on CI with a persistent dedicated MetaPOS release keystore (`CN=MetaPOS BD`) loaded via `android/key.properties` and GitHub Secrets, enabling both v1 and v2 APK signature schemes.
  - Resolves *"App not installed"* signature mismatch errors across CI releases (`v1.0.7` and all future updates upgrade cleanly in-place).
  - *Note:* If upgrading from a prior debug-signed build (`v1.0.4`/`v1.0.5`/`v1.0.6`), uninstall the old debug-signed app (and clear file manager Trash) once before installing `v1.0.7`.

---

## [1.0.6] - 2026-12-09

### Changed & Fixed
- **1:1 Odoo Web/Desktop Dashboard Parity (`book.fair.dashboard`)**:
  - Removed non-Desktop KPIs (**বিক্রিত শিরোনাম / Sold Titles** and **গড় অর্ডার মূল্য / Average Basket**) from dashboard UI, reports, and PDF output.
  - Reconciled the 7 Desktop KPIs (`আয়`, `অর্ডার`, `বিক্রয়কৃত বই`, `অর্ডার প্রতি বই`, `ছাড়`, `ফেরত`, and `ক্যাটালগ বই`) against `get_dashboard_data` and removed the hardcoded `121` catalog fallback.
  - Replaced **ঘন্টা প্রতি বিক্রয়** (Hourly Sales) chart with **দৈনিক আয়** (Daily Income) alongside Hourly Orders.
  - Added **Counter-Wise Filtering (`সকল কাউন্টার` / single / multi-counter)** via `book.fair.dashboard.get_filters` and matched Desktop date presets (`আজ`, `গতকাল`, `৭ দিন`, `৩০ দিন`, `এই মাস`, `এই বছর`, custom) using explicit `Asia/Dhaka` (UTC+6) calendar bounds and filter-keyed caching.
- **Sales / Order Report Print, Itemized Book List & Android Public Downloads PDF**:
  - Fixed **Report Print (`রিপোর্ট প্রিন্ট`)** button in `SalesReportSheet` to print directly via Android's native print spooler (`Printing.layoutPdf`).
  - Added full itemized **Sold Books + Quantities (`বই লিস্ট + পরিমান`)** from `book.sale.report.formatted_read_group` into `SalesReportSheet`, report copy text, print, and A4 PDF export (plus hydrated stub order lines in past Order Detail).
  - Implemented Android `MediaStore.Downloads` native MethodChannel (`MainActivity.kt`) so exported PDFs appear visibly inside the device's public **Downloads** app on Android 11–17 (`targetSdk = 36`).

---

## [1.0.5] - 2026-12-07

### Fixed
- **Unique Order Reference Per Order (`posReference`)**:
  - Added `OfflineQueueRepository.getNextSequenceNumber(sessionId)` and wired it into `CheckoutPaymentScreen` so every new order receives a strictly increasing sequence number instead of reusing `1`.
- **Readable Bengali Script in Generated PDFs**:
  - Added `ReceiptPdfService._shapedText` using Flutter's native HarfBuzz/Skia text shaper (`TextPainter` rendered at 3x DPI) for any Bengali store, cashier, customer, product, or payment text so conjuncts and vowel signs render cleanly instead of garbled/detached glyphs.
- **Repeated PDF Downloads & In-App Download Feedback**:
  - Added `ReceiptPdfService.resolveUniqueFile` so clicking **PDF** multiple times saves distinct files (`...pdf`, `... (1).pdf`, `... (2).pdf`, etc.) instead of silently overwriting the first file.
  - Added immediate in-app download progress feedback (`Downloading PDF...` / `পিডিএফ ডাউনলোড হচ্ছে...` SnackBar + `Saving...` button state) in `ReceiptActionBar`.

---

## [1.0.4] - 2026-12-05

### Added
- **Real Receipt Printing, Sharing & PDF Download**:
  - Added `ReceiptPdfService` generating 80mm POS receipt and refund voucher PDFs with bundled Unicode fonts (`Roboto` + `NotoSansBengali`) for both English and Bengali text.
  - **Print**: Connected directly to Android's native Print framework (`printing` / `PrintManager`) for printing via configured system/Wi-Fi/Mopria printers or OS Save-as-PDF.
  - **Share**: Added native OS Share Sheet integration (`share_plus`) to share the generated receipt PDF directly via WhatsApp, email, or other apps.
  - **Download as PDF**: Added one-tap PDF export saving receipts to the device `Downloads` folder (with app documents fallback under scoped storage).
  - Integrated `ReceiptActionBar` on both `OrderSuccessReceiptScreen` (generated bills & refund vouchers) and `OrderDetailScreen` (past orders).

---

## [1.0.3] - 2026-11-25

### Fixed
- **Android 15+ Edge-to-Edge Navigation Bar Overlap**:
  - Added `SafeArea(top: false)` across all sticky bottom docks, checkout bars, and screen bodies (`catalog_master_screen`, `cart_order_screen`, `order_detail_screen`, `order_success_receipt_screen`, `dashboard_screen`, `order_history_screen`, `customer_selector_screen`) so 3-button navigation bars on Android 15/16/17 (e.g., Samsung One UI) never cover interactive buttons.
- **Live POS Session & Payment Method Binding**:
  - Added automatic active session resolution (`ensureActiveSession`) and removed hardcoded fallback session ID `23`.
  - Dynamically resolved `pos.payment.method` IDs per active POS counter config instead of hardcoding `1` and `2`, fixing silent sync rejections.
- **Accurate Sync Status & User-Focused Error Messages**:
  - Stopped disguising server sync failures as *"Queued Locally • Offline"* on the receipt screen; failed syncs now show a clear retry prompt with a one-tap **Retry Sync** button.
  - Added `UserErrorMessage.format` across all providers and screens so cashiers never see raw technical stack traces or backend internals.

### Changed
- **Latent Offline-First Mode**:
  - Removed the manual Offline Mode switch from the login screen; offline queuing now activates automatically only when the device loses network connectivity.

---

## [1.0.2] - 2026-11-25

### Fixed
- **Android Package Downgrade Installation Failure**:
  - Fixed `INSTALL_FAILED_VERSION_DOWNGRADE` ("App not installed as package appears to be invalid") on devices upgrading from split-ABI builds (`v1.0.0-arm64-v8a` which had `versionCode: 2001`).
  - Bumped base version code to `2003` so all split builds (`arm64-v8a`: `4003`, `armeabi-v7a`: `3003`) and universal builds (`2003`) seamlessly upgrade over any previous release.
  - Published dedicated architecture-optimized release assets (`metapos-v1.0.2-arm64-v8a-release.apk` ~29MB) alongside universal fallback (`~80MB`).

### Changed
- **Purged Mock Presets & Simulated Hardware**:
  - Removed all fake Bluetooth printer devices (`POS-58BT`, `MPT-II Thermal`), simulated delays, and fake scanner preset chips.
  - Connected real Odoo 19 `report.point_of_sale.report_saledetails.get_sale_details` backend service.

---

## [1.0.1] - 2026-11-24

### Added
- **In-App Sales Report Generation & ESC/POS Thermal Printing**:
  - Added `SalesReportSheet` bottom modal showing daily sales summary, category breakdown, cash vs MFS split, and top selling titles.
  - Added Bluetooth thermal receipt printing via `PrinterProvider` with ESC/POS formatting (58mm/80mm roll width support).
  - Added one-tap "প্রতিবেদন কপি করুন" (Copy Report) to system clipboard for sharing via WhatsApp/email.
  - Added dedicated quick action triggers in Dashboard AppBar and Hero Banner.
- **Immediate Checkout Feedback & Dynamic Cart Dock**:
  - Added floating SnackBar feedback with instant `"কার্ট দেখুন ›"` action button when books are added.
  - Made the sticky bottom cart dock fully tappable with `InkWell` to transition immediately to checkout.
- **QA Documentation & Traceability**:
  - Added QA audit resolution matrices in `docs/feedback-implementation-status.md`, `docs/feedback-implementation-status.html`, and updated `docs/feedback-from-mrinmoyandiftekhar.xlsx`.

### Fixed
- **Dashboard History Navigation**:
  - Resolved infinite dialog recursion in `_showOrdersDetails` where clicking "অর্ডার হিস্টোরি ও রিসিট দেখুন" previously re-opened the bottom sheet instead of navigating to `/history`.
- **Demo Store Backend Synchronization**:
  - Fixed disconnect where dashboard counters displayed zeroes on initial login before an order was placed.
  - Linked active POS session telemetry (`বই মেলা/00052`, Session ID 75) and live catalog count (121 books) directly to dashboard state.
  - Added live "ডেমো স্টোর সিঙ্কড" status badge in the hero banner.
- **Dashboard KPI Cards & Count Parity**:
  - Updated KPI Card 7 from "Customers: 0" to "ক্যাটালগ বই" (Catalog Books: 121), matching live Odoo inventory.
  - Updated Total Orders card subtitle to show active booth session order count (`সেশনে: X টি`).
- **Product Card Mobile Button Layout**:
  - Replaced rigid, overflowing button layout on product cards with responsive `+ যোগ` (Add) button and compact `[-] qty [+]` stepper fitting small mobile screens.
- **Catalog Category Filtering**:
  - Filtered out default Odoo demo categories (`Misc`, `Miscellaneous`, `Desks`, `Chairs`) from both `OdooCatalogService` and `CatalogProvider`.

### Performance
- **Search Debouncing & TTL Caching**:
  - Debounced catalog search inputs (300ms) to eliminate redundant filtering cycles during rapid typing.
  - Implemented 60-second TTL cache for catalog fetches to reduce unnecessary backend round-trips.
  - Added memory bounds for cover image decodes to lower RAM footprint on low-spec mobile POS devices.

---

## [1.0.0] - 2026-11-22

### Added
- **Multi-Cart Walk-in Concurrency**:
  - Cashiers can maintain multiple active customer carts simultaneously without losing state.
  - Horizontal scrolling tab bar with active badges, item counters, cart switching, custom renaming via long-press, and discard guards.
- **Hardware Camera Barcode & QR Scanner**:
  - Integrated `mobile_scanner` with native camera feed for scanning physical book barcodes, ISBNs, and customer receipt tickets.
  - Hardware controls: real-time flash/torch toggle and rear/front camera switching.
  - Added dedicated Order & Receipt camera scanner for the returns/refunds workflow.
- **Full Returns & Refunds (Odoo 19 Connected)**:
  - SQLite schema v4 persistence for local and queued returns.
  - Order history screen (`/orders` & `/history`) with search, filter chips (`সব`, `ফেরতযোগ্য`, `রিফান্ড`), and barcode lookup.
  - Order details screen (`/orders/detail`) with per-line refundable quantity bounding (`max(0, qty - refunded_qty)`).
  - Bottom sheet return flow with quantity steppers and payout tender selection (Cash, Bank, bKash).
  - Reverse stock synchronization and Odoo 19 `pos.order` refund payload compliance.
- **Interactive Dashboard with Live Drill-Downs**:
  - Dynamic KPI cards displaying real-time session telemetry.
  - Modal drill-downs for payments breakdown, top-selling titles, genre distribution, and cashier telemetry.
  - Hourly sales and order volume histograms.
- **High-Resolution Book Covers**:
  - Switched catalog image ingestion to 256px resolution with `BoxFit.contain` canvas rendering, eliminating blurry and cropped covers.

### Changed
- **Branding & White-Labeling**:
  - Removed all third-party ERP/Odoo branding across headers, footers, receipts, and login screens.
  - Updated branding to **MetaPOS • Smart Retail POS**.
  - Server status updated to "Server Online • Connected" and sync pill updated to "Synced with Cloud".
- **Number & Currency Formatting**:
  - Replaced abbreviated "K" notation with full localized integer digit display (e.g. `৳ 1,500`, `৳ 5,000`).
- **Checkout Keypad Ergonomics**:
  - When tapping "Exact" (`সঠিক পরিমাণ`), entering any digit now immediately replaces the total instead of appending to it.
- **Bangla Localization Refinements**:
  - Changed KPI title from `মোট বিক্রয়` to `দৈনিক আয়` (Daily Sales).
  - Changed histogram section title from `ঘণ্টাওয়ারী পরিসংখ্যান` to `ঘণ্টা প্রতি পরিসংখ্যান`.
  - Updated chart labels to `ঘণ্টা প্রতি বিক্রয়` and `ঘণ্টা প্রতি অর্ডার`.
  - Updated order history scanner button to `Icons.barcode_reader`.
- **Dashboard Cleanup**:
  - Removed the duplicate Point of Sale banner button in the dashboard hero header; POS is cleanly launched via the floating action button.
- **Tester Credentials**:
  - Pre-filled login credentials updated to `admin` / `admin` for human testing ease.

---

## [1.0.7] - 2026-12-09

### Fixed
- **Consistent Production Release APK Signing**:
  - Replaced ephemeral per-runner `debug.keystore` signing on CI with a persistent dedicated MetaPOS release keystore (`CN=MetaPOS BD`) loaded via `android/key.properties` and GitHub Secrets, enabling both v1 and v2 APK signature schemes.
  - Resolves *"App not installed"* signature mismatch errors across CI releases (`v1.0.7` and all future updates upgrade cleanly in-place).
  - *Note:* If upgrading from a prior debug-signed build (`v1.0.4`/`v1.0.5`/`v1.0.6`), uninstall the old debug-signed app (and clear file manager Trash) once before installing `v1.0.7`.

---

## [1.0.6] - 2026-12-09

### Changed & Fixed
- **1:1 Odoo Web/Desktop Dashboard Parity (`book.fair.dashboard`)**:
  - Removed non-Desktop KPIs (**বিক্রিত শিরোনাম / Sold Titles** and **গড় অর্ডার মূল্য / Average Basket**) from dashboard UI, reports, and PDF output.
  - Reconciled the 7 Desktop KPIs (`আয়`, `অর্ডার`, `বিক্রয়কৃত বই`, `অর্ডার প্রতি বই`, `ছাড়`, `ফেরত`, and `ক্যাটালগ বই`) against `get_dashboard_data` and removed the hardcoded `121` catalog fallback.
  - Replaced **ঘন্টা প্রতি বিক্রয়** (Hourly Sales) chart with **দৈনিক আয়** (Daily Income) alongside Hourly Orders.
  - Added **Counter-Wise Filtering (`সকল কাউন্টার` / single / multi-counter)** via `book.fair.dashboard.get_filters` and matched Desktop date presets (`আজ`, `গতকাল`, `৭ দিন`, `৩০ দিন`, `এই মাস`, `এই বছর`, custom) using explicit `Asia/Dhaka` (UTC+6) calendar bounds and filter-keyed caching.
- **Sales / Order Report Print, Itemized Book List & Android Public Downloads PDF**:
  - Fixed **Report Print (`রিপোর্ট প্রিন্ট`)** button in `SalesReportSheet` to print directly via Android's native print spooler (`Printing.layoutPdf`).
  - Added full itemized **Sold Books + Quantities (`বই লিস্ট + পরিমান`)** from `book.sale.report.formatted_read_group` into `SalesReportSheet`, report copy text, print, and A4 PDF export (plus hydrated stub order lines in past Order Detail).
  - Implemented Android `MediaStore.Downloads` native MethodChannel (`MainActivity.kt`) so exported PDFs appear visibly inside the device's public **Downloads** app on Android 11–17 (`targetSdk = 36`).

---

## [1.0.5] - 2026-12-07

### Fixed
- **Unique Order Reference Per Order (`posReference`)**:
  - Added `OfflineQueueRepository.getNextSequenceNumber(sessionId)` and wired it into `CheckoutPaymentScreen` so every new order receives a strictly increasing sequence number instead of reusing `1`.
- **Readable Bengali Script in Generated PDFs**:
  - Added `ReceiptPdfService._shapedText` using Flutter's native HarfBuzz/Skia text shaper (`TextPainter` rendered at 3x DPI) for any Bengali store, cashier, customer, product, or payment text so conjuncts and vowel signs render cleanly instead of garbled/detached glyphs.
- **Repeated PDF Downloads & In-App Download Feedback**:
  - Added `ReceiptPdfService.resolveUniqueFile` so clicking **PDF** multiple times saves distinct files (`...pdf`, `... (1).pdf`, `... (2).pdf`, etc.) instead of silently overwriting the first file.
  - Added immediate in-app download progress feedback (`Downloading PDF...` / `পিডিএফ ডাউনলোড হচ্ছে...` SnackBar + `Saving...` button state) in `ReceiptActionBar`.

---

## [1.0.4] - 2026-12-05

### Added
- **Real Receipt Printing, Sharing & PDF Download**:
  - Added `ReceiptPdfService` generating 80mm POS receipt and refund voucher PDFs with bundled Unicode fonts (`Roboto` + `NotoSansBengali`) for both English and Bengali text.
  - **Print**: Connected directly to Android's native Print framework (`printing` / `PrintManager`) for printing via configured system/Wi-Fi/Mopria printers or OS Save-as-PDF.
  - **Share**: Added native OS Share Sheet integration (`share_plus`) to share the generated receipt PDF directly via WhatsApp, email, or other apps.
  - **Download as PDF**: Added one-tap PDF export saving receipts to the device `Downloads` folder (with app documents fallback under scoped storage).
  - Integrated `ReceiptActionBar` on both `OrderSuccessReceiptScreen` (generated bills & refund vouchers) and `OrderDetailScreen` (past orders).

---

## [1.0.3] - 2026-11-25

### Fixed
- **Android 15+ Edge-to-Edge Navigation Bar Overlap**:
  - Added `SafeArea(top: false)` across all sticky bottom docks, checkout bars, and screen bodies (`catalog_master_screen`, `cart_order_screen`, `order_detail_screen`, `order_success_receipt_screen`, `dashboard_screen`, `order_history_screen`, `customer_selector_screen`) so 3-button navigation bars on Android 15/16/17 (e.g., Samsung One UI) never cover interactive buttons.
- **Live POS Session & Payment Method Binding**:
  - Added automatic active session resolution (`ensureActiveSession`) and removed hardcoded fallback session ID `23`.
  - Dynamically resolved `pos.payment.method` IDs per active POS counter config instead of hardcoding `1` and `2`, fixing silent sync rejections.
- **Accurate Sync Status & User-Focused Error Messages**:
  - Stopped disguising server sync failures as *"Queued Locally • Offline"* on the receipt screen; failed syncs now show a clear retry prompt with a one-tap **Retry Sync** button.
  - Added `UserErrorMessage.format` across all providers and screens so cashiers never see raw technical stack traces or backend internals.

### Changed
- **Latent Offline-First Mode**:
  - Removed the manual Offline Mode switch from the login screen; offline queuing now activates automatically only when the device loses network connectivity.

---

## [1.0.2] - 2026-11-25

### Fixed
- **Android Package Downgrade Installation Failure**:
  - Fixed `INSTALL_FAILED_VERSION_DOWNGRADE` ("App not installed as package appears to be invalid") on devices upgrading from split-ABI builds (`v1.0.0-arm64-v8a` which had `versionCode: 2001`).
  - Bumped base version code to `2003` so all split builds (`arm64-v8a`: `4003`, `armeabi-v7a`: `3003`) and universal builds (`2003`) seamlessly upgrade over any previous release.
  - Published dedicated architecture-optimized release assets (`metapos-v1.0.2-arm64-v8a-release.apk` ~29MB) alongside universal fallback (`~80MB`).

### Changed
- **Purged Mock Presets & Simulated Hardware**:
  - Removed all fake Bluetooth printer devices (`POS-58BT`, `MPT-II Thermal`), simulated delays, and fake scanner preset chips.
  - Connected real Odoo 19 `report.point_of_sale.report_saledetails.get_sale_details` backend service.

---

## [1.0.1] - 2026-11-24

### Added
- **In-App Sales Report Generation & ESC/POS Thermal Printing**:
  - Added `SalesReportSheet` bottom modal showing daily sales summary, category breakdown, cash vs MFS split, and top selling titles.
  - Added Bluetooth thermal receipt printing via `PrinterProvider` with ESC/POS formatting (58mm/80mm roll width support).
  - Added one-tap "প্রতিবেদন কপি করুন" (Copy Report) to system clipboard for sharing via WhatsApp/email.
  - Added dedicated quick action triggers in Dashboard AppBar and Hero Banner.
- **Immediate Checkout Feedback & Dynamic Cart Dock**:
  - Added floating SnackBar feedback with instant `"কার্ট দেখুন ›"` action button when books are added.
  - Made the sticky bottom cart dock fully tappable with `InkWell` to transition immediately to checkout.
- **QA Documentation & Traceability**:
  - Added QA audit resolution matrices in `docs/feedback-implementation-status.md`, `docs/feedback-implementation-status.html`, and updated `docs/feedback-from-mrinmoyandiftekhar.xlsx`.

### Fixed
- **Dashboard History Navigation**:
  - Resolved infinite dialog recursion in `_showOrdersDetails` where clicking "অর্ডার হিস্টোরি ও রিসিট দেখুন" previously re-opened the bottom sheet instead of navigating to `/history`.
- **Demo Store Backend Synchronization**:
  - Fixed disconnect where dashboard counters displayed zeroes on initial login before an order was placed.
  - Linked active POS session telemetry (`বই মেলা/00052`, Session ID 75) and live catalog count (121 books) directly to dashboard state.
  - Added live "ডেমো স্টোর সিঙ্কড" status badge in the hero banner.
- **Dashboard KPI Cards & Count Parity**:
  - Updated KPI Card 7 from "Customers: 0" to "ক্যাটালগ বই" (Catalog Books: 121), matching live Odoo inventory.
  - Updated Total Orders card subtitle to show active booth session order count (`সেশনে: X টি`).
- **Product Card Mobile Button Layout**:
  - Replaced rigid, overflowing button layout on product cards with responsive `+ যোগ` (Add) button and compact `[-] qty [+]` stepper fitting small mobile screens.
- **Catalog Category Filtering**:
  - Filtered out default Odoo demo categories (`Misc`, `Miscellaneous`, `Desks`, `Chairs`) from both `OdooCatalogService` and `CatalogProvider`.

### Performance
- **Search Debouncing & TTL Caching**:
  - Debounced catalog search inputs (300ms) to eliminate redundant filtering cycles during rapid typing.
  - Implemented 60-second TTL cache for catalog fetches to reduce unnecessary backend round-trips.
  - Added memory bounds for cover image decodes to lower RAM footprint on low-spec mobile POS devices.

---

### Releases & Artifacts
Versioned release builds are archived in `dist/releases/`:
- `dist/releases/v1.0.0/metapos-v1.0.0-arm64-v8a-release.apk` (28 MB)
- `dist/releases/v1.0.0/metapos-v1.0.0-universal-release.apk` (77 MB)
