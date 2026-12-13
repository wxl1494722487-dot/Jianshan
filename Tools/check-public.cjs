// Inspect tracked files before publishing, or a freshly extracted source archive.
const fs = require("node:fs");
const path = require("node:path");
const assert = require("node:assert/strict");
const {execFileSync} = require("node:child_process");
process.chdir(path.join(__dirname,".."));
const files = fs.existsSync(".git")
  ? execFileSync("git",["ls-files","-z"],{encoding:"utf8"}).split("\0").filter(Boolean)
  : fs.readdirSync(".",{recursive:true}).filter(f=>!fs.lstatSync(f).isDirectory()).map(f=>f.split(path.sep).join("/"));
const expectedJSON = ["Reader/Assets.xcassets/Contents.json","Reader/Assets.xcassets/AppIcon.appiconset/Contents.json"];
const read = f => fs.readFileSync(f,"utf8");
assert.deepEqual(files.filter(f=>/\.json$/i.test(f)).sort(),expectedJSON.sort(),"Unexpected JSON files");
assert.deepEqual(files.filter(f=>/\.(tt[cf]|otf|woff2?)$/i.test(f)),["Reader/NotoSerifSC-Regular.otf"]);
for (const f of files) {
  assert(!fs.lstatSync(f).isSymbolicLink(),"Unexpected symlink: "+f);
  assert(!/(^|\/)(\.env.*|build|xcuserdata|\.swiftpm|node_modules|local\.properties)(\/|$)|\.(ipa|apk|aab|p8|p12|pem|key|jks|pass|keystore|mobileprovision|zip|db|sqlite|log)$/i.test(f),f);
  if (/\.(png|otf)$/.test(f)) continue;
  const data = read(f);
  assert(!/-----BEGIN (?:RSA |OPENSSH |EC )?PRIVATE KEY-----|gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,}/.test(data),f);
  if (/^(Reader\/.*\.swift|Android\/(src\/.*\.java|assets\/.*|qa\.cjs|build\.sh))$/.test(f)) {
    const remote = data.replaceAll("https://appassets.androidplatform.net/","");
    assert(!/https?:\/\/[a-z0-9]/i.test(remote),"Review embedded URL in "+f);
  }
}
const project = read("Folio.xcodeproj/project.pbxproj");
const ios = read("Reader/Library.swift");
const android = read("Android/assets/core.js");
assert(!project.includes("Books/") && !project.includes("DEVELOPMENT_TEAM"));
assert(!read("Android/build.sh").includes("Reader/Books/"));
for (const f of files) {
  if (!f.startsWith("Vendor/SwiftSoup/Sources/")) assert(!/(^|\/)(books|sources|documents|library|readerfonts)\//i.test(f),f);
  assert(!/\.(jpg|jpeg|epub|mobi|pdf|db|sqlite3|plist|cer|pfx)$/i.test(f),f);
}
assert(ios.includes("var books: [Book] = []"));
assert(android.includes("{books:[],marks:{},history:[],days:{}"));
assert(ios.includes("var sources: [Source] = []"));
assert(read("Android/assets/main.js").includes("readLocal('user-sources.json'))||'[]'"));
console.log("Public tree OK:",files.length,"files, zero books, zero sources, one open font.");
