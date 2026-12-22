# Mini-Rider

Ein Physik-Fahrradspiel mit eigenem Strecken-Editor für Windows. Das ganze Spiel steckt in **einer einzigen `.bat`-Datei**.
Es braucht keine Installation, keine Adminrechte und keine weiteren Downloads: Doppelklick und losfahren.

<p>
  <img src="screenshots/fahren.png" width="49%" alt="Fahren">
  <img src="screenshots/editor.png" width="49%" alt="Strecken-Editor">
</p>

## Funktionen

- **Fahrrad mit echter Physik:** Man kann lehnen, springen, umdrehen und stürzen.
- **Ziel jeder Strecke:** alle Sterne einsammeln, möglichst schnell.
- **Objekte auf der Strecke:**
  - Checkpoints (blaue Fahne)
  - Boosts (gelber Kreis, schiebt in seine Richtung)
  - Bomben (rot)
- **Drei eingebaute Strecken:** Erste Fahrt, Schanzenland, Halfpipe.
- **Bau-Modus (Tab):** Zum Zeichnen gibt es Stift und Linie. Graue Landschaft ist nur Deko und hat keine Kollision. Dazu kommen ein Radierer, Objekte und ein Startpunkt. Raster, Rückgängig/Wiederholen und Zoom helfen beim Bauen.
- **Strecken teilen:** Mit einem gemeinsamen Ordner sehen alle Kollegen die gespeicherten Strecken. Jede Strecke hat ihre eigene Bestenliste.
- **Fahrschule (F2):** Ein interaktives Tutorial mit 17 Schritten. Erst lernt man das Fahren, dann baut man eine eigene Strecke. Dabei wird nichts gespeichert.

<img src="screenshots/fahrschule.png" width="60%" alt="Fahrschule">

## Steuerung

### Fahren

| Taste | Funktion |
|---|---|
| `↑` / `W` | Gas |
| `↓` / `S` | Bremse |
| `←` / `A` | Nach hinten lehnen |
| `→` / `D` | Nach vorn lehnen |
| `Z` | Umdrehen |
| `Enter` | Zurück zum letzten Checkpoint |
| `R` | Von vorn |
| `Leertaste` / `P` | Pause |
| Mausrad | Zoom |

### Bauen

| Taste | Werkzeug / Funktion |
|---|---|
| `Q` / `W` | Stift / Linie (fahrbar) |
| `A` / `S` | Landschaft als Stift / Linie (nur Deko) |
| `E` | Radierer |
| `1` `2` `3` `4` | Stern, Checkpoint, Boost (klicken und in die Richtung ziehen), Bombe |
| `5` | Startpunkt |
| Rechte Maus oder `Leertaste` + Ziehen | Ansicht verschieben (auch mit den Pfeiltasten) |
| Mausrad | Zoom |
| `G` | Raster an/aus |
| `Strg+Z` / `Strg+Y` | Rückgängig / Wiederholen |
| `Strg+S` | Speichern |
| `Entf` | Strecke leeren |

### In beiden Modi

| Taste | Funktion |
|---|---|
| `Tab` | Zwischen Fahren und Bauen wechseln |
| `F1` / `?` | Hilfe |
| `F2` | Fahrschule |
| `Esc` | Beenden |

## Voraussetzungen

- Windows 10 oder Windows 11
- Windows PowerShell 5.1 und .NET Framework 4.x. Beides ist bei Windows schon dabei.

## Starten

1. [`Mini-Rider.bat`](Mini-Rider.bat) öffnen und *Download raw file* wählen, oder das ganze Repository über *Code → Download ZIP* laden.
2. Doppelklicken.
   - Beim Start wird der Spielcode kurz kompiliert, deshalb dauert es einen Moment, bis das Fenster erscheint.
   - Meldet Windows *„Der Computer wurde durch Windows geschützt“*, klickt man auf *Weitere Informationen → Trotzdem ausführen*.

## Einstellungen

Ganz oben in `Mini-Rider.bat` stehen drei Einstellungen, die man mit einem Texteditor ändern kann:

```powershell
$status   = ''                                          # gemeinsamer Ordner, leer = nur lokal
$lokal    = [IO.Path]::Combine($env:APPDATA, 'MiniRider') # lokaler Ordner
$meinName = $env:USERNAME                               # Name in der Bestenliste
```

| Variable | Bedeutung |
|---|---|
| `$status` | Gemeinsamer Ordner zum Teilen von Strecken und Bestzeiten. Bleibt er leer oder ist er nicht erreichbar, wird lokal gespeichert. |
| `$lokal` | Lokaler Ordner. Standard ist `%APPDATA%\MiniRider`. |
| `$meinName` | Name in der Bestenliste. Standard ist der Windows-Benutzername. |

### Strecken mit Kollegen teilen

Alle tragen in `$status` denselben Ordner ein, zum Beispiel eine Netzwerkfreigabe. Alle brauchen dort Lese- und Schreibrechte.

```powershell
$status = '\\server\freigabe\Spiele'
```

Darin legt das Spiel den Unterordner `Rider` an:

| Datei | Inhalt |
|---|---|
| `Rider\*.rider` | Gespeicherte Strecken |
| `Rider\*.zeiten` | Bestenliste zu jeder Strecke |

## Streckenformat

`.rider`-Dateien sind einfache Textdateien (UTF-8), die man auch von Hand bearbeiten kann:

```text
MINIRIDER 1
name=Meine Strecke
autor=Alex
start=0 -14
P -300 0 400 0 600 -40        # fahrbarer Linienzug: x y x y ...
S 500 -200 540 -220 590 -212  # Landschaft (nur Deko)
O 0 650 -60 0.000             # Objekt: Art x y Richtung
```

- **Kommentare:** Was hinter `#` steht, dient nur der Erklärung und steht nicht in echten Dateien.
- **Art des Objekts:** `0` Stern, `1` Checkpoint, `2` Boost (Richtung in Radiant), `3` Bombe.
- **Koordinaten:** Die y-Achse zeigt nach unten, negative Werte liegen also höher.

## Wie es funktioniert

Die Datei ist ein **Batch/PowerShell-Hybrid**:

```bat
<# :
@echo off
set "SELF=%~f0"
start "" powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command "Invoke-Expression ([IO.File]::ReadAllText($env:SELF))"
exit /b
#>
```

1. `cmd.exe` führt nur die ersten Zeilen aus. Sie starten PowerShell unsichtbar mit derselben Datei.
2. Für PowerShell ist der Block `<# … #>` ein Kommentar, darunter folgt das eigentliche Spiel.
3. Das Spiel ist C#-Code (Windows Forms und GDI+). `Add-Type` kompiliert es beim Start im Speicher.
4. Die Physik rechnet mit einem festen Zeitschritt von 1/240 s.

## Probleme?

- **„Das Spiel konnte nicht gestartet werden“:** Meist ist die Datei beschädigt, z. B. beim Kopieren nicht vollständig übernommen. Die Meldung zeigt den genauen Fehler.
- **Kollegen sehen meine Strecken nicht:** Prüfen, ob alle denselben `$status`-Ordner eingetragen haben und dort schreiben dürfen.
- **Zeilenenden:** `Mini-Rider.bat` braucht Windows-Zeilenenden (CRLF). Die `.gitattributes` im Repository sorgt dafür, dass Git sie nicht umwandelt.

## Siehe auch

[Mini-Race](https://github.com/LOXZ/Mini-Race): ein Rennspiel mit vier Strecken und Mehrspieler, ebenfalls in einer einzigen `.bat`-Datei.

## Lizenz

[GNU General Public License v3.0](LICENSE)
