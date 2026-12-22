(() => {
  const system = window.matchMedia("(prefers-color-scheme: dark)");
  const root = document.documentElement;
  function apply() {
    const mode = root.dataset.preference;
    const dark = mode === "dark" || (mode === "system" && system.matches);
    root.dataset.theme = dark ? "dark" : "light";
    document.querySelector('meta[name="theme-color"]')?.setAttribute("content", dark ? "#0b141b" : "#ffffff");
  }
  let saved;
  try { saved = localStorage.getItem("aquarium-theme"); } catch {}
  root.dataset.preference = ["dark", "light"].includes(saved) ? saved : "system";
  apply();
  system.addEventListener("change", apply);
  document.addEventListener("change", event => {
    if (event.target.id !== "theme-mode") return;
    root.dataset.preference = event.target.value;
    apply();
    try { localStorage.setItem("aquarium-theme", event.target.value); } catch {}
  });
})();
