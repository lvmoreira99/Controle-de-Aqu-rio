// A hospedagem entrega index.html para as rotas públicas e publica os recursos de js/.
const slug = location.pathname.split("/")[1].replace(/\.html$/, "");
const url = "/js/documentos/" + slug + ".html";
try {
  const response = await fetch(url);
  const page = new DOMParser().parseFromString(await response.text(), "text/html");
  if (!response.ok || !page.querySelector("main h1")) throw new Error("Documento indisponível");
  document.title = page.title;
  document.head.querySelectorAll('link[rel="stylesheet"]').forEach(link => link.remove());
  document.head.append(page.querySelector('link[rel="stylesheet"]'));
  document.body.id = page.body.id;
  document.body.replaceChildren(page.querySelector("header"), page.querySelector(".layout"));
  document.querySelector("details").open = matchMedia("(min-width: 801px)").matches;
  if (location.hash) document.getElementById(location.hash.slice(1))?.scrollIntoView();
} catch {
  document.querySelector("#app").textContent = "Não foi possível abrir o documento. Atualize a página para tentar novamente.";
}
