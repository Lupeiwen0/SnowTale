const { execFileSync } = require("node:child_process");
const fs = require("node:fs");
const path = require("node:path");

const resourcesDir = path.join(__dirname, "..", "Resources");
const fallbackLanguage = "en";

function canonicalLocale(identifier) {
  if (!identifier) return undefined;
  try {
    return new Intl.Locale(identifier.split(".")[0].replaceAll("_", "-"));
  } catch {
    return undefined;
  }
}

function preferredLanguages() {
  if (process.env.SNOWTALE_LANGUAGE) return [process.env.SNOWTALE_LANGUAGE];
  const terminal = process.env.LC_ALL || process.env.LC_MESSAGES || process.env.LANG;
  let system = [];
  try {
    const defaults = execFileSync("/usr/bin/defaults", ["read", "-g", "AppleLanguages"], {
      encoding: "utf8", stdio: ["ignore", "pipe", "ignore"],
    });
    system = Array.from(defaults.matchAll(/^\s*"?([A-Za-z0-9_-]+)"?,?\s*$/gm), (match) => match[1]);
  } catch {
    // Locale environment and ICU still work without a stored AppleLanguages preference.
  }
  return [terminal, ...system, Intl.DateTimeFormat().resolvedOptions().locale];
}

function selectLanguage(available, preferences) {
  const languages = available.map((id) => ({ id, locale: canonicalLocale(id) })).filter(({ locale }) => locale);
  for (const preference of preferences) {
    const requested = canonicalLocale(preference);
    if (!requested) continue;
    const exact = languages.find(({ locale }) => locale.baseName === requested.baseName);
    if (exact) return exact.id;
    const compatible = languages.find(({ locale }) =>
      locale.language === requested.language && locale.maximize().script === requested.maximize().script
    );
    if (compatible) return compatible.id;
  }
  return fallbackLanguage;
}

function availableLanguages() {
  return fs.readdirSync(resourcesDir, { withFileTypes: true })
    .filter((entry) => entry.isDirectory() && entry.name.endsWith(".lproj") && entry.name !== "Base.lproj")
    .map((entry) => path.basename(entry.name, ".lproj"))
    .sort();
}

function readTable(language) {
  const file = path.join(resourcesDir, language + ".lproj", "Localizable.strings");
  if (language !== fallbackLanguage && !fs.existsSync(file)) return {};
  return JSON.parse(execFileSync("/usr/bin/plutil", ["-convert", "json", "-o", "-", file], { encoding: "utf8" }));
}

let messages;
function text(key, ...values) {
  if (!messages) {
    const language = selectLanguage(availableLanguages(), preferredLanguages());
    const english = readTable(fallbackLanguage);
    messages = language === fallbackLanguage ? english : { ...english, ...readTable(language) };
  }
  let next = 0;
  return (messages[key] ?? key).replace(/%(?:(\d+)\$)?@/g, (placeholder, index) =>
    values[index ? Number(index) - 1 : next++] ?? placeholder
  );
}

function snapshotStrings() {
  return availableLanguages().flatMap((language) => {
    const folder = language + ".lproj";
    const directory = path.join(resourcesDir, folder);
    return fs.readdirSync(directory, { withFileTypes: true })
      .filter((entry) => entry.isFile() && /\.(strings|stringsdict)$/.test(entry.name))
      .map((entry) => entry.name)
      .sort()
      .map((file) => ({
        name: path.join(folder, file),
        contents: fs.readFileSync(path.join(directory, file)),
      }));
  });
}

module.exports = { selectLanguage, snapshotStrings, text };
