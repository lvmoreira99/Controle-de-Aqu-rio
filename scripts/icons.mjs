import sharp from "sharp";
import { readFile } from "node:fs/promises";
const source = await readFile("icons/logo.svg");
const base = "android/app/src/main/res";
for (const [density, scale] of Object.entries({mdpi:1, hdpi:1.5, xhdpi:2, xxhdpi:3, xxxhdpi:4})) {
  for (const variant of ["", "_round", "_foreground"]) {
    const adaptive = variant === "_foreground";
    const width = (adaptive ? 108 : 48) * scale;
    const size = Math.round((adaptive ? 60 : 34) * scale);
    const icon = await sharp(source).resize(size).png().toBuffer();
    const side = width / 2;
    const background = variant === "_round"
      ? '<circle cx="' + side + '" cy="' + side + '" r="' + side + '" fill="#07131f"/>'
      : adaptive ? "" : '<rect width="100%" height="100%" rx="20%" fill="#07131f"/>';
    const svg = '<svg xmlns="http://www.w3.org/2000/svg" width="' + width + '" height="' + width + '">' + background + '</svg>';
    await sharp(Buffer.from(svg)).composite([{input:icon}]).png()
      .toFile(base + "/mipmap-" + density + "/ic_launcher" + variant + ".png");
  }
}
