# App-Icon-Artwork für Power Flow

SVG-Ebenen (1024×1024) als Ausgangsmaterial für **Icon Composer**
(Xcode → Open Developer Tool → Icon Composer). Das Motiv ist das echte
Sankey-Diagramm der App: grüner Quell-Block links, drei Fluss-Bänder,
Verbraucher-Blöcke rechts — Farben und Blockform (außen rund, zur Flussseite
flach) entsprechen 1:1 der SankeyView. Die Dateien sind bewusst flach gehalten —
Glas, Tiefe, Specular und Transluzenz steuert Icon Composer.

| Datei | Ebene (unten → oben) | Inhalt |
|---|---|---|
| `1-background.svg` | Hintergrund | dunkler Verlauf (alternativ: Preset in Icon Composer) |
| `2-flow-bands.svg` | Mitte | drei Bänder mit Verlauf Grün→Blau/Orange/Lila |
| `3-nodes.svg` | darüber | Quell-Block (grün) + Verbraucher-Blöcke (blau/orange/lila) |
| `4-bolt.svg` | optionaler Akzent | kleiner Blitz auf dem mittleren Band (Menüleisten-Motiv) |

`preview.png` zeigt nur die rohe Stapelung ohne Glas-Rendering.

## Vorgehen in Icon Composer

1. `PowerFlow/AppIcon.icon` öffnen (oder neues macOS-Icon anlegen) und die alten
   Ebenen durch die neuen SVGs in obiger Reihenfolge ersetzen; `4-bolt.svg` nach
   Geschmack weglassen.
2. Glas-Startempfehlung: Bänder mit Transluzenz (~35 %) und leichtem Blur —
   in der App sind die Bänder halbtransparent, die Blöcke satt; Blöcke mit
   Specular, wenig Transluzenz. Blitz (falls genutzt) mit kräftigem Specular.
3. Die Erscheinungen (Default/Dark/Mono) durchschalten und prüfen; im
   Mono-Modus sollten die Blöcke die Struktur tragen.
4. Als `AppIcon.icon` nach `PowerFlow/` sichern — die Projekt-Verdrahtung
   (`ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon`) besteht bereits, der
   nächste Build übernimmt das Icon automatisch.
