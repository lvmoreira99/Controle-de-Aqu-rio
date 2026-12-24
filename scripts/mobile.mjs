import { build } from "esbuild";
import { cp, mkdir, writeFile } from "node:fs/promises";
import postcss from "postcss";
import tailwind from "tailwindcss";

await mkdir("www/css", { recursive: true });
const vendor = (src, dest) => cp("node_modules/" + src, "www/" + dest, { recursive: true });
await mkdir("www/js", { recursive: true });
await cp("js/theme.js", "www/js/theme.js");
await cp("icons", "www/icons", { recursive: true });
await cp("css", "www/css", { recursive: true });
await vendor("chart.js/dist/chart.umd.min.js", "chart.js");
await vendor("@fortawesome/fontawesome-free/css/all.min.css", "css/icons.css");
await vendor("@fortawesome/fontawesome-free/webfonts", "webfonts");
let fonts = "";
for (const [slug, name] of [["dm-sans", "DM Sans"], ["manrope", "Manrope"]]) {
  await vendor(`@fontsource-variable/${slug}/files/${slug}-latin-wght-normal.woff2`, slug + ".woff2");
  fonts += `@font-face{font-family:"${name}";src:url(./${slug}.woff2);font-weight:200 800;font-display:swap}\n`;
}
const styles = await postcss([tailwind({ content: ["./js/**/*.js"] })])
  .process("@tailwind base; @tailwind components; @tailwind utilities;", { from: undefined });
await writeFile("www/base.css", fonts + styles.css);
await build({
  entryPoints: ["scripts/native.js"], outfile: "www/app.js", bundle: true,
  format: "esm", minify: true, target: "chrome110",
  plugins: [{
    name: "documentos-publicos",
    setup(api) {
      api.onResolve({ filter: /^https:\/\/esm\.sh\// }, args => {
        if (args.path !== "https://esm.sh/@supabase/supabase-js@2") throw new Error(args.path);
        return api.resolve("@supabase/supabase-js", { kind: args.kind, resolveDir: args.resolveDir });
      });
      api.onLoad({ filter: /(?:auth|configuracoes)\.js$/ }, async ({ path }) => {
        const { readFile } = await import("node:fs/promises");
        const contents = (await readFile(path, "utf8")).replace(/href="\/(?=politica-de-privacidade|termos-de-servico|fale-conosco)/g, 'href="https://aquario.pettricor.com.br/');
        return { contents };
      });
    }
  }]
});
await writeFile("www/index.html", `<!doctype html>
<html lang="pt-BR"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<title>Controle de Aquário</title>
<link rel="stylesheet" href="base.css">
<link rel="stylesheet" href="css/icons.css">
<link rel="stylesheet" href="css/style.css">
<link rel="stylesheet" href="css/fauna.css">
<style>
.start-preview{min-height:100vh;background:#07131f}
.start-preview .brand{display:flex;align-items:center;gap:7px}
.start-preview img{width:21px}
.start-lines{padding:84px 18px 0}
.start-lines i{display:block;background:#183040;height:12px;border-radius:6px;margin-bottom:14px;width:38%}
.start-lines i+i{height:24px;width:63%}
.start-lines i:last-child{height:12px;width:85%}
.start-retry{text-align:center;color:var(--muted);padding:24px}
.start-retry p{margin-bottom:14px}
</style>
<script src="./js/theme.js"></script>
<link rel="stylesheet" href="./css/theme.css">
</head><body>
<div id="app"><div class="start-preview">
  <header class="top"><div class="brand"><img src="./icons/logo.svg" alt="">Controle de Aquário</div></header>
  <div class="start-lines" role="status" aria-label="Verificando acesso"><i></i><i></i><i></i></div>
  <div class="start-retry" hidden><p>A conexão está demorando. Verifique sua internet.</p>
    <button class="btn" type="button">Tentar novamente</button>
  </div>
</div></div>
<div id="toast" role="status"></div>
<script>
  const retry = document.querySelector(".start-retry");
  retry.querySelector("button").onclick = () => location.reload();
  const timer = setTimeout(() => { retry.hidden = false; }, 8000);
  const startup = new MutationObserver(() => {
    if (retry.isConnected) return;
    clearTimeout(timer);
    startup.disconnect();
    performance.mark("initial-screen");
  });
  startup.observe(document.querySelector("#app"), { childList: true });
</script>
<script type="module" src="app.js"></script></body></html>`);
