# Cubescape-Demo

Dieser Branch ist ein spielbarer Demo-Stand, damit man sieht, was aus dem Spiel werden kann.
Der Code wurde von Claude geschrieben, `main` ist unverändert.

## Starten

Zig 0.15.2:

- `zig build run` – Desktop
- `zig build test` – Tests der Spielregeln
- `zig build check` – rechnet für jedes Level den kürzesten Weg aus
- `zig build -Dtarget=wasm32-emscripten -Doptimize=ReleaseSmall` – Browser, Ergebnis in `zig-out/web`.
  Dafür muss `EMSDK` auf ein installiertes emsdk zeigen (getestet mit 4.0.15).
- `android/build.sh` – Android-App, Ergebnis `zig-out/cubescape.apk` (natives Zig, kein Browser). Braucht das
  Android SDK mit NDK, Details stehen im Skript. Läuft ab Android 7, nur im Hochformat.

## Aufbau

- `src/core/rules.zig` – alle Regeln, ohne raylib. Ein Zug ist ein Aufruf von `step`.
- `src/core/solver.zig` – Breitensuche über `step`; für Tests, Editor und den Hintergrund im Menü.
- `src/core/block.zig`, `level.zig` – der angefangene Umbau: Block als `union(enum)` und das neue Textformat.
- `src/core/world.zig`, `player.zig`, `renderer.zig` – Animation und Zeichnen.
- `src/scene/` – Szenen wie vorher, dazu Levelauswahl und Steuerung.

Eine Szene wird jetzt erst nach dem Update gewechselt. Damit kann der Absturz aus `Fixed_Bugs.md` nicht mehr passieren.

## Levelformat

Wie `new_world_format.txt`, mit diesen Ergänzungen:

- `[hint]` – eine Zeile Hinweis
- `[route]` – `unsere Route;bis hier gibt es 2 Kronen`
- `x;y;platform;south,3` und `x;y;barrier;west,2` – beweglicher Stein, Richtung und Länge der Strecke

In `new_world_format.txt` selbst sind im Beispiel bei allen Blöcken x und y vertauscht.

## Offene Regeln, so entschieden

Hier war der Plan nicht eindeutig. Alles steht in `rules.zig` und lässt sich dort ändern.

- **Fallen:** erst wenn unter keinem Feld des Steins mehr Boden ist, wie in eurem Code.
- **Dash:** kippen, dann 2 Felder weiter. Eine Wand stoppt ihn. Ein gerade erst aufgeklebter Dash wirkt noch nicht.
- **Portal:** nur die Portal-Seite darf auf Wände und Schranken kippen.
- **Bewegliche Steine:** fahren pro Zug ein Feld, nicht nach Zeit.
- **Verwirrung:** 5 Züge lang.
- **Ziel:** der Stein muss genau auf allen Zielfeldern stehen.
- **Checkpoint:** speichert Stein, Effekte, Boden und Zugzahl.
- **5 Kronen:** in 7 Leveln ist „unsere Route“ absichtlich 2 Züge zu lang, damit sie erreichbar sind.
- **Ebenen:** ab 8, 20 und 34 Kronen. In der Demo kann man sie trotzdem öffnen.
