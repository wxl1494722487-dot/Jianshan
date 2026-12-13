// Run from a git checkout before publishing. Check tracked files, never the user's library.
const fs = require("node:fs");
const path = require("node:path");
const assert = require("node:assert/strict");
const {execFileSync} = require("node:child_process");
process.chdir(path.join(__dirname,".."));
const files = execFileSync("git",["ls-files","-z"],{encoding:"utf8"}).split("\0").filter(Boolean);
const ids = ["1342","25192","25242"];
const books = ids.map(id => "Reader/Books/"+id+".json");
const expectedJSON = [...books,"Reader/Assets.xcassets/Contents.json","Reader/Assets.xcassets/AppIcon.appiconset/Contents.json"];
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
assert.deepEqual([...project.matchAll(/path = "Books\/(\d+)\.json"/g)].map(m=>m[1]).sort(),ids);
assert.deepEqual([...ios.matchAll(/Book\(id:"(\d+)"/g)].map(m=>m[1]).sort(),ids);
assert.deepEqual([...android.matchAll(/\['(\d+)','/g)].map(m=>m[1]).sort(),ids);
assert(ios.includes("var sources: [Source] = []"));
assert(read("Android/assets/main.js").includes("readLocal('user-sources.json'))||'[]'"));
for (const book of books) {
  const chapters = JSON.parse(read(book));
  assert(chapters.length && chapters.every(c=>c.title && c.text && Object.keys(c).sort().join(",")==="text,title"),book);
  assert(!/https?:\/\//i.test(read(book)),book);
}
console.log("Public tree OK:",files.length,"files, three text-only books and one font.");
