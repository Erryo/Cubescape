# Cubescape-Demo

Dieser Branch ist ein spielbarer Demo-Stand, damit man sieht, was aus dem Spiel werden kann.
Der Code wurde von Claude geschrieben, `main` ist unverändert.

## Starten

Zig 0.15.2:

- `zig build run` – Desktop. Zum Ausprobieren: `zig build run -- 5-3` startet direkt ein Level, `-- 4` die Karte
  von Welt 4, `-- 540x1170` öffnet ein Fenster im Handyformat.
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
- `src/core/scenery.zig`, `props.zig`, `voxel.zig` – die Landschaft. Sie wird beim Laden aus einem Zufallswert berechnet,
  es gibt keine Modelldateien. Ein neuer Baum oder ein neues Haus ist eine kleine Funktion in `props.zig`.
- `src/core/theme.zig` – Farben, Licht und Wetter jeder Welt. `skins.zig` – die freischaltbaren Steine.
- `src/core/music.zig`, `audio.zig` – Musik und Geräusche, beides wird im Spiel erzeugt.
- `src/scene/` – Szenen wie vorher, dazu Weltkarte, Steine und Steuerung.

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
- **Checkpoint:** speichert Stein, Effekte, Boden und Zugzahl, aber nie eine Sackgasse.
- **5 Kronen:** in 10 Leveln ist „unsere Route“ absichtlich 2 Züge zu lang, damit sie erreichbar sind.
- **Eis:** liegt der Stein ganz auf Eis, rutscht er in Kipprichtung weiter, bis Eis oder Platz zu Ende ist.
- **Schalter:** jedes Mal, wenn der Stein darauf landet, tauschen alle Brücken zwischen da und weg.
- **Tipp:** zeigt den nächsten Zug auf dem kürzesten Weg. In einer Sackgasse setzt er den Stein an die letzte Stelle
  zurück, von der es noch einen Weg gibt. Danach gibt es höchstens 2 Kronen.
- **Steine:** Neue gibt es ab 6, 14, 26, 42, 60 und 80 Kronen. Sie sehen nur anders aus.
- **Ebenen:** ab 8, 20, 34, 44 und 56 Kronen. In der Demo kann man sie trotzdem öffnen.
