// Gegenstueck zu src/core/platform.zig: Speichern, Maus/Touch und Groesse des Canvas.
addToLibrary({
  $CS__postset: "CS.setup();",
  $CS: {
    x: -1, y: -1, down: 0, touch: 0,
    // Schneller Tipp: gedrueckt und losgelassen zwischen zwei Bildern soll trotzdem ankommen,
    // und zwar dort, wo er angefangen hat
    tapped: 0, startX: 0, startY: 0,
    memory: {},
    setup() {
      const canvas = Module.canvas;
      // Ohne Alphakanal, sonst scheint die Webseite durch halb durchsichtige Knoepfe
      const getContext = canvas.getContext.bind(canvas);
      canvas.getContext = (type, attributes) => getContext(type, { ...attributes, alpha: false });
      const at = (e) => {
        const r = canvas.getBoundingClientRect();
        CS.x = (e.clientX - r.left) * canvas.width / r.width;
        CS.y = (e.clientY - r.top) * canvas.height / r.height;
        CS.touch = e.pointerType === "touch" ? 1 : 0;
      };
      canvas.addEventListener("pointerdown", (e) => {
        if (!e.isPrimary || e.button !== 0) return;
        at(e); CS.down = 1; CS.tapped = 1; CS.startX = CS.x; CS.startY = CS.y;
        window.focus();
        try { canvas.setPointerCapture(e.pointerId); } catch {}
      });
      canvas.addEventListener("pointermove", (e) => { if (e.isPrimary) at(e); });
      for (const type of ["pointerup", "pointercancel"])
        canvas.addEventListener(type, (e) => { if (e.isPrimary) { at(e); CS.down = 0; } });
      canvas.addEventListener("contextmenu", (e) => e.preventDefault());
    },
  },
  cs_pointer__deps: ["$CS"],
  cs_pointer(out) {
    const i = out >> 2;
    HEAPF32[i] = CS.tapped ? CS.startX : CS.x;
    HEAPF32[i + 1] = CS.tapped ? CS.startY : CS.y;
    HEAPF32[i + 2] = CS.down || CS.tapped;
    HEAPF32[i + 3] = CS.touch;
    CS.tapped = 0;
  },
  cs_canvas_size(out) {
    const w = Math.max(1, window.innerWidth), h = Math.max(1, window.innerHeight);
    // Hoechstens 1080 Pixel auf der kurzen Seite, damit es auch auf Handys fluessig bleibt
    const s = Math.min(window.devicePixelRatio || 1, 1080 / Math.min(w, h));
    HEAP32[out >> 2] = Math.round(w * s);
    HEAP32[(out >> 2) + 1] = Math.round(h * s);
  },
  cs_save__deps: ["$CS", "$UTF8ToString"],
  cs_save(key, keyLen, data, len) {
    const k = "cubescape." + UTF8ToString(key, keyLen), v = UTF8ToString(data, len);
    CS.memory[k] = v;
    try { localStorage.setItem(k, v); } catch {}
  },
  cs_load__deps: ["$CS", "$UTF8ToString"],
  cs_load(key, keyLen, buf, max) {
    const k = "cubescape." + UTF8ToString(key, keyLen);
    let v = CS.memory[k];
    try { v = localStorage.getItem(k) ?? v; } catch {}
    if (!v) return 0;
    const bytes = new TextEncoder().encode(v);
    if (bytes.length > max) return 0;
    HEAPU8.set(bytes, buf);
    return bytes.length;
  },
  cs_vibrate(ms) { try { navigator.vibrate?.(ms); } catch {} },
  cs_ready() { document.body.classList.add("ready"); },
});
