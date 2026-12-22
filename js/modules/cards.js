const opened = new Set();

export function loadingCards(key) {
  if (opened.has(key)) return '<p class="empty">Carregando…</p>';
  opened.add(key);
  return '<span class="loading-label" role="status">Carregando…</span>' +
    '<div class="card skeleton" aria-hidden="true"><i></i><i></i><i></i></div>'.repeat(3);
}

export function createPager(nav, redraw) {
  let page = 1, size = 10, previousFilter;
  nav.onchange = event => {
    size = Number(event.target.value);
    page = 1;
    redraw();
    nav.querySelector("select")?.focus({ preventScroll: true });
  };
  nav.onclick = event => {
    const button = event.target.closest("button[data-step]");
    if (!button || button.disabled) return;
    page += Number(button.dataset.step);
    redraw();
    const grid = nav.previousElementSibling;
    grid.scrollIntoView({ block: "start" });
    grid.querySelector("button")?.focus({ preventScroll: true });
  };
  return (rows, filter) => {
    if (filter !== previousFilter) page = 1;
    previousFilter = filter;
    nav.hidden = rows.length <= 15;
    if (nav.hidden) {
      page = 1;
      nav.innerHTML = "";
      return rows;
    }
    const pages = Math.ceil(rows.length / size);
    page = Math.min(page, pages);
    nav.innerHTML = `<label>Por página <select>${[10,20,50,100].map(n =>
      `<option${n === size ? " selected" : ""}>${n}</option>`).join("")}</select></label>
      <button type="button" class="btn" aria-label="Página anterior" data-step="-1" ${page === 1 ? "disabled" : ""}>‹</button>
      <span aria-live="polite">${page} de ${pages}</span>
      <button type="button" class="btn" aria-label="Próxima página" data-step="1" ${page === pages ? "disabled" : ""}>›</button>`;
    return rows.slice((page - 1) * size, page * size);
  };
}
