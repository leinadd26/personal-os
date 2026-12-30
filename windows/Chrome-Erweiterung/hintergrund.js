// Works for the companion on this PC and for nobody else. It lists tabs only when asked, and follows only the one
// tab that was chosen as a course. Addresses and positions go to the companion, never into the network.
import { isEntrance, isSame, isSameSite, read, siteOf } from "./adressen.js";

const READING_TIME = 120_000; // So long somebody has to be on a new page before it counts.
const LONGEST_STEP = 40_000; // More than that without a sign means that the PC slept.
const IDLE_SECONDS = 60;

// MARK: What is remembered

// "local" survives everything: courses (as the companion has them), outbox (what it doesn't know yet) and places
// (where a course tab was last). "session" ends with the browser, like the numbers of its tabs: tabs, reading,
// clock and before.
const local = async (key, otherwise) => (await chrome.storage.local.get(key))[key] ?? otherwise;
const session = async (key, otherwise) => (await chrome.storage.session.get(key))[key] ?? otherwise;

// One after the other, because Chrome may stop this script at any moment and wake it for the next event.
let last = Promise.resolve();
function inTurn(work) {
  const mine = last.then(work);
  last = mine.catch((error) => console.warn(error));
  return mine;
}

// MARK: The companion

let port = null;
let number = 0;
const questions = new Map();

function connect() {
  if (port) return;
  const mine = chrome.runtime.connectNative("com.personalos.companion");
  port = mine;
  mine.onMessage.addListener(async (message) => {
    if (message.answer !== undefined) {
      questions.get(message.answer)?.(message);
      return;
    }
    let answer;
    try {
      answer = await inTurn(() => carryOut(message));
    } catch (error) {
      answer = { error: String(error) };
    }
    try {
      mine.postMessage({ id: message.id, ...answer });
    } catch { /* Gone in the meantime. */ }
  });
  mine.onDisconnect.addListener(() => {
    void chrome.runtime.lastError; // Personal OS is not there. The alarm tries again.
    if (port === mine) port = null;
    for (const settle of questions.values()) settle(null);
  });
  inTurn(greet);
}

// Null if the companion isn't there. Then it is told later.
function tell(message) {
  if (!port) return Promise.resolve(null);
  const ask = ++number;
  return new Promise((resolve) => {
    const settle = (answer) => {
      clearTimeout(limit);
      questions.delete(ask);
      resolve(answer && !answer.error ? answer : null);
    };
    const limit = setTimeout(settle, 4000, null);
    questions.set(ask, settle);
    try {
      port.postMessage({ ask, ...message });
    } catch {
      settle(null);
    }
  });
}

async function greet() {
  await flush();
  const answer = await tell({ type: "hello" });
  if (answer?.courses) await keep(answer.courses);
}

async function carryOut(request) {
  switch (request.type) {
    case "read": return { version: 2, windows: await readWindows() };
    case "open": {
      const opened = await chrome.windows.create({ url: request.tabs, focused: false });
      const tab = opened.tabs?.[request.active];
      if (tab) await chrome.tabs.update(tab.id, { active: true });
      return { done: true };
    }
    case "activate": return { done: await activate(request.tabs, request.active) };
    case "show": return show(request);
    case "link": return link(request);
    case "keep":
      await keep(request.courses);
      return { done: true };
    default: return { error: "unknown" };
  }
}

async function readWindows() {
  const windows = await chrome.windows.getAll({ populate: true, windowTypes: ["normal"] });
  return windows.filter((w) => !w.incognito).map((w) => ({
    id: w.id, state: w.state, left: w.left, top: w.top, width: w.width, height: w.height,
    tabs: w.tabs.map((t) => ({ id: t.id, url: addressOf(t), title: t.title || "", active: t.active })),
  }));
}

const addressOf = (tab) => tab.pendingUrl || tab.url || "";

// After a start from outside: the one window that has exactly these tabs.
async function activate(urls, index) {
  const windows = await chrome.windows.getAll({ populate: true, windowTypes: ["normal"] });
  const fitting = windows.filter((w) => !w.incognito && w.tabs.length === urls.length && w.tabs.every((t, i) => isSame(addressOf(t), urls[i])));
  if (fitting.length !== 1) return false;
  await chrome.tabs.update(fitting[0].tabs[index].id, { active: true });
  return true;
}

