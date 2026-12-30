// Answers the companion on this PC, and only when it asks: which tabs are open, or open these. Nothing is watched,
// stored or sent anywhere else.
let port = null;

function connect() {
  if (port) return;
  const mine = chrome.runtime.connectNative("com.personalos.companion");
  port = mine;
  mine.onMessage.addListener(async (request) => {
    let answer;
    try {
      answer = await carryOut(request);
    } catch (error) {
      answer = { error: String(error) };
    }
    mine.postMessage({ id: request.id, ...answer });
  });
  mine.onDisconnect.addListener(() => {
    void chrome.runtime.lastError; // Personal OS is not there. The alarm tries again.
    if (port === mine) port = null;
  });
}

async function carryOut(request) {
  if (request.type === "read") {
    const windows = await chrome.windows.getAll({ populate: true, windowTypes: ["normal"] });
    return {
      windows: windows.filter((w) => !w.incognito).map((w) => ({
        tabs: w.tabs.map((t) => ({ url: t.pendingUrl || t.url || "", title: t.title || "", active: t.active })),
      })),
    };
  }
  if (request.type === "open") {
    const opened = await chrome.windows.create({ url: request.tabs, focused: false });
    await activate(opened, request.active);
    return { done: true };
  }
  if (request.type === "activate") {
    // After a start from outside: the newest window with as many tabs as were asked for.
    const windows = await chrome.windows.getAll({ populate: true, windowTypes: ["normal"] });
    const opened = windows.filter((w) => w.tabs.length === request.count).sort((a, b) => b.id - a.id)[0];
    if (!opened) return { done: false };
    await activate(opened, request.active);
    return { done: true };
  }
  return { error: "unknown" };
}

async function activate(opened, index) {
  if (opened.tabs?.[index]) await chrome.tabs.update(opened.tabs[index].id, { active: true });
}

chrome.runtime.onStartup.addListener(connect);
chrome.runtime.onInstalled.addListener(connect);
chrome.alarms.create("connect", { periodInMinutes: 1 });
chrome.alarms.onAlarm.addListener(connect);
connect();
