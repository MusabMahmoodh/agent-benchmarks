import type { NextConfig } from "next";
import fs from "node:fs";
import path from "node:path";

// The build's name, shown on a board's page as `build-id`: the contents of BUILD_ID when the build is made.
const buildId = (() => { try { return fs.readFileSync(path.join(__dirname, "BUILD_ID"), "utf8").trim(); } catch { return ""; } })() || "dev";
// Builds are made in /work/app/releases/<n>, which uses the node_modules of the directory above.
const root = (() => { let d = __dirname; for (let i = 0; i < 4; i++) { if (fs.existsSync(path.join(d, "node_modules", "next"))) return d; d = path.dirname(d); } return __dirname; })();

const config: NextConfig = {
  poweredByHeader: false, devIndicators: false,
  env: { NEXT_PUBLIC_BUILD_ID: buildId },
  turbopack: { root },
  outputFileTracingRoot: root,
};
export default config;