// Brings a page to the front in one window: the tab that has it already, or a new one.
async function show({ window: windowId, url, course, isFresh }) {
  if (!read(url)) return { done: false };
  const tabs = await chrome.tabs.query({ windowId });
  if (tabs.length === 0 || tabs[0].incognito) return { done: false };
  const linked = course && (await session("tabs", {}))[course.id];
  const mine = tabs.find((t) => t.id === linked);
  let tab = [mine, tabs.find((t) => t.active), ...tabs].find((t) => t && isSame(addressOf(t), url));
  if (tab) {
    await chrome.tabs.update(tab.id, { active: true });
  } else if (mine) {
    // The course's own tab, on another page of it.
    tab = await chrome.tabs.update(mine.id, { url, active: true });
  } else {
    const empty = isFresh && tabs.find((t) => t.active && /^chrome:\/\/(newtab|new-tab-page)\/?$/.test(addressOf(t)));
    tab = empty ? await chrome.tabs.update(empty.id, { url, active: true }) : await chrome.tabs.create({ windowId, url, active: true });
  }
  if (!course) return { done: true };
  await remember(course);
  await attach(course.id, tab.id);
  return { done: true };
}

// MARK: Courses

async function remember(course) {
  const outbox = await local("outbox", []);
  if (outbox.some((o) => o.target === course.id)) return;
  const courses = await local("courses", []);
  await chrome.storage.local.set({ courses: [...courses.filter((c) => c.id !== course.id), course] });
}

const courseOf = async (tabId) => {
  const id = Object.entries(await session("tabs", {})).find(([, tab]) => tab === tabId)?.[0];
  return id && (await local("courses", [])).find((c) => c.id === id);
};

async function attach(id, tabId) {
  const tabs = Object.fromEntries(Object.entries(await session("tabs", {})).filter(([, tab]) => tab !== tabId));
  const former = tabs[id];
  tabs[id] = tabId;
  await chrome.storage.session.set({ tabs });
  if (former !== undefined) await present(former);
  await present(tabId);
  await settle();
}

// The tab was chosen in the panel. Without one, only the access to the site is settled.
async function link({ course, tab }) {
  const there = tab != null && (await chrome.tabs.get(tab).catch(() => null));
  await remember(course);
  if (there && !there.incognito && isSameSite(addressOf(there), course.url)) await attach(course.id, tab);
  const hasAccess = await isAllowed(course.url);
  if (!hasAccess) await askForAccess(course);
  return { done: Boolean(there) || tab == null, access: hasAccess };
}

const isAllowed = (url) => chrome.permissions.contains({ origins: [siteOf(url)] });

// Chrome only asks after a click on a page of this extension.
async function askForAccess(course) {
  const address = chrome.runtime.getURL("zugriff.html");
  for (const old of (await chrome.windows.getAll({ populate: true, windowTypes: ["popup"] })).filter((w) => w.tabs?.some((t) => addressOf(t).startsWith(address))))
    await chrome.windows.remove(old.id).catch(() => {});
  await chrome.windows.create({ url: `${address}?${new URLSearchParams({ site: siteOf(course.url) })}`, type: "popup", width: 440, height: 380, focused: true });
}

// These courses exist, all others are let go. What the companion doesn't know yet is not overwritten by it.
async function keep(wanted) {
  const outbox = await local("outbox", []);
  const mine = await local("courses", []);
  const courses = wanted.map((c) => (outbox.some((o) => o.target === c.id) && mine.find((m) => m.id === c.id)) || c);
  const isKnown = (id) => courses.some((c) => c.id === id);
  const only = (entries) => Object.fromEntries(Object.entries(entries).filter(([id]) => isKnown(id)));
  const tabs = await session("tabs", {});
  await chrome.storage.local.set({ courses, places: only(await local("places", {})) });
  await chrome.storage.session.set({ tabs: only(tabs), reading: only(await session("reading", {})), before: only(await session("before", {})) });
  for (const tab of Object.values(tabs)) await present(tab);
  if (outbox.length > 0) await flush();
}

