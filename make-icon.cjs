const fs = require("node:fs");
const path = require("node:path");
const sharp = require("sharp");
const toIco = require("png-to-ico");

async function main() {
  const dir = path.join(__dirname, "build");
  fs.mkdirSync(dir, { recursive: true });
  const svg = fs.readFileSync(path.join(__dirname, "app-icon.svg"));
  const png = await sharp(svg).resize(256, 256).png().toBuffer();
  fs.writeFileSync(path.join(dir, "app-icon.png"), png);
  const ico = await toIco(png);
  fs.writeFileSync(path.join(dir, "app-icon.ico"), ico);
}
main().catch(error => { console.error(error); process.exit(1); });
