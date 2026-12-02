# Defrost Design Systems & Stitch Artboard Catalog

Source of truth: [Defrost on Google Stitch](https://stitch.google.com/projects/17822217211794586306) (`projects/17822217211794586306`).

> **Note:** Several canvas nodes retain the early working codename `StrataS3`. The shipping application name is **Defrost** across all platforms.

---

## Platform Design Systems

### 1. macOS — Liquid Glass (macOS Tahoe / macOS 26)
- **Design System Asset:** `assets/canvas_node_node_7472688507632937986`
- **Aesthetic:** Dual-pane WinSCP-inspired commander (Local Mac left, Remote S3 right) with a floating `228px` translucent Liquid Glass sidebar, capsule toolbar controls, and bottom transfer/Glacier queue bar.
- **Core Palette:**
  - Light primary: `#004E9F` / `#0066CC` | Canvas: `#F4F5F9` | Surface lowest: `#FFFFFF`
  - Dark primary: `#AAC7FF` / `#0066CC` | Canvas: `#10131A` | Surface lowest: `#0B0E14`
  - Semantic: Success `#1B6E3A`, Warning/Restoring `#A14000`, Glacier/Deep Archive `#00688B`, Error `#BA1A1A`
- **Typography:** SF Pro (`Inter` on web) + SF Mono (`JetBrains Mono` on web) with `tabular-nums`.
- **Radii:** `6px` badges, `10–12px` modals/cards, `16px` sidebar & panes, `9999px` capsules.

### 2. Windows 11 — Fluent 2 / WinUI 3
- **Design System Asset:** `assets/canvas_node_node_13361260004332593593`
- **Aesthetic:** Mica-layered neutral canvas with `256px` `NavigationView`, `CommandBar`, `BreadcrumbBar`, dual-pane commander (Local PC + Remote S3), crisp `1px` borders, and `ContentDialog` modals.
- **Core Palette:**
  - Light primary: `#00488D` / `#005FB8` | Canvas: `#F9F9FF` | Surface lowest: `#FFFFFF`
  - Dark primary: `#A8C8FF` / `#005FB8` | Canvas: `#111319` | Surface lowest: `#0B0E14`
  - Semantic: Success `#0F7B0F`, Warning/Restoring `#9D5D00`, Glacier `#00688B`, Error `#BA1A1A`
- **Typography:** Segoe UI Variable + Cascadia Mono (`Red Hat Text` / `Instrument Sans` / `Red Hat Mono` in web mockups) with `tabular-nums`.
- **Radii:** `4px` controls/badges, `8px` cards/dialogs, `12px` large overlays.

### 3. Android — Material 3 (Material You)
- **Design System Asset:** `assets/canvas_node_node_6121102639545681472`
- **Aesthetic:** Tonal surface elevation, expressive `16dp–28dp` corner radii, pill-shaped `NavigationBar` / `NavigationRail` indicators, `FAB` for quick uploads, `ModalBottomSheet` on phones and dialogs/split-pane layouts on tablets.
- **Core Palette:**
  - Light primary: `#0041A2` / `#0B57D0` | Canvas: `#FAF8FF` | Surface lowest: `#FFFFFF`
  - Dark primary: `#B2C5FF` / `#0B57D0` | Canvas: `#11131A` | Surface lowest: `#0C0E15`
  - Semantic: Success `#0F7B0F`, Warning/Restoring `#9D5D00`, Glacier `#00688B`, Error `#BA1A1A`
- **Typography:** Roboto + Roboto Mono with `tabular-nums`.
- **Responsive Breakpoints:**
  - Phone: `390 × 884` (`TopAppBar` + bottom `NavigationBar` + `ModalBottomSheet`)
  - Tablet Portrait: `768 × 1024`
  - Tablet Landscape: `1280 × 1024`

---

## Stitch Screen Catalog

### macOS (`1280 × 1024`)
| Screen | Light Node ID | Dark Node ID |
| --- | --- | --- |
| Bucket & File Browser | `node_8581807784588035209` | `node_17543431486412076886` |
| Upload Progress & Glacier Status Modal | `node_4946158414303621648` | `node_1951483899774992625` |
| File & Bucket Search Filter View | `node_15498816926511437997` | `node_5791286411269442229` |
| Glacier Restore Configuration | `node_9910401570535713475` | `node_1716713391466874576` |
| AWS Credentials & Profile Settings | `node_14181569423109514201` | `node_14852385768294252419` |

### Windows 11 — WinUI 3 (`1280 × 1024`)
| Screen | Light Node ID | Dark Node ID |
| --- | --- | --- |
| Bucket & File Browser | `node_14775864769905142859` | `node_6344082597544461194` |
| Transfer & Glacier Status Modal | `node_15498816926511436282` | `node_6357505030479405242` |
| File & Bucket Search Filter View | `node_18132334932197498531` | `node_1794141297887047683` |
| Glacier Restore Configuration | `node_14958034781678111445` | `node_15999866071338826104` |
| AWS Credentials & Profile Settings | `node_17529658877730906472` | `node_5196411284244509254` |

### Android Phone — Material 3 (`390 × 884`)
| Screen | Light Node ID | Dark Node ID |
| --- | --- | --- |
| Bucket & File Browser | `node_14409271576064192322` | `node_880450006125551853` |
| Transfer & Glacier Sheet | `node_11538380231507624465` | `node_15396339546574333149` |
| Fuzzy Search & Filter | `node_17298190058814822101` | `node_5751739221677558831` |
| Glacier Restore Configuration | `node_650582348088544445` | `node_15081024706319125884` |
| AWS Credentials & Profile Settings | `node_15839870016660951663` | `node_10963743372962136960` |

### Android Tablet Portrait (`768 × 1024`)
| Screen | Light Node ID | Dark Node ID |
| --- | --- | --- |
| Bucket & File Browser | `node_2936912926883865922` | `node_4468961005648937607` |
| Transfer & Glacier Dialog | `node_5610653049552096842` | `node_18325926628913285333` |
| Fuzzy Search & Filter | `node_1892546685185262038` | `node_17568556143972558647` |
| Glacier Restore Configuration | `node_7653262091986936762` | `node_984482812336735392` |
| AWS Credentials & Profile Settings | `node_5966882953182485267` | `node_13044164225779258846` |

### Android Tablet Landscape (`1280 × 1024`)
| Screen | Light Node ID | Dark Node ID |
| --- | --- | --- |
| Bucket Browser | `node_14381703395038200140` | `node_12434247397956255869` |
| Transfers & Glacier | `node_5149232330441390190` | `node_5462705424214720579` |
| Fuzzy Search | `node_16681976059363846668` | `node_15422633022324357349` |

### Shared Assets & States
| Artboard | Node ID |
| --- | --- |
| Interactive States (Default, Hover, Clicked, Focus) | `node_3579705237151939928` |
| Defrost App Icon — Sizes & Platform Masks | `node_18412957320790626867` |
| Defrost App Icon Variants — Concepts & Platform Masks | `node_13672368346201842576` |
