// Compares addresses. The companion has the same rules in "Contents.cs" (PageAddress).

export function read(url) {
  try {
    const address = new URL(url);
    return address.protocol === "https:" || address.protocol === "http:" ? address : null;
  } catch {
    return null;
  }
}

// Without a position on the page and without what advertisements add. "#/…" is a page of its own.
function plain(url) {
  const address = read(url);
  if (!address) return null;
  const query = address.search.slice(1).split("&").filter((p) => p && !/^(utm_.*|gclid|fbclid)$/.test(p.split("=")[0])).join("&");
  const route = /^#[/!]/.test(address.hash) ? address.hash : "";
  return `${address.origin}${address.pathname.replace(/\/+$/, "")}?${query}${route.replace(/\/+$/, "")}`;
}

export const isSame = (a, b) => plain(a) !== null && plain(a) === plain(b);
export const isSameSite = (a, b) => read(a) !== null && read(a).origin === read(b)?.origin;

// Pages one passes through to get in. They are never where somebody continues to read.
export const isEntrance = (url) =>
  /(^|[/_.-])(log-?in|log-?out|sign-?(in|up|out)|anmeld(en|ung)|abmeld(en|ung)|registrier(en|ung)|register|auth|oauth2?|sso|saml2?|passwor[dt])([/_.-]|$)/i.test(read(url)?.pathname ?? "");

// What Chrome is asked for: this site and no other.
export const siteOf = (url) => `${read(url).protocol}//${read(url).hostname}/*`;
