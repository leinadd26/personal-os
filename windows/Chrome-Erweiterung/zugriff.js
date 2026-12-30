const site = new URLSearchParams(location.search).get("site");
document.getElementById("site").textContent = new URL(site.replace("*", "")).hostname;
const button = document.getElementById("allow");
button.focus();
button.addEventListener("click", async () => {
  if (await chrome.permissions.request({ origins: [site] })) {
    await chrome.runtime.sendMessage({ type: "allowed" }).catch(() => {});
    window.close();
  } else {
    document.getElementById("note").textContent = "Ohne Zugriff merkt sich Personal OS die Seite, aber keine Stelle darauf.";
  }
});
