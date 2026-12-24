const ENDPOINT = "https://dqtghqqnfcbajqqzdeof.supabase.co/functions/v1/exclusao-conta";
const SENT_MESSAGE = "Se houver uma conta associada ao endereço de e-mail informado, você receberá as instruções para confirmar a exclusão. Lembre-se de que essa é uma ação definitiva e não poderá ser desfeita.";

if (document.querySelector("#app")) {
  document.body.innerHTML = `
  <main class="auth-page deletion-page">
    <div class="deletion-layout">
    <section class="auth-card" aria-labelledby="page-title">
      <div class="auth-brand"><img src="/icons/logo.svg" width="42" height="42" alt=""><strong>Controle de Aquário</strong></div>
      <div class="auth-intro">
        <h1 id="page-title" tabindex="-1">Solicitar exclusão da conta</h1>
      </div>
      <form id="request-form" class="auth-form">
        <div class="field">
          <label for="email">Endereço de e-mail associado à conta</label>
          <input id="email" name="email" type="email" autocomplete="email" required maxlength="254">
        </div>
        <div id="verification"></div>
        <button id="request-button" class="btn primary auth-submit" type="submit" disabled>Solicitar exclusão dos meus dados</button>
      </form>
      <form id="confirm-form" class="auth-form" hidden>
        <p>Confirme a exclusão definitiva da conta associada ao link recebido por e-mail.</p>
        <button id="confirm-button" class="btn danger auth-submit" type="submit">Confirmar exclusão da conta</button>
      </form>
      <p id="message" role="status" aria-live="polite"></p>
      <nav class="auth-footnote" aria-label="Documentos">
        <a class="auth-link" href="/politica-de-privacidade">Política de Privacidade</a> ·
        <a class="auth-link" href="/termos-de-servico">Termos de Serviço</a> ·
        <a class="auth-link" href="/fale-conosco">Fale conosco</a>
      </nav>
      <p class="auth-footnote"><a class="auth-link" href="/">Voltar ao Controle de Aquário</a></p>
    </section>
    <aside class="deletion-guide" aria-labelledby="guide-title">
      <h2 id="guide-title">Como funciona a exclusão?</h2>
      <ol>
        <li><strong>Informe seu e-mail</strong><p>Use o endereço cadastrado no Controle de Aquário, inclusive se você entra pelo Google.</p></li>
        <li><strong>Confira sua caixa de entrada</strong><p>Se houver uma conta com esse e-mail, enviaremos um link de confirmação. Confira também a pasta de spam.</p></li>
        <li><strong>Confirme pelo link</strong><p>Abra o link e selecione “Confirmar exclusão da conta”. A exclusão só começa após essa confirmação.</p></li>
        <li><strong>Receba a confirmação por e-mail</strong><p>Assim que a exclusão for concluída, enviaremos um novo e-mail para confirmar que sua conta foi excluída.</p></li>
      </ol>
      <p class="notice"><strong>A exclusão é definitiva.</strong> Serão removidos seu perfil, aquários, fotos, registros e configurações.</p>
    </aside>
    </div>
  </main>
  `;
}

const requestForm = document.querySelector("#request-form");
const confirmForm = document.querySelector("#confirm-form");
const requestButton = document.querySelector("#request-button");
const confirmButton = document.querySelector("#confirm-button");
const message = document.querySelector("#message");
const title = document.querySelector("#page-title");
function showReceipt(heading, description) {
  title.textContent = heading;
  message.textContent = description;
  title.closest(".auth-card").classList.add("receipt");
  title.focus();
}
const token = new URLSearchParams(location.hash.slice(1)).get("token");

if (location.hash) history.replaceState(null, "", location.pathname + location.search);

async function post(body) {
  const response = await fetch(ENDPOINT, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify(body),
    referrerPolicy: "no-referrer"
  });
  if (body.acao === "confirmar" && response.status === 400) {
    throw new Error("Este link é inválido, já foi usado ou expirou. Solicite um novo link.");
  }
  if (!response.ok) throw new Error("Não foi possível concluir a operação. Tente novamente mais tarde.");
}

if (token !== null) {
  requestForm.hidden = true;
  title.textContent = "Confirmar exclusão da conta";
  confirmForm.hidden = false;
  if (!/^[A-Za-z0-9_-]{43,128}$/.test(token)) {
    confirmButton.disabled = true;
    message.textContent = "Este link de confirmação é inválido.";
  } else {
    confirmForm.addEventListener("submit", async event => {
      event.preventDefault();
      confirmButton.disabled = true;
      message.textContent = "Processando a exclusão...";
      try {
        await post({ acao: "confirmar", token });
        showReceipt("Confirmação recebida", "A exclusão da conta será processada.");
        confirmForm.hidden = true;
      } catch (error) {
        message.textContent = error.message;
        confirmButton.disabled = false;
      }
    });
  }
} else {
  let widget;
  try {
    const response = await fetch(ENDPOINT, { referrerPolicy: "no-referrer" });
    if (!response.ok) throw new Error("Serviço indisponível.");
    const config = await response.json();
    if (typeof config.siteKey !== "string" || !config.siteKey) throw new Error("Verificação indisponível.");
    await new Promise((resolve, reject) => {
      const script = document.createElement("script");
      script.src = "https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit";
      script.onload = resolve;
      script.onerror = reject;
      document.head.append(script);
    });
    widget = window.turnstile.render("#verification", {
      sitekey: config.siteKey,
      action: "exclusao_conta",
      size: document.querySelector("#verification")?.clientWidth < 300 ? "compact" : "normal",
      callback: () => { requestButton.disabled = false; },
      "expired-callback": () => { requestButton.disabled = true; },
      "error-callback": () => {
        requestButton.disabled = true;
        message.textContent = "Não foi possível concluir a verificação de segurança. Tente novamente.";
      }
    });
  } catch {
    message.textContent = "O serviço de exclusão está indisponível no momento. Tente novamente mais tarde.";
  }
  requestForm.addEventListener("submit", async event => {
    event.preventDefault();
    if (requestButton.disabled || !requestForm.reportValidity()) return;
    const verification = window.turnstile.getResponse(widget);
    if (!verification) {
      requestButton.disabled = true;
      message.textContent = "Conclua a verificação de segurança.";
      return;
    }
    requestButton.disabled = true;
    message.textContent = "Enviando solicitação...";
    try {
      await post({
        acao: "solicitar",
        email: document.querySelector("#email").value.trim(),
        verificacao: verification
      });
      requestForm.hidden = true;
      showReceipt("Solicitação de exclusão recebida", SENT_MESSAGE);
    } catch (error) {
      message.textContent = error.message;
      window.turnstile.reset(widget);
    }
  });
}
