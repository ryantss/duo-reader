# iPhone Duo comic and ebook reader - functionality plan

Status: planning only. Written 8 Dec 2026 (SGT). No code, no repo, no GitHub writes, no sign-ups.
Owner of decisions: Ryan. Section 10 lists what he needs to decide.

Note on process: the poteto-mode, unslop and principle-* skill files named in the brief did not exist on the box at /home/box/agent-data/plugins/pstack/..., so I could not read them. The plan follows their spirit as I understand it: experience first, core types before features, one verifiable step at a time.

How to read confidence labels:
- **[verified]** I read it in a source during this research (link given).
- **[derived]** I calculated it from verified numbers. The maths is shown.
- **[memory]** I know it from general knowledge but did not check it in this pass. Confirm before relying on it.
- **[unconfirmed]** Sources disagree, or only third parties claim it.

---

## 1. Goal

A native reader app for the owner's iPhone Duo that opens most comic and ebook files he owns, reads them well on both displays and in every fold pose, and remembers where he stopped.

Scope rules:
- Files he owns, DRM-free only. DRM-protected Kindle books (AZW/AZW3/KFX bought from Amazon), Adobe DRM EPUB and Readium LCP books will not open. The app will say so plainly instead of failing silently.
- Personal use first. No App Store release, no paid accounts, no store features in the first versions.
- MOBI and AZW3/KF8 are required in the MVP (Ryan's instruction).

---

## 2. iPhone Duo facts

Ryan bought his on 4 Dec 2026. It went on sale 23 Oct 2026.

### 2.1 Hardware

| Fact | Value | Confidence | Source |
|---|---|---|---|
| Announced / on sale | 9 Sep 2026 / 23 Oct 2026 | [verified] | [Apple newsroom](https://www.apple.com/newsroom/2026/09/apple-unveils-iphone-duo/) |
| Inner display | 7.6 in folding OLED, 1878 x 2670 px, 430 ppi, nano-texture matte finish | [verified] | [Apple Japan tech specs](https://support.apple.com/ja-jp/148588), [GSMArena](https://www.gsmarena.com/apple_iphone_duo_fold-13804.php) |
| Outer display | 5.4 in OLED, 1398 x 2034 px, 460 ppi | [verified] | same two sources |
| Both displays | ProMotion up to 120 Hz, Always-On, 3000 nits peak, True Tone, P3 | [verified] | [Apple Japan tech specs](https://support.apple.com/ja-jp/148588) |
| Aspect ratio | Same on both, about 1 : 1.4 (Apple calls it the same ratio; press quote 1.4:1 and 1:1.4) | [verified] | [Ars Technica](https://arstechnica.com/gadgets/2026/09/apples-long-rumored-foldable-becomes-reality-with-the-2000-iphone-duo/), [Wirecutter](https://www.nytimes.com/wirecutter/reviews/apple-iphone-duo-folding-phone-first-impressions/) |
| Open size | 164.6 x 117.8 x 5.2 mm | [verified] | [Apple Japan tech specs](https://support.apple.com/ja-jp/148588) |
| Closed size | 84.1 x 117.8 x 11.3 mm | [verified] | same |
| Chip | A20 Pro | [verified] | [Apple newsroom](https://www.apple.com/newsroom/2026/09/apple-unveils-iphone-duo/) |
| OS shipped | iOS 27.1, upgradable to 27.2 | [verified] (GSMArena) | [GSMArena](https://www.gsmarena.com/apple_iphone_duo_fold-13804.php) |
| RAM | 12 GB reported | [unconfirmed] - Apple does not list RAM | [iphoneduoguide](https://iphoneduoguide.com/buy/full-specifications) |
| Pencil | USB-C Apple Pencil on both displays (no hover) | [verified] | [Apple Japan tech specs](https://support.apple.com/ja-jp/148588) |
| Handoff | What is on the outer screen moves to the inner one when opened | [verified] | [Wirecutter](https://www.nytimes.com/wirecutter/reviews/apple-iphone-duo-folding-phone-first-impressions/) |

### 2.2 Size in points (what code sees)

| Display | Points | Confidence |
|---|---|---|
| Outer | 466 x 678 | agreed by two third-party sources |
| Inner | 669 x 951 (iphoneduosupport.com) **or** 626 x 890 (appleduo.lol, citing a developer) | [unconfirmed] - the two sources disagree |

Sources: [iphoneduosupport.com](https://iphoneduosupport.com/specs/), [appleduo.lol](https://appleduo.lol/blog/iphone-duo-size-classes). Apple tells developers not to hardcode sizes anyway ([Apple docs](https://developer.apple.com/documentation/technologyoverviews/preparing-your-app-for-iphone-duo)). The app never uses these numbers. The first simulator run will settle it.

### 2.3 What a comic page looks like on it [derived]

Inner display physical size: 1878 px / 430 ppi = 4.37 in wide, 2670 / 430 = 6.21 in tall (111 x 158 mm). A typical manga tankobon is about 113 x 176 mm [memory], so the inner display shows a manga page at nearly real size.

Page fit, using a comic page of ratio 1 : 1.5 (typical US comic and manga, [memory]) on a 1 : 1.42 screen:
- **Inner, portrait, one page:** page is height-limited and fills about 95% of screen width. Almost no bars. A tall phone (about 1 : 2.17, iPhone 18 Pro) wastes far more.
- **Inner, landscape, two pages side by side:** two pages are 1.33 screen-heights wide, the screen is 1.42 wide, so a spread fills about 94% of the width. This is the best case on the device. Landscape single page only uses about 47% of the width, so landscape should default to two pages.
- **Outer, portrait:** same shape, smaller. 5.4 in diagonal is readable for text-light pages. Dense western comics will need zoom.
- **Outer, landscape:** can show one page filling the width only by cropping. Default to single page in portrait and fit-width scroll in landscape.

### 2.4 Apple APIs for the displays and fold

All from Apple developer pages unless noted. Needs the **iOS 27.1 SDK / Xcode 27.1** to get full-screen layout on the inner display. Apps built with older SDKs run letterboxed ([Apple Developer: Prepare](https://developer.apple.com/iphone-duo/prepare/), [Apple docs](https://developer.apple.com/documentation/technologyoverviews/preparing-your-app-for-iphone-duo)).

| Need | API | Confidence |
|---|---|---|
| Know which display / how much room | Size classes. Outer: compact width, regular height in portrait, compact/compact in landscape. Inner: regular/regular in every orientation. Do not use orientation, idiom or UIScreen.main for layout. | [verified] ([wwdc.ai mirror of Apple Tech Talk 111461](https://wwdc.ai/iphone-duo/111461)); the per-pose table is from [appleduo.lol](https://appleduo.lol/blog/iphone-duo-size-classes) [unconfirmed] |
| Keep content off the fold | `ReservedRegion` / `GeometryProxy.reservedRegions(kind:)` (SwiftUI), `UIViewReservedRegion` (UIKit). Fold = "division" region, active only when partly folded, zero width when flat. | [verified] ([Tech Talk 111463](https://wwdc.ai/iphone-duo/111463), [Apple docs](https://developer.apple.com/documentation/technologyoverviews/preparing-your-app-for-iphone-duo)) |
| Two panes that follow the fold | `ArrangementView` (SwiftUI) / `UIArrangementViewController`, styles `.split` and `.overlay`. In book pose the split divider sits on the fold. | [verified] |
| Hinge angle / state for effects | `onHingeChange` (SwiftUI), `UIHingeInteraction` (UIKit). Status: closed, partiallyOpen, fullyOpen. Apple says use it for effects, not layout. No trait for posture. | [verified] ([Tech Talk 111464](https://developer.apple.com/videos/play/tech-talks/111464/), [examples repo](https://github.com/artemnovichkov/iPhone-Duo-by-Examples)) |
| Toolbars | System shows toolbars vertically at the side on the outer display and in some inner poses. Use real `toolbar` / `NavigationStack` / `TabView`; give items icons. | [verified] |
| Multi-window | First iPhone with multiple app windows (inner display only). Two apps side by side. | [verified] ([Tech Talk 111464](https://developer.apple.com/videos/play/tech-talks/111464/)) |
| Show different content on both displays at once | "Scene accessories". Only `CameraCaptureAccessory` is documented. A generic reader accessory on the outer display while the inner one is in use is **not confirmed**. | [unconfirmed] |
| Fold/unfold app state | Process stays alive. It is a size change, not a scene disconnect. | [verified] ([Apple forum summary](https://developer.apple.com/forums/thread/847644)) |
| Test | iPhone Duo simulator in Xcode 27.1 DeviceHub, with open / close / rotate / fold controls | [verified] |

Poses Apple describes: closed, open portrait, open landscape, partially folded like a book (fold vertical, landscape), partially folded like a laptop / tabletop (fold horizontal, portrait), standing on edges like a tent ([Chonky blog summary of Apple's guide](https://getchonky.app/blog/iphone-duo-poses-explained/), [DuoApps patterns](https://www.duoapps.com/patterns/the-fold/)).

### 2.5 What I could not confirm
- Exact inner point size (see 2.2).
- Whether an app can use the outer display as a second screen while the inner display is open. Nothing in Apple's pages says yes for non-camera apps.
- Real fold behaviour. I have not held or tested the device. Everything about the fold comes from documentation and simulator-based write-ups.
- RAM available to an app.

---

## 3. Reference apps

Researched this pass: Panels, Chunky, KyBook 3, Mihon/Paperback and the Komga/Kavita ecosystem. The rest are from general knowledge and flagged as such. I did not research Marvin, Apple Books, Kindle, Readera, Moon+ Reader, Perfect Viewer, ComicScreen or CDisplayEx in depth. For the MVP they matter less than the first five.

### 3.1 Per-app notes, with what to copy

| App | Platform | Standout features | Worth copying |
|---|---|---|---|
| **Panels** ([site](https://www.panels.app/), [App Store](https://apps.apple.com/fi/app/panels-comic-reader/id1236567663), [compare guide](https://rottenwifi.com/best-comic-book-reader-apps-for-iphone-and-ipad-2026/)) | iPhone, iPad, Mac. Already supports Duo since 3.13.9 | CBR, CBZ, CB7, PDF, comic EPUB, WebP. Panel-by-panel view. Vertical scroll. Single/double page. Page curl. One-finger zoom. OPDS 1.2. Komga/Kavita progress write-back. iCloud folder as a library. Thumbnail carousel with "group from this page on" to fix double-page pairing. Live Text. On-device translation. Panels 4 adds Dual View (full page beside the current panel), large panels shown in parts. Some features are paid. | Thumbnail carousel with pairing fix. iCloud folder as library. Dual View (fits the Duo fold well). Cover alone, wide pages alone, automatic one or two pages by screen shape. Progress write-back to Komga/Kavita. Tap any panel on page to jump to it. |
| **Chunky** ([App Store](https://apps.apple.com/xk/app/chunky-comics-reader/id6800867682)) | Mac, iPad, iPhone, Apple TV (current listing; an older guide said iPad only) | Automatic or manual spreads with cover alone. LTR/RTL per comic. Separate page-turn styles for tap and swipe. Dedicated one-hand tap zones. Auto-crop white borders. Fix tint and contrast on yellowed pages. Upscale low-res pages. Fit page vs fit width, separate for single and double. Select and share one panel. Two-finger brightness. Import folders of images. WebDAV, OPDS, Wi-Fi upload server. Parental lock. | Image clean-up controls (crop, tint, contrast). Fit mode separate for single and double. Folder of loose images becomes a comic. Wi-Fi upload page (v2). Share a single panel. |
| **Mihon / Tachiyomi and Paperback** ([Mihon guide](https://tachiyomiguide.com/mihon-app-guide/), [Mihon double-page PR](https://github.com/mihonapp/mihon/pull/3645), [Komga readers list](https://komga.org/docs/category/readers)) | Android (Mihon). Paperback is iOS. | Reading modes: paged RTL, paged LTR, paged vertical, long strip, long strip with gaps. Per-series mode override. Tap-zone layouts (Default, L-shaped, Kindle-ish, Edge, Right and Left). Crop borders. Volume keys. Background colour. Side padding for strips. Double-page: Single / Double / Automatic, shift-by-one, invert, centre margin; wide pages get their own slot. | Per-series reading mode override. Tap-zone presets. Webtoon long-strip with side padding. The double-page settings set (auto, shift, invert, gutter). |
| **KyBook 3** ([site](https://kybook-reader.com/), [listing summary](https://apprecs.com/ios/1348198785/kybook-3-ebook-reader)) | iOS | Widest format list (EPUB, FB2, TXT, RTF, PDF, DjVu, CBR/CBZ/CBT, MOBI/AZW3, audiobooks). OPDS and Calibre server. iCloud, Dropbox, Drive, OneDrive, SMB, WebDAV. Themes, curl/slide/scroll, auto-scroll, TTS. Cataloguer by author, series, tags, status. PDF margin crop, smart double-tap zoom, OCR. Annotations with Pencil, export. | Library grouping by series/author/tag. Smart double-tap zoom. Margin crop for PDF. Storage connectors list (later). Proves MOBI/AZW3/DjVu are feasible on iOS. |
| **Komga and Kavita (servers) and their clients** ([Komga vs Kavita](https://selfhosting.sh/compare/komga-vs-kavita/), [Panels as Kavita client](https://www.panels.app/kavita-ios-app)) | Servers. iOS clients include Panels, Paperback, Kasane, Kava, Gutter, Binge | Komga: ComicInfo.xml, OPDS v1+v2, REST API, KOReader sync. Kavita: folder-based, per-account OPDS URL, progress API. Clients keep a local cache and sync progress both ways. | Treat the server as source of truth for progress. OPDS first, native API second. Local cache so the library browses offline. |
| **YACReader** [memory] | Desktop and iOS | Library of ComicInfo-tagged comics, fast browsing, double page, manga mode, flow/cover view. | Cover-flow browsing is optional polish. Not researched this pass. |
| **CDisplayEx, ComicScreen, Perfect Viewer** [memory] | Windows / Android | Fast, minimal, keyboard or tap-zone driven, strong fit and zoom modes. | The idea: reader chrome out of the way, fast paging. Not researched. |
| **Apple Books, Kindle, Marvin, Moon+, Readera** [memory] | iOS / Android | Text-reader polish: typography, highlights, sync. | Typography controls and highlights for the text side, later. Kindle is DRM-locked and out of scope. Not researched. |

### 3.2 Feature comparison (what each is known to do)

Y = confirmed in a source listed above. - = not seen. ? = not checked.

| Feature | Panels | Chunky | Mihon | KyBook 3 | Komga/Kavita clients |
|---|---|---|---|---|---|
| Single + double page, auto by shape | Y | Y | Y (new PR) | - | via client |
| Manga right-to-left | Y | Y | Y | ? | Y |
| Webtoon / long strip | Y | ? | Y | - | Y |
| Guided panel-by-panel | Y (paid) | - | - | - | - |
| Dual View (page + panel) | Y (Panels 4, announced) | - | - | - | - |
| Zoom (pinch, double-tap, one-finger) | Y | Y | Y | Y | Y |
| Crop borders / tint / upscale | Y (borders) | Y | Y (crop) | Y (PDF crop) | - |
| OPDS | Y | Y | - | Y | n/a |
| Komga / Kavita sync | Y | - | Y (Komga ext.) | - | Y |
| iCloud / Files folder library | Y | Y | - | Y | - |
| SMB / WebDAV | Y (paid) | Y (WebDAV) | - | Y | - |
| ComicInfo.xml metadata | Y | Y (ComicRack tags) | via server | ? | Y |
| Reading progress sync across devices | Y | Y (iCloud) | via server | Y (paid) | Y |
| MOBI / AZW3 | - | - | - | Y | - |
| Text-ebook reader (EPUB reflow) | - (comic EPUB only) | - | - | Y | - |
| Duo-aware | Y (3.13.10) | ? | - | ? | ? |

Gap worth noting: none of the comic-first apps read MOBI/AZW3 or reflowable EPUB, and KyBook (which does) is text-first. A single app that does comics well and MOBI/EPUB acceptably is the niche here.

---

## 4. Formats and libraries

Licence summary is not legal advice. For a personal-use app the risks below are small. They grow if Ryan ever distributes the app.

### 4.1 Archives and images (comics)

| Format | Library | Licence | Notes | MVP? |
|---|---|---|---|---|
| CBZ / ZIP | [ZIPFoundation](https://github.com/weichsel/ZIPFoundation) (Swift) | MIT [verified] | Random access to entries, so the reader streams pages instead of unpacking everything. | **MVP** |
| CBR / RAR (RAR4 and RAR5) | [libarchive](https://github.com/libarchive/libarchive) reads RAR and RAR5 "with some limitations due to RAR's proprietary status" [verified]. Fallback: UnRAR source via [UnrarKit](https://github.com/abbeycode/UnrarKit) (wrapper BSD-2, bundles UnRAR 5.8.1, so older) or [Unrar.swift](https://github.com/mtgto/Unrar.swift) | libarchive: BSD-style [verified COPYING]. UnRAR source: free to use in any software to read RAR, but you may not use it to build a RAR-compatible compressor; the licence paragraph must ship with the app [verified, [licence text](https://github.com/pmachapman/unrar/blob/master/license.txt)] | Many `.cbr` files are really ZIP, and some `.cbz` are RAR. Detect type from the first bytes, not the extension. Read-only, never write RAR. Start with libarchive, add UnRAR only if sample files fail (solid or encrypted-header archives). | **MVP** |
| CB7 / 7z | libarchive (reads 7-Zip [verified]) or [SWCompression](https://github.com/tsolomko/SWCompression) (reads 7-Zip, ZIP, TAR [verified]) | libarchive BSD-style; SWCompression MIT [verified] | Panels supports CB7 [verified]. Cheap once libarchive is in. | **MVP** |
| CBT / TAR | libarchive or SWCompression | as above | Chunky supports CBT [verified]. | **MVP** (cheap) |
| Folder of images | Files API + ImageIO | system | Chunky does this [verified]. | **MVP** |
| JPEG, PNG, GIF, HEIC | ImageIO (system) | system | | MVP |
| WebP | ImageIO (system, since iOS 14) | system | [memory] | MVP |
| AVIF | ImageIO (system, since iOS 16) | system | [memory] | MVP |
| JPEG XL | ImageIO decodes from iOS 17, no animated JXL [verified: [SDWebImage note](https://github.com/SDWebImage/SDWebImageJPEGXLCoder.git), [jpegxl.info](https://jpegxl.info/resources/supported-software.html)] | system | The Duo ships iOS 27, so no extra decoder is needed. libjxl (BSD-3) is the fallback if ImageIO fails on a file [memory]. | MVP (free) |
| ComicInfo.xml | Foundation `XMLParser` | system | Title, series, number, writer, manga flag (sets RTL default), page types (cover, double page). | **MVP** (basic fields) |
| Password-protected archives | none | | State "not supported" | out |

### 4.2 PDF

| Format | Library | Licence | Notes | MVP? |
|---|---|---|---|---|
| PDF (comics and books) | Apple PDFKit and Core Graphics (system) | system | Wrap PDF as a page provider that renders pages to images, so all comic features (RTL, spreads, zoom, thumbnails) work on PDF comics. Use PDFKit's own view only for text-heavy PDFs, later. Readium also has a PDF navigator, but it needs a local HTTP server for PDFs and adds weight [verified, [Readium 3.8 notes](https://blog.readium.org/release-note-swift-toolkit-version-3-8-0/)]. | **MVP** |

### 4.3 EPUB

| Format | Library | Licence | Notes | MVP? |
|---|---|---|---|---|
| EPUB 2/3 reflowable | [Readium Swift Toolkit](https://github.com/readium/swift-toolkit) (EPUB navigator on WKWebView) | BSD-3-Clause [verified] | Fonts, themes, TOC, search, highlights, RTL, locators for progress. 100+ apps use it. Version 3.8 removed the embedded HTTP server for EPUBs [verified]. | **MVP** |
| EPUB fixed-layout (comic EPUB, Kindle-style comics converted to EPUB) | Readium FXL | BSD-3 | 3.8 improved spreads to match Apple Books (first resource alone) [verified]. 4.0 alpha adds EPUBs mixing reflow and full-bleed fixed pages [verified]. Readium now recommends opening CBZ through the EPUB navigator; the CBZ navigator is deprecated [verified]. | **MVP** |
| Kobo KEPUB | Readium (mostly EPUB) | BSD-3 | [memory] Test with a sample. | later |
| Readium LCP, Adobe DRM | none | LCP needs a Readium licence agreement | Not supported. | out |

### 4.4 MOBI, AZW3 / KF8 (required)

Scope: DRM-free files only. DRM-protected Kindle books will not open and the app will show a clear message.

Readium does not read MOBI or AZW3 [verified: Readium format tables list EPUB, PDF, CBZ, Divina only]. Realistic options:

| Option | What it is | Licence | iOS fit | Risk |
|---|---|---|---|---|
| **A. Foliate-js `mobi.js` in a WKWebView** ([repo](https://github.com/johnfactotum/foliate-js)) | Pure JavaScript. Reads MOBI and KF8/AZW3, also EPUB, FB2, CBZ, fixed-layout. Does not load the whole file into memory [verified from README]. Used in the Foliate desktop reader. | MIT [verified] | WKWebView runs it. Needs a small bridge to Swift for progress and settings. | README says the library is "not stable", API can break; pin a commit. Old or odd MOBI files may render badly. Second renderer next to Readium means two reader UIs to keep consistent. |
| **B. libmobi, convert to EPUB on import, then open in Readium** ([repo](https://github.com/bfabiszewski/libmobi)) | C library. Reads MOBI, PRC, KF8 (azw3), Replica Print (azw4) and old PalmDoc; rebuilds source HTML, resources and structure from the indexes; can rebuild a package [verified from README]. Build as an XCFramework. | **LGPL-3.0** [verified COPYING] | Compiles for iOS. One reader pipeline (Readium) for all text books, one progress model. | LGPL-3 on iOS: static linking is the usual sticking point, because LGPL asks that users can relink. Fine for a personal build. A problem if the app is ever distributed closed-source. Fallback is to link it as a dynamic framework or swap in Option A. Conversion quality for odd files untested. |
| C. KindleUnpack-style conversion | Python tool that splits MOBI/KF8 into EPUB parts | GPL-3 [verified from its README line] | Python, not iOS-friendly | Do not use. |
| D. Calibre `ebook-convert` | Full converter | GPL-3 [verified LICENSE] | Desktop only, not on iOS | Can be a server-side or "convert on your Mac" tip for stubborn files, not an in-app option. |

Recommendation: start with **Option A** because it is MIT, pure JS, and also gives FB2 and fixed-layout almost free. Do a one-day spike with five public-domain MOBI and AZW3 files (Project Gutenberg Kindle files, Standard Ebooks AZW3; see section 8). If A renders them well, ship it. If A fails on common files, switch the MOBI/AZW3 path to **Option B**. Because this is a personal app, the LGPL concern is low unless distribution changes. Treat that as a decision to revisit if Ryan wants to publish.

Behaviour details:
- Kindle comics (KF8 fixed-layout, from Amazon) are DRM-protected in almost every case, so they will not open. DRM-free KF8 comics made by tools should work if the renderer handles fixed layout. [unconfirmed, test]
- `.azw` that is really KF8 and `.prc` / `.pdb` PalmDoc: both options read them [verified from READMEs]. Sniff by header.
- KFX (Amazon's newest format): not supported, and DRM-protected anyway.
- MOBI with DRM: detect the encryption flag and show "This book is protected" instead of garbage text.

### 4.5 Long tail

| Format | Option | Licence / risk | Plan |
|---|---|---|---|
| FB2, FB2.zip | Foliate-js `fb2.js` (MIT), or a small XML-to-HTML converter | MIT | v2 (free if Option A is used). KyBook supports it [verified]. |
| DjVu | [DjVuLibre](https://djvu.sourceforge.net/licensing.html) | GPL v2 [verified]. DjVu patent licences are described on the same page. | Later, optional. GPL v2 means the whole app must be GPL if distributed. Fine privately, awkward for any App Store release. KyBook and paid DjVu readers exist on iOS [verified], so it is feasible. |
| TXT, RTF, HTML | Foundation / WKWebView | system | Later. Low value for a comic-first app. |
| CBA (ACE) | none realistic | proprietary | Skip. |
| CHM, LIT, DOCX | none | | Skip. |
| Audiobooks (MP3, M4A, M4B) | AVFoundation | system | Out of scope. |
| Readium Divina / `.cbz` with Readium manifest | Readium | BSD-3 | Falls out of Readium use, no extra work. |
| Animated WebP / GIF pages | ImageIO | system | Show first frame at first. |
| Very large pages (long strips, 10k+ px tall) | ImageIO thumbnail downsampling, tile if needed | system | MVP concern, not a format. |

---

## 5. Stack recommendation

**Native Swift. SwiftUI for the app shell, UIKit (UIScrollView and a page controller) for the comic reader core.** Readium for EPUB. WKWebView for MOBI/AZW3 under Option A.

Reasons:
1. **The Duo APIs are Swift/UIKit/SwiftUI only.** Reserved regions, ArrangementView, hinge, vertical toolbars and size classes have no cross-platform equivalent. A cross-platform layer would hide exactly the features that make this app worth building [verified, Section 2.4].
2. **The best reference apps are native.** Panels and Chunky are native Apple apps.
3. **Single target device.** Ryan reads on one Duo. There is no Android or iPad requirement, so cross-platform buys nothing.
4. **Reader performance.** Smooth paging, zoom and memory limits for big pages need ImageIO downsampling and a tuned scroll view. UIKit gives control SwiftUI alone does not yet.
5. **Readium's Swift toolkit is the mature option for EPUB on iOS** [verified]. Flutter, React Native and Kotlin Multiplatform options for EPUB are thinner on iOS.
6. **Licences.** Everything recommended for the MVP is permissive (MIT, BSD) except the optional libmobi (LGPL) and optional DjVu (GPL).

Cross-platform would only win if Android or Windows versions mattered. They do not today.

Practical constraint: Xcode 27.1 and the Duo simulator need macOS. See section 8 and decision 1.

Suggested project shape: a Swift Package for the core (parsing, page providers, library model, progress), tested on Linux where possible, plus a thin iOS app target.

---

## 6. Feature plan

### 6.1 MVP (usable daily on the Duo)

Library and import
- Import with the Files picker (iCloud Drive and other Files providers), the share sheet "Open in", and a folder of images. Copy into the app's storage.
- Grid of covers. Continue reading row. Reading status (unread, reading, finished). Sort by title, series, recently read.
- Read ComicInfo.xml (title, series, number, manga flag). Manga flag sets right-to-left by default.
- Format detection from file contents, not file name.

Comic reader (CBZ, CBR, CB7, CBT, PDF, image folder, fixed-layout EPUB)
- Paged mode: single page and two-page spread, automatic from window shape. Cover shown alone. Wide pages shown alone. "Group from this page on" fix for pairing (from Panels).
- Left-to-right and right-to-left, set per book.
- Vertical long-strip mode for webtoons, with side padding.
- Fit page / fit width. Pinch zoom and double-tap zoom. Pan.
- Tap zones with presets (from Mihon) and swipe. Page slider and thumbnail strip. Chrome hides until tapped.
- Preload next pages, downsample big images, keep memory bounded.
- Save and restore position per book, including across fold and unfold.

Text reader (EPUB, MOBI, AZW3/KF8)
- EPUB through Readium: font, size, margins, themes (day, night, sepia), table of contents, position saved.
- MOBI and AZW3 through the Option A path, with the same settings and the same progress model.
- Clear message for DRM-protected files.

Duo (needs confirmation on the real device, see section 7)
- Layout driven only by size classes and reserved regions. No orientation, idiom or screen-size checks.
- Library columns change as the display changes.
- Book pose: two pages, one each side of the fold, nothing on the fold.
- Standard system toolbars so vertical bars work.

### 6.2 v2

- OPDS 1.2 and 2.0 browse and download (Calibre, Komga, Kavita, Ubooquity).
- Komga / Kavita progress write-back through their APIs.
- WebDAV and SMB sources. Wi-Fi upload page. iCloud sync for progress and library metadata.
- Image clean-up: crop white borders, tint and contrast fix, upscale for low-res scans (from Chunky).
- Guided panel-by-panel view. Dual View: full page beside the current panel (from Panels 4), a natural fit for the Duo fold.
- Collections, search, filters, series grouping.
- FB2 (free with Foliate-js). Highlights and bookmarks in EPUB and MOBI.
- Share a single page or panel.

### 6.3 Later

- DjVu (GPL consequence, decision needed).
- Apple Pencil annotations on pages.
- Live Text and on-device translation of speech bubbles (Panels has both).
- Text-to-speech for ebooks.
- Two books in two windows on the inner display, via Duo multi-window.
- Widgets, Spotlight, Shortcuts.
- Reading statistics.

---

## 7. Duo-specific features

Each is labelled with what it depends on. None should be built before the dependency is checked on the real device or the simulator.

### 7.1 Portrait and landscape

| Pose / orientation | Layout | Depends on |
|---|---|---|
| Outer, portrait | Single page, fit page. Vertical toolbar at the side (system decides). Dense pages: double-tap zoom. | Confirmed APIs. Check how readable 5.4 in is. |
| Outer, landscape | Fit-width, scroll within page. Or single page, small. | Confirmed. |
| Inner, portrait | Single page fit page (about 95% width, section 2.3). Option: long strip. | Confirmed APIs. |
| Inner, landscape | **Two-page spread by default** (fills about 94% of width, section 2.3). Thumbnail strip as a side bar. | Confirmed APIs; the fill figures are [derived]. |
| Open, flat | Same as inner. No fold region (zero width when flat). | Confirmed. |
| Fold, closing or opening | Same page, same zoom region. System moves the app between displays. App state survives. | Confirmed by Apple forum summary. Check page position and zoom stay put. |

### 7.2 Two-page spread across the fold (book pose)

- Partly folded like a book: fold runs vertically. Left page on the left half, right page on the right half. Use the fold reserved region to size the gutter.
- Pages that were drawn as one wide spread image: this is a design problem. Apple warns that images crossing the fold look wrong ([Apple Tech Talk, Strike a pose](https://www.youtube.com/watch?v=d1xi9GAfSRI)). Offer a setting: show wide spread across the fold (default off), or show it as a single page on one side.
- Depends on: `ReservedRegion` working as documented [verified in docs, untested by me]. Check on the real device how big the curved zone is.

### 7.3 Tabletop / laptop pose (fold horizontal)

- Top half: the page, or the current panel in guided view. Bottom half: thumbnail strip, page slider, controls. This follows Apple's own advice of content high and controls low for touch stability.
- v2 Dual View fits here: panel in one half, full page in the other.
- Depends on: `ArrangementView` split style [verified], guided panel view existing (v2).

### 7.4 One screen reads, other screen is the library or controls

- The inner and outer displays are not used together for normal apps. Apple documents only a camera accessory for this. **Not planned.** If wanted, run a spike on scene accessories first. Do not build around it. [unconfirmed]
- What is confirmed instead: two windows on the inner display (reader plus library, or two books) and Split View with another app (reference notes beside a comic).

### 7.5 Other Duo ideas, lower priority
- Page-turn feel linked to hinge angle (uses `onHingeChange`). Effect only, not layout [verified API]. Pure polish.
- Pencil markup on either display. Later.

---

## 8. Architecture sketch

Core types (Swift package, no UI):

```
Book
  id: UUID
  title, series, number, authors
  format: BookFormat            // cbz, cbr, cb7, cbt, pdf, epub, epubFXL, mobi, azw3, imageFolder, ...
  kind: .comic | .text
  fileRef: FileRef              // path in app storage, original URL, content hash
  metadata: BookMetadata        // ComicInfo fields, cover cache key
  readingDirection: .ltr | .rtl | .vertical   // default from metadata, per-book override
  drmState: .none | .protected  // protected books refuse to open

enum BookFormat { ... }         // chosen by sniffing file bytes first, extension second

protocol PageProvider           // comics and PDF-as-images
  var pageCount: Int
  func pageInfo(at: Int) async -> PageInfo        // pixel size, isWide, isCover hint
  func image(at: Int, maxPixelSize: CGSize) async throws -> CGImage
  func thumbnail(at: Int) async -> CGImage
  // implementations: ZipPageProvider, LibArchivePageProvider (rar, 7z, tar),
  //                  PDFPageProvider, FolderPageProvider, FXLEpubPageProvider

protocol TextPublication        // reflowable books
  var toc: [TocEntry]
  func open(locator: Locator)
  // implementations: ReadiumEPUBPublication, FoliateMobiPublication (or LibmobiEpubPublication)

struct Locator                  // one position type for both kinds
  bookID, kind: .page(index) | .text(href, progression, cfi?), updatedAt

struct ReadingProgress
  bookID, locator, percent, status, updatedAt, deviceID
  // later: RemoteProgressStore for Komga / Kavita / iCloud, last-write-wins by updatedAt

struct SpreadLayout             // pure function: pages + window shape + settings -> [Spread]
  // cover alone, wide pages alone, pair offset ("group from this page on"), RTL ordering

struct ReadingSettings          // global defaults + per-book overrides
  direction, fitMode (single, double), tapZones, background, pageTurn, ...

Library
  books: [Book], series grouping, sort, filters
  importer: Importer            // sniff -> validate -> copy -> extract cover/metadata
  storage: LibraryStore         // SQLite or SwiftData, behind a protocol
  sources (v2): [LibrarySource] // local, iCloud folder, OPDS, Komga, Kavita, WebDAV, SMB
```

UI layers:
- App shell (SwiftUI): `NavigationSplitView` and `TabView`, collapsing on the outer display and expanding on the inner one.
- Library screens (SwiftUI).
- `ComicReaderViewController` (UIKit): paging and zoom, takes `PageProvider` and `SpreadLayout`. Reads size classes and reserved regions from its container.
- `TextReaderViewController` wraps Readium's navigator or a WKWebView running Foliate-js.
- `DuoLayout` helper: turns size classes and fold regions into a small enum (`singlePage`, `spreadFlat`, `spreadAtFold`, `splitTabletop`) that the readers consume. This is the only place that knows about Duo APIs, so it is easy to test.

Rules from Apple: never `UIScreen.main`, never idiom or orientation for layout, derive size from the view or scene, handle asymmetric safe areas [verified, Section 2.4].

---

## 9. Verification approach

Hard constraint: building and running an iOS 27.1 app needs Xcode 27.1 on macOS. Cloud agents and the box run Linux. So the plan splits into what can be verified without a Mac and what cannot.

1. **Core package on Linux (no Mac).** Swift package tests for format sniffing, archive page listing, natural page sorting, ComicInfo parsing, `SpreadLayout`, progress logic. ZIPFoundation and SWCompression build on Linux. libarchive needs a system library but can be installed on Linux for tests. These tests run in CI or by a cloud agent.
2. **Sample files for every format.** A fixtures folder with a manifest of expected page counts and titles.
   - CBZ, CBT, CB7, image folder: generate on Linux from synthetic page images (numbered pages, one wide page, one tall strip) with `zip`, `tar`, `7z`.
   - CBR: RAR creation needs the proprietary `rar` tool. Use a few small public-domain CBR files instead (for example from the Digital Comic Museum or Internet Archive; check the licence of each file before committing it). Include one RAR5 and one solid archive. [availability not verified]
   - PDF: generate a multi-page PDF from the synthetic images, plus one real text PDF.
   - EPUB reflowable and fixed-layout: Standard Ebooks and Project Gutenberg (public domain), plus a hand-built FXL EPUB with full-page images.
   - MOBI and AZW3/KF8: Project Gutenberg Kindle files and Standard Ebooks AZW3 (public domain) [memory that both sites offer them, confirm]. Add one DRM-flagged sample to test the "protected" message, built by hand or from a test fixture, never a purchased book.
   - FB2: hand-built small file, then a public-domain one.
   - WebP, AVIF, HEIC, JXL pages: encode synthetic pages with `cwebp`, `avifenc`, `cjxl`, ImageMagick. Test decode on device.
   - Bad files: truncated zip, RAR with wrong extension, empty archive, 5000-page archive, a 20,000 px tall strip.
3. **Simulator runs (needs Mac).** Duo simulator in Xcode 27.1 DeviceHub. XCUITest drives each format through: open, page forward, rotate, fold, unfold. Screenshots with `xcrun simctl io booted screenshot` per pose (closed portrait, closed landscape, open portrait, open landscape, book, tabletop). These screenshots go on the PR as GitHub attachments.
4. **Layout tests.** Unit tests on `SpreadLayout` for cover alone, wide page alone, RTL order, pair shift. Screenshot tests compare spreads at the fold: no content inside the fold region.
5. **Memory and speed.** Open the 5000-page and long-strip files, scroll to the end, check memory stays under a budget set after the first measurement. No numbers decided yet.
6. **Real device check.** Ryan or a build on his Duo: confirm point sizes, fold region size, vertical toolbar behaviour, and the single-display assumption. Record results in the repo so the plan can drop its "unconfirmed" labels.
7. **Format claims.** A format is "supported" only when a fixture of that format passes the automated open test. No fixture, no claim.

---

## 10. Open decisions for Ryan

One per line, in the order they block work. Each has a recommended option.

1. **Where do iOS builds and simulator tests run?** Options: (a) your own Mac with Xcode 27.1; (b) macOS CI runners on GitHub; (c) Linux-only, core package only. **Recommended: (a) if you have a Mac, otherwise (b).** Cloud agents on Linux can still write and test the core package. This also decides whether the Duo simulator is available.
2. **Stack.** Options: (a) native Swift (SwiftUI shell, UIKit reader core); (b) cross-platform (Flutter or React Native). **Recommended: (a).** Section 5.
3. **Repo name under ryantss.** Options: `duo-reader`, `foldpage`, `spine`. **Recommended: `duo-reader`** (plain, says what it is). If you ever publish, "Duo" is an Apple product name, so you would rename the public app.
4. **MOBI/AZW3 route.** Options: (a) Foliate-js in WKWebView (MIT); (b) libmobi to EPUB, then Readium (LGPL-3); (c) both. **Recommended: (a) first, with a five-file spike, and fall back to (b) if it fails.**
5. **How the app gets onto your Duo.** Options: (a) personal build from Xcode to your own device only; (b) TestFlight or App Store later. **Recommended: (a) for the MVP.** I have not checked the account requirements or the free-provisioning limits for iOS 27 and I have signed up for nothing. Check before you commit.
6. **Library storage.** Options: (a) copy imported files into the app; (b) reference files in place in iCloud Drive or Files. **Recommended: (a) for the MVP, (b) in v2.**
7. **Which sources do you use today?** Calibre, Komga, Kavita, Ubooquity, iCloud Drive, NAS, nothing. **Recommended: assume iCloud Drive and Files only until you say otherwise.** This sets the v2 order.
8. **Deployment target.** Options: (a) iOS 27.1 only (your Duo); (b) lower. **Recommended: (a).** Gives access to all Duo APIs and system decoders for WebP, AVIF, JXL.
9. **DjVu.** Options: (a) skip; (b) add with DjVuLibre and accept GPL-2 for the app. **Recommended: (a) skip for now.** Revisit if you have DjVu files you care about.
10. **Guided panel view (v2).** Options: (a) build on-device panel detection; (b) skip, use Dual View and zoom only. **Recommended: (b) first, then a spike on (a).** Panel detection is its own research project and Panels spent a long time on it.
11. **First Duo-specific feature after the MVP.** Options: book-pose spread, tabletop split, Dual View. **Recommended: book-pose spread.** It is the clearest Duo advantage and already in the MVP.

---

## 11. Source list

Duo hardware and press: [Apple newsroom](https://www.apple.com/newsroom/2026/09/apple-unveils-iphone-duo/), [Apple Japan tech specs](https://support.apple.com/ja-jp/148588), [GSMArena](https://www.gsmarena.com/apple_iphone_duo_fold-13804.php), [MacRumors](https://www.macrumors.com/2026/09/09/apple-announces-foldable-iphone-duo/), [The Verge](https://www.theverge.com/tech/991203/iphone-duo-foldable-news-specs-price-release-date), [Ars Technica](https://arstechnica.com/gadgets/2026/09/apples-long-rumored-foldable-becomes-reality-with-the-2000-iphone-duo/), [Wirecutter](https://www.nytimes.com/wirecutter/reviews/apple-iphone-duo-folding-phone-first-impressions/), [Mac Observer](https://www.macobserver.com/tips/round-ups/iphone-duo-displays-explained-7-6-inch-inner-5-4-inch-outer-120hz-3000-nits/).

Duo developer docs: [Apple: Prepare your app](https://developer.apple.com/iphone-duo/prepare/), [Apple docs: Preparing your app for iPhone Duo](https://developer.apple.com/documentation/technologyoverviews/preparing-your-app-for-iphone-duo), [Tech Talk 111464 multiple displays](https://developer.apple.com/videos/play/tech-talks/111464/), [wwdc.ai 111461](https://wwdc.ai/iphone-duo/111461), [wwdc.ai 111463](https://wwdc.ai/iphone-duo/111463), [wwdc.ai 111464](https://wwdc.ai/iphone-duo/111464), [Apple forum Q&A summary](https://developer.apple.com/forums/thread/847644), [Design for iPhone Duo (video)](https://www.youtube.com/watch?v=do3UqxfYc3I), [iPhone-Duo-by-Examples](https://github.com/artemnovichkov/iPhone-Duo-by-Examples), [DuoApps fold patterns](https://www.duoapps.com/patterns/the-fold/), [Chonky poses](https://getchonky.app/blog/iphone-duo-poses-explained/), [appleduo.lol size classes](https://appleduo.lol/blog/iphone-duo-size-classes), [iphoneduosupport.com specs](https://iphoneduosupport.com/specs/).

Reference apps: [Panels](https://www.panels.app/), [Panels Duo post](https://www.panels.app/blog/iphoneduo), [Panels App Store](https://apps.apple.com/fi/app/panels-comic-reader/id1236567663), [Panels double-page guide](https://guides.panels.app/read-content/double-page-grouping), [Panels as Kavita client](https://www.panels.app/kavita-ios-app), [Chunky App Store](https://apps.apple.com/xk/app/chunky-comics-reader/id6800867682), [comic reader compare (RottenWiFi)](https://rottenwifi.com/best-comic-book-reader-apps-for-iphone-and-ipad-2026/), [comic reader compare (TritonPanels)](https://tritonpanels.tritonapps.com/guides/best-comic-reader-apps-iphone-ipad), [manga readers compared](https://pawakalabs.com/2026/07/09/best-ios-manga-reader-alternative-that-translates/), [Mihon guide](https://tachiyomiguide.com/mihon-app-guide/), [Mihon double-page PR](https://github.com/mihonapp/mihon/pull/3645), [KyBook](https://kybook-reader.com/), [KyBook listing](https://apprecs.com/ios/1348198785/kybook-3-ebook-reader), [Komga readers](https://komga.org/docs/category/readers), [Komga vs Kavita](https://selfhosting.sh/compare/komga-vs-kavita/).

Libraries and licences: [Readium swift-toolkit](https://github.com/readium/swift-toolkit), [Readium 3.8 notes](https://blog.readium.org/release-note-swift-toolkit-version-3-8-0/), [Foliate-js](https://github.com/johnfactotum/foliate-js), [libmobi](https://github.com/bfabiszewski/libmobi), [libarchive](https://github.com/libarchive/libarchive), [ZIPFoundation](https://github.com/weichsel/ZIPFoundation), [SWCompression](https://github.com/tsolomko/SWCompression), [UnrarKit](https://github.com/abbeycode/UnrarKit), [Unrar.swift](https://github.com/mtgto/Unrar.swift), [UnRAR licence](https://github.com/pmachapman/unrar/blob/master/license.txt), [DjVuLibre licensing](https://djvu.sourceforge.net/licensing.html), [SDWebImage JXL coder (ImageIO JXL note)](https://github.com/SDWebImage/SDWebImageJPEGXLCoder.git), [jpegxl.info software support](https://jpegxl.info/resources/supported-software.html).