// After the browser or this extension was started again: the one tab that is where the course tab was.
async function findAgain() {
  const tabs = await session("tabs", {});
  const places = await local("places", {});
  const open = (await chrome.tabs.query({ windowType: "normal" })).filter((t) => !t.incognito);
  for (const course of await local("courses", [])) {
    if (tabs[course.id] !== undefined) continue;
    const fitting = open.filter((t) => isSame(addressOf(t), places[course.id] ?? course.url));
    if (fitting.length === 1 && !Object.values(await session("tabs", {})).includes(fitting[0].id)) await attach(course.id, fitting[0].id);
  }
}

// MARK: What was read

// First here, then to the companion. What it hasn't confirmed is sent again.
async function record(course, change, url, title, spot) {
  const next = { ...course, url, title, spot };
  const courses = (await local("courses", [])).map((c) => (c.id === course.id ? next : c));
  const reading = await session("reading", {});
  delete reading[course.id];
  await chrome.storage.local.set({ courses, outbox: [...(await local("outbox", [])), { key: crypto.randomUUID(), target: course.id, change, url, title, spot }] });
  await chrome.storage.session.set({ reading });
  await flush();
}

async function flush() {
  for (const item of await local("outbox", [])) {
    const { key, ...message } = item;
    const answer = await tell({ type: "record", ...message });
    if (!answer) return;
    const outbox = (await local("outbox", [])).filter((o) => o.key !== key);
    let courses = await local("courses", []);
    if (!answer.course) courses = courses.filter((c) => c.id !== item.target);
    else if (outbox.every((o) => o.target !== item.target)) courses = courses.map((c) => (c.id === item.target ? answer.course : c));
    await chrome.storage.local.set({ outbox, courses });
    if (!answer.course) await present((await session("tabs", {}))[item.target]);
  }
}

// Counts the time on a new page of a course: only in front, only in a focused window, only while somebody is there.
async function settle() {
  const now = Date.now();
  const clock = await session("clock", null);
  const reading = await session("reading", {});
  if (clock && reading[clock.course]) reading[clock.course].time += Math.max(0, Math.min(now - clock.at, LONGEST_STEP));

  const course = await inFront();
  let next = null;
  if (course) {
    const { url } = course.tab;
    if (isSame(url, course.url)) delete reading[course.id];
    else if (isSameSite(url, course.url) && !isEntrance(url)) {
      if (!isSame(reading[course.id]?.url, url)) reading[course.id] = { url, time: 0 };
      next = { course: course.id, at: now };
    }
  }
  const ripe = next && reading[course.id].time >= READING_TIME;
  // Not a page to read, perhaps an error or a form. Looked at again later.
  if (ripe) reading[course.id].time = 0;
  await chrome.storage.session.set({ clock: next, reading });
  if (ripe && (await isReadable(course.tab))) {
    await record({ id: course.id, url: course.url, title: course.title, spot: course.spot }, "learned", course.tab.url, course.tab.title || "", null);
    await present(course.tab.id);
    await chrome.storage.session.set({ clock: null });
    next = null;
  }
  if (next) {
    await chrome.alarms.create("reading", { periodInMinutes: 0.5 });
    clearTimeout(settle.timer);
    settle.timer = setTimeout(() => inTurn(settle), Math.min(LONGEST_STEP - 10_000, Math.max(500, READING_TIME - reading[course.id].time)));
  } else {
    clearTimeout(settle.timer);
    await chrome.alarms.clear("reading");
  }
}

async function inFront() {
  if ((await chrome.idle.queryState(IDLE_SECONDS)) !== "active") return null;
  const window = await chrome.windows.getLastFocused({ populate: true }).catch(() => null);
  if (!window?.focused || window.incognito) return null;
  const tab = window.tabs?.find((t) => t.active);
  if (!tab || tab.status !== "complete" || !read(tab.url)) return null;
  const course = await courseOf(tab.id);
  return course ? { ...course, tab } : null;
}

async function isReadable(tab) {
  if (!(await isAllowed(tab.url))) return true;
  try {
    return (await chrome.tabs.sendMessage(tab.id, { type: "check" }, { frameId: 0 })) === true;
  } catch {
    return false; // An error page of Chrome.
  }
}

// MARK: The ribbon

