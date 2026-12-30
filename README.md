# Inwentaryzator CAD (iOS 17+ / Swift 6)

Profesjonalna aplikacja do inwentaryzacji pomieszczeń na iPhone/iPad (działająca w architekturze zbliżonej do **ArcSite**), łącząca skaner **LiDAR (Apple RoomPlan / StructureBuilder)**, silnik geometrii obliczeniowej **CADCore** (precyzja `Double` / `SIMD2<Double>`), sprzętowy renderer **Metal 120 FPS** (`MTKView`), podgląd 3D w **RealityKit** oraz natywny eksport do **PDF (1:50 / 1:100, A4/A3)**, **AutoCAD DXF (AC1015)**, **CSV BOM** i **USDZ**.

## Architektura modułowa

```text
Inwentaryzator/
├── Packages/
│   ├── CADCore/         # 100% czysty Swift (Linux + iOS): PSLG CADGraph, Quadtree,
│   │                    # SnapEngine, WallMiterSolver (L/T/X), CycleDetector (half-edge +
│   │                    # Shoelace + Ear Clipping), CommandStack (Undo/Redo), TakeoffEngine
│   ├── CADRenderer/     # Metal 120 FPS (MTKView, CADShaders.metal, FontAtlas, Camera2D
│   │                    # z simd_double3x3, DimensionLayoutSolver, Apple Pencil vs palec,
│   │                    # MagnifierLoupeView)
│   ├── CADScanner/      # ARKit / RoomPlan (RoomCaptureSession + StructureBuilder iOS 17+,
│   │                    # 5-etapowy RoomPlanConverter z Manhattan alignment i scalaniem ścian)
│   └── CADExport/       # DXFExporter (AC1015), PDFExporter (UIGraphicsPDFRenderer),
│                        # BOMExporter (CSV), Mesh3DExtruder + USDZExporter (ModelIO),
│                        # ProjectBundleStore (.inwentaryzator JSON + Photos)
├── App/                 # Aplikacja SwiftUI + SwiftData + RealityKit 3D Preview
├── project.yml          # Definicja projektu XcodeGen (iOS 17+, Swift 6)
└── .github/workflows/   # Automatyczne testy i build .ipa na macOS runnerze
```

## Uruchomienie testów (Linux i macOS)

Wszystkie 4 pakiety można testować bez Xcode bezpośrednio przez Swift Package Manager:

```bash
for pkg in CADCore CADRenderer CADScanner CADExport; do
  (cd "Packages/$pkg" && swift test)
done
```

## Uruchomienie projektu w Xcode (macOS / iPhone / iPad)

1. Zainstaluj [XcodeGen](https://github.com/yonaskolb/XcodeGen):
   ```bash
   brew install xcodegen
   ```
2. Wygeneruj projekt `.xcodeproj`:
   ```bash
   xcodegen generate
   ```
3. Otwórz `InwentaryzatorApp.xcodeproj` w **Xcode 16+**:
   - wybierz target `InwentaryzatorApp`,
   - w zakładce **Signing & Capabilities** ustaw swój Team (Apple ID / Apple Developer),
   - podłącz iPhone Pro / iPad Pro z LiDAR (lub uruchom w Symulatorze — tryb Demo automatycznie załaduje syntetyczny skan 2-pokojowego apartamentu),
   - kliknij **Run (`⌘R`)**.

## Budowanie `.ipa` przez GitHub Actions (bez Maca)

Każdy `git push` na gałąź `main`/`master` uruchamia workflow **Build iOS IPA** (`.github/workflows/ios.yml`), który:
1. Uruchamia testy jednostkowe wszystkich 4 pakietów (`CADCore`, `CADRenderer`, `CADScanner`, `CADExport`).
2. Generuje `InwentaryzatorApp.xcodeproj` przez XcodeGen.
3. Buduje niepodpisane `InwentaryzatorApp-unsigned.ipa` (gotowe do wgrania np. przez Sideloadly na Windows/macOS).

## Skróty klawiszowe (iPad)

| Skrót | Akcja |
|---|---|
| `⌘Z` / `⇧⌘Z` | Cofnij / Ponów (Undo / Redo) |
| `⌘0` | Dopasuj rzut do ekranu (Fit to Screen) |
| `V` | Narzędzie Zaznacz / Przesuń narożnik |
| `W` | Rysuj ścianę |
| `D` / `N` | Wstaw drzwi / okno |
| `S` / `P` / `M` | Symbole / Pinezka zdjęciowa / Wymiar |
