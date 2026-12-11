// usage: node ui.mjs <url> [token] : opens the page, prints console errors and the rendered body
import { chromium } from "/opt/helpdesk/node_modules/playwright/index.mjs";
const [,, url, token] = process.argv;
const b = await chromium.launch({ args: ["--no-sandbox"] });
const ctx = await b.newContext(); const page = await ctx.newPage();
page.on("console", (m) => console.log("console:", m.type(), m.text()));
page.on("pageerror", (e) => console.log("pageerror:", e.message));
page.on("requestfailed", (r) => console.log("requestfailed:", r.url(), r.failure()?.errorText));
if (token) { await page.goto(new URL("/healthz", url).href); await page.evaluate((t) => localStorage.setItem("helpdesk_token", t), token); }
await page.goto(url, { waitUntil: "domcontentloaded" });
await page.waitForTimeout(+(process.env.WAIT || 1500));
console.log(await page.evaluate(() => document.body.innerHTML));
if (process.env.SHOT) await page.screenshot({ path: process.env.SHOT, fullPage: true });
await b.close();
