const ENDPOINT = "https://dqtghqqnfcbajqqzdeof.supabase.co/functions/v1/exclusao-conta";
const SENT_MESSAGE = "Se houver uma conta associada ao endereço de e-mail informado, você receberá as instruções para confirmar a exclusão. Lembre-se de que essa é uma ação definitiva e não poderá ser desfeita.";

if (document.querySelector("#app")) {
  document.body.innerHTML = `
  <main class="auth-page">
    <section class="auth-card" aria-labelledby="page-title">
      <div class="auth-brand"><img src="/icons/logo.svg" width="42" height="42" alt=""><strong>Controle de Aquário</strong></div>
      <div class="auth-intro">
        <h1 id="page-title">Solicitar a exclusão da minha conta e dados</h1>
        <p>A exclusão é definitiva. Serão removidos seu perfil, aquários, fotos, registros e configurações.</p>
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
        <a class="auth-link" href="/termos-de-servico">Termos de Serviço</a>
      </nav>
      <p class="auth-footnote"><a class="auth-link" href="/">Voltar ao Controle de Aquário</a></p>
    </section>
  </main>
  `;
}

const requestForm = document.querySelector("#request-form");
const confirmForm = document.querySelector("#confirm-form");
const requestButton = document.querySelector("#request-button");
const confirmButton = document.querySelector("#confirm-button");
const message = document.querySelector("#message");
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
        message.textContent = "A confirmação foi recebida. A exclusão será processada.";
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
      message.textContent = SENT_MESSAGE;
    } catch (error) {
      message.textContent = error.message;
      window.turnstile.reset(widget);
    }
  });
}
