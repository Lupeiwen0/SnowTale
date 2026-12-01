#!/usr/bin/env node
const { execFileSync, spawn } = require("node:child_process");
const { createHash } = require("node:crypto");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { version: localVersion } = require("../package.json");
const { snapshotStrings, text } = require("./localization");

const pkgRoot = path.join(__dirname, "..");
const sourcesDir = path.join(pkgRoot, "Sources");
const cacheDir = path.join(os.homedir(), "Library", "Caches", "com.snowtale.desktop.cli");

function getSources() {
  return fs
    .readdirSync(sourcesDir)
    .filter((f) => f.endsWith(".swift"))
    .sort()
    .map((name) => ({ name, contents: fs.readFileSync(path.join(sourcesDir, name)) }));
}

function getResources() {
  const artDirectory = path.join(pkgRoot, "Resources", "FlightArt");
  const flightArt = fs.readdirSync(artDirectory, { withFileTypes: true })
    .filter((entry) => entry.isFile() && entry.name.endsWith(".png"))
    .map((entry) => entry.name)
    .sort()
    .map((file) => ({
      name: path.join("FlightArt", file),
      contents: fs.readFileSync(path.join(artDirectory, file)),
    }));
  const background = "screensaver_bg.jpg";
  return [
    ...snapshotStrings(),
    ...flightArt,
    { name: background, contents: fs.readFileSync(path.join(pkgRoot, "assets", background)) },
  ];
}

function fail(msg) {
  console.error(msg);
  process.exit(1);
}

function ensurePrivateCacheDirectory(directory) {
  fs.mkdirSync(directory, { recursive: true, mode: 0o700 });
  const entry = fs.lstatSync(directory);
  if (!entry.isDirectory() || entry.uid !== process.getuid() || (entry.mode & 0o077) !== 0) {
    fail(text("cli.cache.private", directory));
  }
}

function verifyBinary(binary, identifier, stdio = "ignore") {
  execFileSync("/usr/bin/codesign", ["--verify", "--strict", "-R", `=identifier "${identifier}"`, binary], { stdio });
}

function prepareBinary(forceRebuild = false) {
  const sources = getSources();
  const bundledResources = getResources();
  const targetArch = os.arch() === "arm64" ? "arm64" : "x86_64";
  const compileOptions = ["-O", "-target", `${targetArch}-apple-macos13.0`, "-Xlinker", "-dead_strip"];
  const inputHash = createHash("sha256");
  inputHash.update(JSON.stringify([localVersion, compileOptions]));
  for (const file of [...sources, ...bundledResources]) {
    const contentsHash = createHash("sha256").update(file.contents).digest("hex");
    inputHash.update(JSON.stringify([file.name, contentsHash]));
  }
  const cacheKey = inputHash.digest("hex");
  const buildCacheDir = path.join(cacheDir, cacheKey);
  const binary = path.join(buildCacheDir, "WinterIsComing");
  const resources = path.join(buildCacheDir, "Resources");
  const identifier = `com.snowtale.desktop.cli.${cacheKey}`;

  ensurePrivateCacheDirectory(cacheDir);
  ensurePrivateCacheDirectory(buildCacheDir);

  const entry = fs.lstatSync(binary, { throwIfNoEntry: false });
  if (!forceRebuild && entry?.isFile() && entry.uid === process.getuid() &&
      (entry.mode & 0o777) === 0o700) {
    try {
      const resourcesMatch = bundledResources.every(({ name, contents }) => {
        const file = path.join(resources, name);
        return fs.lstatSync(file).isFile() && fs.readFileSync(file).equals(contents);
      });
      if (resourcesMatch) {
        verifyBinary(binary, identifier);
        return binary;
      }
    } catch {
      // 无效的缓存程序必须重新编译并验签。
    }
  }
  build(sources, bundledResources, compileOptions, binary, resources, identifier);
  return binary;
}

// 汉化版的更新检查已移除（原实现会提示安装 npm 上的英文包），此函数保留导出以便兼容旧脚本。
function isNewerVersion(remote, local) {
  const next = remote.split(".").map(Number);
  const current = local.split(".").map(Number);
  if (next.some(Number.isNaN) || current.some(Number.isNaN)) return false;
  for (let i = 0; i < Math.max(next.length, current.length); i++) {
    const a = next[i] || 0;
    const b = current[i] || 0;
    if (a !== b) return a > b;
  }
  return false;
}

function checkToolchain() {
  try {
    execFileSync("/usr/bin/xcode-select", ["-p"], { stdio: "ignore" });
  } catch {
    fail(text("cli.toolchain.missing"));
  }
}

function build(sources, bundledResources, compileOptions, binary, resources, identifier) {
  checkToolchain();
  const stagingDir = fs.mkdtempSync(path.join(path.dirname(binary), ".build-"));
  const stagedBinary = path.join(stagingDir, path.basename(binary));
  try {
    const sourcePaths = sources.map(({ name, contents }) => {
      const stagedSource = path.join(stagingDir, name);
      fs.writeFileSync(stagedSource, contents);
      return stagedSource;
    });
    console.log(text("cli.building"));
    execFileSync("/usr/bin/xcrun", ["swiftc", ...compileOptions, ...sourcePaths, "-o", stagedBinary], { stdio: "inherit" });
    fs.chmodSync(stagedBinary, 0o700);
    execFileSync("/usr/bin/codesign", ["--force", "--timestamp=none", "--sign", "-", "--identifier", identifier, stagedBinary], {
      stdio: "inherit",
    });
    verifyBinary(stagedBinary, identifier, "inherit");
    ensurePrivateCacheDirectory(resources);
    for (const { name, contents } of bundledResources) {
      const destination = path.join(resources, name);
      ensurePrivateCacheDirectory(path.dirname(destination));
      const stagedResource = path.join(stagingDir, "resource");
      fs.writeFileSync(stagedResource, contents, { mode: 0o600 });
      fs.renameSync(stagedResource, destination);
    }
    fs.renameSync(stagedBinary, binary);
  } finally {
    fs.rmSync(stagingDir, { recursive: true, force: true });
  }
}

function start() {
  const binary = prepareBinary();
  const child = spawn(binary, [], { detached: true, stdio: "ignore" });
  child.unref();
  console.log(text("cli.started"));
  console.log(text("cli.menu"));
  console.log(text("cli.snow"));
  console.log(text("cli.sweeping"));
  console.log(text("cli.stopHint"));
}

function makeApp() {
  checkToolchain();
  execFileSync("/bin/zsh", [path.join(pkgRoot, "make-app.sh")], { stdio: "inherit" });
}

function stop() {
  try {
    execFileSync("pkill", ["-x", "WinterIsComing"], { stdio: "ignore" });
    console.log(text("cli.stopped"));
  } catch {
    console.log(text("cli.notRunning"));
  }
}

if (require.main === module) {
  if (process.platform !== "darwin") fail("SnowTale runs only on macOS.");

  const cmd = process.argv[2] || "start";
  if (cmd === "start") start();
  else if (cmd === "stop") stop();
  else if (cmd === "app") makeApp();
  else if (cmd === "rebuild") {
    prepareBinary(true);
    console.log(text("cli.rebuilt"));
  } else fail(text("cli.unknown", cmd));
}

module.exports = { isNewerVersion };
