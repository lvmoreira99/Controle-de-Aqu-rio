export function confirmAction(message, action = "Excluir") {
  const dialog = document.createElement("dialog");
  dialog.className = "confirm-dialog";
  dialog.setAttribute("role", "alertdialog");
  dialog.setAttribute("aria-labelledby", "confirm-title");
  dialog.setAttribute("aria-describedby", "confirm-message");
  dialog.innerHTML = '<form method="dialog"><h2 id="confirm-title"></h2><p id="confirm-message"></p>' +
    '<div class="form-actions"><button class="btn" value="cancel" autofocus>Cancelar</button>' +
    '<button class="btn danger" value="accept"></button></div></form>';
  dialog.querySelector("h2").textContent = action === "Excluir" ? "Confirmar exclusão" : "Confirmar alteração";
  dialog.querySelector("p").textContent = message;
  dialog.querySelector(".danger").textContent = action;
  document.body.append(dialog);
  return new Promise(resolve => {
    dialog.onclose = () => {
      dialog.remove();
      resolve(dialog.returnValue === "accept");
    };
    dialog.showModal();
  });
}
