// Run with node Scripts/check-downloads.mjs. No network or browser profile needed.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { runInNewContext } from "node:vm";

const source = readFileSync(new URL("../website/site.js", import.meta.url), "utf8");
const start = source.indexOf('if (location.protocol === "https:")');
assert.ok(start >= 0);
const asset = (version) => ({
  name: `Drop-${version}.dmg`,
  browser_download_url: `https://github.com/edgetr/Drop/releases/download/v${version}/Drop-${version}.dmg`,
});
// These are also the only download destinations when JavaScript is unavailable.
const page = readFileSync(new URL("../website/index.html", import.meta.url), "utf8");
const hrefs = Array.from(page.matchAll(/<a class="primary" href="([^"]+)"/g), (match) => match[1]);
assert.equal(hrefs.length, 2, "hero and footer downloads");
const version = hrefs[0].match(/\/v(\d+(?:\.\d+)+)\//)?.[1];
assert.ok(version, "versioned installer");
assert.deepEqual(hrefs, [asset(version).browser_download_url, asset(version).browser_download_url]);
console.log("PASS both downloads point to the same Drop installer");

// Keep the numeric ordering fixture stable as the website's pinned version advances.
const pinned = asset("1.8").browser_download_url;
const newer = asset("1.10");
for (const [name, reply, expected = pinned] of [
  ["offline", null],
  ["rate limited", 429],
  ["missing assets", {}],
  ["older", { tag_name: "v1.7", assets: [asset("1.7")] }],
  ["wrong tag", { tag_name: "v2.0", assets: [newer] }],
  ["wrong file", { tag_name: "v1.10", assets: [
    { ...newer, browser_download_url: newer.browser_download_url.replace(".dmg", ".zip") },
  ] }],
  ["upgrade", { tag_name: "v1.10", assets: [null, newer] }, newer.browser_download_url],
]) {
  const links = [{ href: pinned }, { href: pinned }];
  let requests = 0;
  await runInNewContext(source.slice(start), {
    location: { protocol: "https:" },
    document: { querySelectorAll: (selector) => selector === "a.primary" ? links : [] },
    fetch: async () => {
      requests++;
      if (!reply) throw Error("offline");
      return { ok: reply !== 429, json: async () => reply };
    },
  });
  assert.equal(requests, 1);
  assert.deepEqual(links.map((link) => link.href), [expected, expected], name);
  console.log("PASS", name);
}
