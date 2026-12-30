// The ribbon on a course page. It is only put into the one tab that was chosen for a workspace.
(() => {
  if (globalThis.personalOsRibbon) return;
  globalThis.personalOsRibbon = true;
  const NAME = "personal-os-lesezeichen";
  // From before the extension was loaded again. That one can't answer any more.
  document.querySelectorAll(NAME).forEach((old) => old.remove());

  let state = null;
  let host = null;
  let parts = null;

  // MARK: Places on the page

  // Usually the page itself scrolls, in some courses an area in it.
  function scroller() {
    const page = document.scrollingElement ?? document.documentElement;
    if (page.scrollHeight > page.clientHeight + 40 && getComputedStyle(page).overflowY !== "hidden") return page;
    for (let element = document.elementFromPoint(innerWidth / 2, innerHeight / 2); element; element = element.parentElement)
      if (element.scrollHeight > element.clientHeight + 40 && /auto|scroll|overlay/.test(getComputedStyle(element).overflowY)) return element;
    return page;
  }

  const topOf = (area) => (area === document.scrollingElement || area === document.documentElement ? 0 : area.getBoundingClientRect().top);
  const textOf = (element) => element.textContent.replace(/\s+/g, " ").trim().slice(0, 160);
  const BLOCKS = "h1,h2,h3,h4,h5,h6,p,li,pre,blockquote,dt,dd,td,figcaption";

  function capture() {
    const area = scroller();
    const top = topOf(area);
    const spot = { y: Math.max(0, area.scrollTop), height: area.scrollHeight, tag: "", text: "", nth: 0, offset: 0 };
    // At the very top there is nothing to look for.
    if (spot.y < 8) return spot;
    for (const element of document.querySelectorAll(BLOCKS)) {
      const box = element.getBoundingClientRect();
      if (box.height === 0 || box.top < top + 4 || box.top > top + area.clientHeight || (area !== document.scrollingElement && !area.contains(element))) continue;
      if (isPinned(element, area)) continue;
      const text = textOf(element);
      if (text.length < 8) continue;
      const alike = [...document.querySelectorAll(element.localName)].filter((e) => textOf(e) === text);
      return { ...spot, tag: element.localName, text, nth: alike.indexOf(element), offset: box.top - top };
    }
    return spot;
  }

  // Menus that stay in view say nothing about how far somebody has read.
  function isPinned(element, area) {
    for (let e = element; e && e !== area && e !== document.body; e = e.parentElement) if (/fixed|sticky/.test(getComputedStyle(e).position)) return true;
    return false;
  }

  // How far the page has to move until the spot is where it was. Null if the paragraph isn't there.
  function distance(spot) {
    const area = scroller();
    if (!spot.text) return spot.y - area.scrollTop;
    const alike = [...document.querySelectorAll(spot.tag)].filter((e) => textOf(e) === spot.text);
    const element = alike[spot.nth] ?? (alike.length === 1 ? alike[0] : null);
    if (!element || element.getBoundingClientRect().height === 0) return null;
    return element.getBoundingClientRect().top - topOf(area) - spot.offset;
  }

  const pause = (time) => new Promise((resolve) => setTimeout(resolve, time));

  let jump = 0;
  async function jumpTo(spot) {
    const mine = ++jump;
    const url = state?.url;
    const isCurrent = () => mine === jump && state?.url === url;
    const isCalm = matchMedia("(prefers-reduced-motion: reduce)").matches;
    let way = distance(spot);
    // Parts of the page may still be loading.
    for (let i = 0; way === null && i < 15; i++) {
      await pause(200);
      if (!isCurrent()) return;
      way = distance(spot);
    }
    const area = scroller();
    if (way === null) {
      const isAlike = Math.abs(area.scrollHeight - spot.height) < spot.height * 0.1;
      if (isAlike) area.scrollTo({ top: spot.y, behavior: isCalm ? "instant" : "smooth" });
      say(isAlike ? "Der Absatz hat sich geändert. Das ist ungefähr die Stelle." : "Die Stelle gibt es auf dieser Seite nicht mehr.");
      return;
    }
    let isTaken = false;
    const take = () => (isTaken = true);
    const signs = ["wheel", "touchstart", "keydown", "pointerdown"];
    signs.forEach((s) => addEventListener(s, take, { passive: true, capture: true }));
    try {
      area.scrollBy({ top: way, behavior: isCalm ? "instant" : "smooth" });
      // Pictures above it may push it away. Whoever scrolls takes over.
      let before = NaN;
      for (let calm = 0, i = 0; calm < 4 && i < 40; i++) {
        await pause(120);
        if (isTaken || !isCurrent()) return;
        const isStill = area.scrollTop === before;
        before = area.scrollTop;
        calm = isStill ? calm + 1 : 0;
        const rest = isStill ? distance(spot) : null;
        if (rest !== null && Math.abs(rest) > 3 && canMove(area, rest)) {
          area.scrollBy({ top: rest, behavior: "instant" });
          calm = 0;
        }
      }
    } finally {
      signs.forEach((s) => removeEventListener(s, take, { capture: true }));
    }
  }

  const canMove = (area, way) => (way < 0 ? area.scrollTop > 1 : area.scrollTop + area.clientHeight < area.scrollHeight - 1);

  function isAt(spot) {
    const way = distance(spot);
    return way !== null && (Math.abs(way) < 24 || !canMove(scroller(), way));
  }

  // MARK: The ribbon itself

  const ICONS = {
    spot: '<path d="M12 4v11M7 10.5l5 5 5-5M6 20h12"/>',
    page: '<path d="M5 12.5l4.5 4.5L19 7.5"/>',
    other: '<path d="M12 5v14M5 12h14"/>',
  };

  const LOOK = `
    :host { all: initial; }
    * { box-sizing: border-box; }
    .dock { position: fixed; top: 92px; right: 22px; z-index: 2147483647; font: 500 13px/1.3 "Segoe UI Variable Text", "Segoe UI", system-ui, sans-serif; color: #f6f7ff; }
    button { font: inherit; color: inherit; border: 0; margin: 0; cursor: pointer; background: none; }
    .ribbon { display: grid; justify-items: center; align-content: start; width: 36px; height: 54px; padding: 11px 0 0; opacity: .72; filter: drop-shadow(0 3px 7px #1d174559); transition: opacity .16s, filter .16s, transform .22s cubic-bezier(.2,.9,.3,1.2); position: relative; }
    .ribbon::before { content: ""; position: absolute; inset: 0; background: linear-gradient(150deg, #6951e2, #8873ff); clip-path: polygon(0 0, 100% 0, 100% 100%, 50% 80%, 0 100%); }
    .ribbon.pale { color: #4d3cae; }
    .ribbon.pale::before { background: #e2dff7; }
    .dock:hover .ribbon, .dock:focus-within .ribbon, .dock.open .ribbon { opacity: 1; transform: translateY(2px); }
    svg { position: relative; width: 18px; height: 18px; fill: none; stroke: currentColor; stroke-width: 2.1; stroke-linecap: round; stroke-linejoin: round; }
    .menu { position: absolute; right: 100%; top: -8px; padding: 8px 10px 14px 40px; visibility: hidden; opacity: 0; transform: translateX(5px); transition: opacity .13s, transform .18s, visibility 0s .13s; }
    .open .menu { visibility: visible; opacity: 1; transform: none; transition: opacity .13s, transform .18s; }
    .card { display: flex; flex-direction: column; gap: 2px; padding: 5px; border-radius: 13px; background: linear-gradient(150deg, #323141, #21212e); box-shadow: 0 10px 28px #0b0a1c61, inset 0 0 0 1px #ffffff17; }
    .card button { padding: 8px 13px; border-radius: 9px; text-align: left; white-space: nowrap; }
    .card button:hover:not([aria-disabled=true]) { background: #ffffff17; }
    .card button[aria-disabled=true] { color: #a2a4b8; cursor: default; }
    button:focus { outline: none; }
    .card button:focus-visible { box-shadow: 0 0 0 2px #c9c4ff; }
    .ribbon:focus-visible { filter: drop-shadow(0 0 0 #c9c4ff) drop-shadow(0 0 4px #6951e2); }
    .note { position: absolute; right: 0; top: 64px; display: flex; align-items: center; gap: 4px; width: max-content; max-width: min(320px, 80vw); padding: 5px 5px 5px 13px; min-height: 40px; border-radius: 13px; background: linear-gradient(150deg, #323141, #21212e); box-shadow: 0 10px 28px #0b0a1c61, inset 0 0 0 1px #ffffff17; opacity: 0; visibility: hidden; transform: translateY(-4px); transition: opacity .16s, transform .2s, visibility 0s .16s; }
    .note.shown { opacity: 1; visibility: visible; transform: none; transition: opacity .16s, transform .2s; }
    .note span { padding-right: 8px; }
    .note button { padding: 7px 10px; border-radius: 9px; color: #c9c4ff; }
    .note button:hover, .note button:focus-visible { background: #ffffff17; }
    [hidden] { display: none !important; }
    @media (prefers-reduced-motion: reduce) { * { transition: none !important; } }
    @media print { .dock { display: none; } }
  `;

  function build() {
    host = document.createElement(NAME);
    const root = host.attachShadow({ mode: "closed" });
    root.innerHTML = `<style>${LOOK}</style>
      <div class="dock"><button class="ribbon" aria-haspopup="menu" aria-expanded="false"><svg viewBox="0 0 24 24" aria-hidden="true"></svg></button>
      <div class="menu"><div class="card" role="menu"><button role="menuitem" class="save"></button><button role="menuitem" class="remove">Stelle entfernen</button></div></div>
      <div class="note" role="status"><span></span><button>Rückgängig</button></div></div>`;
    const find = (name) => root.querySelector(name);
    parts = { root, dock: find(".dock"), ribbon: find(".ribbon"), icon: find("svg"), save: find(".save"), remove: find(".remove"), note: find(".note"), text: find(".note span"), undo: find(".note button") };
    listen();
    document.documentElement.append(host);
  }

  let closing = 0;
  function open(isOpen) {
    clearTimeout(closing);
    if (isOpen) label();
    parts.dock.classList.toggle("open", isOpen);
    parts.ribbon.setAttribute("aria-expanded", String(isOpen));
  }

  const isOpen = () => parts.dock.classList.contains("open");

  function label() {
    const spot = state?.spot;
    const isHere = Boolean(spot) && isAt(spot);
    parts.save.textContent = isHere ? "Hier gespeichert" : spot ? "Stelle aktualisieren" : "Stelle speichern";
    parts.save.setAttribute("aria-disabled", String(isHere));
    parts.remove.hidden = !spot;
  }

  function listen() {
    const { dock, ribbon, save, remove, undo } = parts;
    let hold = 0;
    let wasHeld = false;
    dock.addEventListener("pointerenter", () => clearTimeout(closing));
    ribbon.addEventListener("pointerenter", (e) => { if (e.pointerType === "mouse") open(true); });
    // A moment, so that the way to the menu may be crooked.
    dock.addEventListener("pointerleave", (e) => {
      if (e.pointerType !== "mouse") return;
      clearTimeout(closing);
      closing = setTimeout(open, 220, false);
    });
    ribbon.addEventListener("pointerdown", (e) => {
      wasHeld = false;
      if (e.pointerType !== "mouse") hold = setTimeout(() => { wasHeld = true; open(true); }, 420);
    });
    for (const end of ["pointerup", "pointercancel"]) ribbon.addEventListener(end, () => clearTimeout(hold));
    ribbon.addEventListener("contextmenu", (e) => { if (wasHeld) e.preventDefault(); });
    ribbon.addEventListener("click", (e) => {
      if (!e.isTrusted || wasHeld) return;
      if (state?.spot) {
        open(false);
        hush();
        jumpTo(state.spot);
      } else {
        open(true);
        if (e.detail === 0) save.focus();
      }
    });
    save.addEventListener("click", (e) => { if (e.isTrusted && save.getAttribute("aria-disabled") !== "true") send("save", "Stelle gespeichert."); });
    remove.addEventListener("click", (e) => { if (e.isTrusted) send("remove", "Stelle entfernt."); });
    undo.addEventListener("click", (e) => { if (e.isTrusted) send("undo", null); });
    dock.addEventListener("keydown", (e) => {
      // The page has shortcuts of its own.
      e.stopPropagation();
      const items = [save, remove].filter((b) => !b.hidden);
      const at = items.indexOf(parts.root.activeElement);
      if (e.key === "ArrowDown" || e.key === "ArrowUp") {
        e.preventDefault();
        if (!isOpen()) open(true);
        items[at < 0 ? 0 : (at + (e.key === "ArrowDown" ? 1 : items.length - 1)) % items.length].focus();
      } else if (e.key === "Escape" && isOpen()) {
        open(false);
        ribbon.focus();
      }
    });
    dock.addEventListener("focusout", (e) => { if (!dock.contains(e.relatedTarget) && !dock.matches(":hover")) open(false); });
  }

  const closeOutside = (e) => { if (host && isOpen() && e.target !== host) open(false); };
  addEventListener("pointerdown", closeOutside, { capture: true, passive: true });

  let hushing = 0;
  function say(text, canUndo = false) {
    if (!host) return;
    clearTimeout(hushing);
    parts.text.textContent = text;
    parts.undo.hidden = !canUndo;
    parts.note.classList.add("shown");
    hushing = setTimeout(function end() {
      if (parts?.note.matches(":hover, :focus-within")) hushing = setTimeout(end, 1500);
      else hush();
    }, canUndo ? 6000 : 4500);
  }
  function hush() {
    clearTimeout(hushing);
    parts?.note.classList.remove("shown");
  }

  async function send(type, text) {
    const url = location.href;
    open(false);
    hush();
    try {
      const answer = await chrome.runtime.sendMessage({ type, url, spot: type === "save" ? capture() : null });
      if (type !== "undo") say(answer?.done ? text : "Das hat nicht geklappt. Versuch es noch einmal.", Boolean(answer?.done));
    } catch {
      // The extension was loaded again. The new one brings its own ribbon.
      host?.remove();
      host = null;
    }
  }

  function draw() {
    if (!state) {
      host?.remove();
      host = parts = null;
      return;
    }
    if (!host) build();
    // Some pages replace everything when they change.
    else if (!host.isConnected) document.documentElement.append(host);
    const kind = state.spot ? "spot" : state.isHere ? "page" : "other";
    parts.icon.innerHTML = ICONS[kind];
    parts.ribbon.classList.toggle("pale", kind === "other");
    parts.ribbon.setAttribute("aria-label", kind === "spot" ? "Lesezeichen: zur gespeicherten Stelle springen" : kind === "page" ? "Lesezeichen: diese Seite ist gemerkt" : "Lesezeichen: Stelle speichern");
    label();
  }

  chrome.runtime.onMessage.addListener((message, sender, respond) => {
    if (sender.id !== chrome.runtime.id) return false;
    if (message.type === "check") {
      const status = performance.getEntriesByType("navigation")[0]?.responseStatus ?? 200;
      const asksForPassword = [...document.querySelectorAll('input[type="password"]')].some((e) => e.getClientRects().length > 0);
      respond(status < 400 && !asksForPassword);
    } else if (message.type === "state") {
      if (state && message.state?.url !== state.url) {
        jump++;
        if (parts) { open(false); hush(); }
      }
      state = message.state;
      draw();
    }
    return false;
  });
})();