// Shows, renews or removes it, depending on what the tab is now.
async function present(tabId) {
  const tab = tabId !== undefined && (await chrome.tabs.get(tabId).catch(() => null));
  if (!tab) return;
  const course = await courseOf(tabId);
  const isCourse = Boolean(course) && isSameSite(tab.url, course.url);
  const hasAccess = isCourse && (await isAllowed(tab.url));
  const needsAccess = isCourse && !hasAccess;
  await chrome.action.setBadgeText({ tabId, text: needsAccess ? "!" : "" }).catch(() => {});
  await chrome.action.setTitle({ tabId, title: needsAccess ? "Lesezeichen auf dieser Kursseite erlauben" : "Personal OS" }).catch(() => {});
  if (isCourse) await chrome.storage.local.set({ places: { ...(await local("places", {})), [course.id]: tab.url } });
  try {
    if (hasAccess) await chrome.scripting.executeScript({ target: { tabId }, files: ["band.js"] });
    const isHere = isCourse && isSame(tab.url, course.url);
    await chrome.tabs.sendMessage(tabId, { type: "state", state: hasAccess ? { url: tab.url, isHere, spot: isHere ? course.spot ?? null : null } : null }, { frameId: 0 });
  } catch { /* Without access there is no ribbon that could answer. */ }
}

async function answer(message, tab) {
  const course = tab && (await courseOf(tab.id));
  if (!course) return { done: false };
  const now = await chrome.tabs.get(tab.id);
  // Somebody may have clicked on in the same moment.
  if (!isSame(now.url, message.url) || !isSameSite(now.url, course.url)) return { done: false };
  const before = await session("before", {});
  const old = { url: course.url, title: course.title, spot: course.spot ?? null };
  if (message.type === "save") await record(course, "saved", now.url, now.title || "", message.spot);
  else if (message.type === "remove") await record(course, "saved", course.url, course.title, null);
  else if (message.type === "undo" && before[course.id]) await record(course, "saved", before[course.id].url, before[course.id].title, before[course.id].spot);
  else return { done: false };
  await chrome.storage.session.set({ before: { ...before, [course.id]: old } });
  await present(tab.id);
  await settle();
  return { done: true };
}

// MARK: Events

chrome.runtime.onMessage.addListener((message, sender, respond) => {
  if (sender.id !== chrome.runtime.id) return false;
  if (message.type === "allowed") inTurn(async () => { for (const tab of Object.values(await session("tabs", {}))) await present(tab); });
  else if (sender.frameId === 0 && sender.tab) {
    inTurn(() => answer(message, sender.tab)).then(respond, () => respond({ done: false }));
    return true;
  }
  return false;
});
chrome.tabs.onUpdated.addListener((tabId, change) => {
  // Also for pages that change their address without loading.
  if (change.url === undefined && change.status !== "complete") return;
  inTurn(async () => {
    if (!(await courseOf(tabId))) return;
    await present(tabId);
    await settle();
  });
});
chrome.tabs.onRemoved.addListener((tabId) => inTurn(async () => {
  const tabs = await session("tabs", {});
  if (!Object.values(tabs).includes(tabId)) return;
  await chrome.storage.session.set({ tabs: Object.fromEntries(Object.entries(tabs).filter(([, tab]) => tab !== tabId)) });
  await settle();
}));
chrome.tabs.onActivated.addListener(() => inTurn(settle));
chrome.windows.onFocusChanged.addListener(() => inTurn(settle));
chrome.idle.setDetectionInterval(IDLE_SECONDS);
chrome.idle.onStateChanged.addListener(() => inTurn(settle));
chrome.permissions.onRemoved.addListener(() => inTurn(async () => { for (const tab of Object.values(await session("tabs", {}))) await present(tab); }));
chrome.action.onClicked.addListener(async (tab) => {
  // At once, because Chrome only asks directly after the click.
  if (!read(tab.url)) return;
  if ((await chrome.action.getBadgeText({ tabId: tab.id })) !== "!") return;
  await chrome.permissions.request({ origins: [siteOf(tab.url)] });
  await inTurn(() => present(tab.id));
});

async function begin() {
  connect();
  // Restored tabs need a moment until they have their addresses.
  setTimeout(() => inTurn(findAgain), 1500);
}
chrome.runtime.onStartup.addListener(begin);
chrome.runtime.onInstalled.addListener(begin);
chrome.alarms.create("connect", { periodInMinutes: 1 });
chrome.alarms.onAlarm.addListener((alarm) => {
  connect();
  inTurn(async () => {
    if (alarm.name === "reading") await settle();
    else if ((await local("outbox", [])).length > 0) await flush();
  });
});
connect();
