# Power Flow

macOS-Menüleisten-App (macOS 26+, Apple Silicon, Swift 6 + SwiftUI + Liquid Glass):
visualisiert den Live-Power-Flow (Netzteil / Akku / System / Geräte) als selbst-
gezeichnetes Canvas-Sankey-Diagramm, darunter umschaltbare Statusgruppen.
Rein lesend — keine SMC-Writes, kein Eingriff in den Ladevorgang.
`LSUIElement` (kein Dock-Icon), `MenuBarExtra` im Window-Style, kein ablösbares Fenster.

## Build & Verifikation

```sh
xcodebuild -project PowerFlow.xcodeproj -scheme PowerFlow -configuration Debug \
  -derivedDataPath build build
open build/Build/Products/Debug/PowerFlow.app
```

Headless-Debug-CLI (Datenschicht ohne UI, Binary im App-Bundle):

```sh
APP=build/Build/Products/Debug/PowerFlow.app/Contents/MacOS/PowerFlow
"$APP" --cli --samples 5 --interval 1   # Live-Snapshots inkl. Flow-Bilanz (Δ)
"$APP" --cli --raw                      # Rohwerte: IOPS, SMC-Keys, AppleSmartBattery
"$APP" --cli --selftest                 # synthetische Ableitungs-/Parser-Tests
"$APP" --cli --render <dir>             # Offscreen-PNGs der Sankey-View
```

Hinweis Offscreen-Rendering: Liquid Glass rendert ohne Live-Backdrop nichts —
`--render` setzt deshalb das `flatRendering`-Environment (nur Test-Pfad).

## Tests

```sh
xcodebuild test -project PowerFlow.xcodeproj -scheme PowerFlow \
  -derivedDataPath build -enableCodeCoverage YES
```

`PowerFlowTests` (Swift Testing, Test-Host = App): deckt die komplette Logik ab —
SnapshotBuilder/Parser/Formatters 100 %, SMCReader ~98 %, SankeyLayout ~92 %,
PowerMonitor ~92 %. Bewusst ungetestet: SwiftUI-View-Bodies (Logik dafür liegt in
SankeyLayout/SankeyAnimator/SankeyFlowBuilder) und PowerCLI (Debug-Werkzeug).
`LiveSourcesTests` sind Hardware-Smoke-Tests mit toleranten Assertions — sie
bestehen auch auf Geräten ohne Batterie/SMC. Der CLI-`--selftest` bleibt als
Xcode-freie Schnellprüfung erhalten.

## Architektur

- `PowerFlow/Services/` — `PowerMonitor` (Actor, `AsyncStream<PowerSnapshot>`, Poll
  off-main), `SmartBatteryReader` (IORegistry `AppleSmartBattery`),
  `IOPowerSourcesReader`, `SMCReader` (read-only AppleSMC-User-Client),
  `SnapshotBuilder` (pure Ableitung, per `--selftest` abgedeckt), `PowerCLI`.
- `PowerFlow/Models/PowerSnapshot.swift` — Datenmodell inkl. `PowerFlows`
  (adapterIn/system/batteryIn/batteryOut/devices, `devices` = Restdifferenz-Schätzung).
- `PowerFlow/Views/` — `PopoverRootView`, `StatsSectionView`, `SettingsView`
  (inline im Popover, inkl. Quit), `SankeyView` + `SankeyLayout` (Canvas, Bezier-
  Bänder, Tween- und Partikel-Animation). Knoten sind Teil des Flows: Blöcke mit
  innenliegender Beschriftung, Bänder docken bündig an (Mindesthöhe 36 pt, die
  Skala wird iterativ verfeinert, bis Mindesthöhen/-dicken in den Canvas passen).
- Settings über `UserDefaults` (`SettingsStore`, @Observable); den Intervall-Key
  liest die Monitor-Closure direkt (off-main), Streamneustart bei Änderung.
- Lokalisierung: String Catalog (`Resources/Localizable.xcstrings`), Base en + de;
  alle Werte über `Measurement`/`FormatStyle` (System-Locale).

## Gemessene Fakten (M-Serie, macOS 26.5 — Basis für Quell-Prioritäten)

- `AppleSmartBattery` publiziert seine Properties (inkl. `PowerTelemetryData`)
  deutlich langsamer als 1 Hz → **SMC ist die Live-Quelle**: `PSTR` (System-W),
  `PDTR` (DC-In-W); `PowerTelemetryData` (mW) nur Fallback/Kreuzcheck.
- `Amperage`/`InstantAmperage`: **mA, nicht µA**, signiert (+ = laden). Parser
  normalisiert µA-Firmware (>50 A unplausibel) und UInt32-Two's-Complement.
- SMC `PPBR` („Battery") hat unklare Vorzeichen-Semantik → nur Diagnose.
- `ChargerData.NotChargingReason != 0` (z. B. 0x1000000) = Lade-Hold (80-%-Limit)
  → Zustand „Lädt nicht (gehalten)".
- `SMCParamStruct` = 80 Bytes; `SMCKeyInfoData` braucht in Swift 3 explizite
  Pad-Bytes (Swift tail-padded verschachtelte Structs nicht wie C).
- Kein `InvalidWakeSeconds`-Key im Normalbetrieb → Wake-Fenster über
  `NSWorkspace.didWakeNotification` + 30 s Default (Key wird gelesen, falls da).
- Absteck-Race: `ExternalConnected` kippt sofort, `Amperage`/`Voltage` hängen
  einige Sekunden nach (ggf. noch Ladewerte). `SnapshotBuilder` rekonsiliert:
  im Batteriebetrieb ist Akkuleistung ≥ 0 unmöglich → aus der Live-SMC-Rail
  abgeleitet (−PSTR), sonst bliebe das Sankey quellenlos/leer.
- Adapter „ausgehandelt vs. maximal": `AdapterDetails.Watts` vs. Maximum aus
  `UsbHvcMenu` (MaxVoltage×MaxCurrent).

## Signing / Distribution

- Debug: ad-hoc (`CODE_SIGN_IDENTITY=-`), Hardened Runtime an, **Sandbox aus**
  (`PowerFlow/PowerFlow.entitlements`, Begründung im Kommentar: AppleSMC-
  User-Client scheitert sandboxed; Distribution außerhalb des App Store).
- Für Notarisierung: `DEVELOPMENT_TEAM` + Developer-ID-Zertifikat setzen, dann
  `xcodebuild archive` → `xcrun notarytool submit … --wait` → `stapler staple`.
