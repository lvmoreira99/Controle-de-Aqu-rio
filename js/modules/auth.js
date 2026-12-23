import { supabase } from "../supabaseClient.js";
import { refresh, toast } from "../app.js";

export const RECOVERY_SESSION_KEY = "controle-aquario-password-recovery";

const escapeHtml = (value = "") => String(value).replace(/[&<>"']/g, c => ({
  "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;"
}[c]));

function attachBrazilPhoneMask(input) {
  if (!input) return;
  input.addEventListener("input", () => {
    const digits = input.value.replace(/\D/g, "").slice(0, 11);
    if (digits.length <= 2) {
      input.value = digits ? `(${digits}` : "";
      return;
    }
    const area = digits.slice(0, 2);
    const number = digits.slice(2);
    input.value = number.length > 4
      ? `(${area}) ${number.slice(0, -4)}-${number.slice(-4)}`
      : `(${area}) ${number}`;
  });
}

export function renderAuth(onboarding = false, profile = {}, screen = "login") {
  const app = document.querySelector("#app");
  const isRecovery = screen === "recovery" && !onboarding;
  const isSignup = screen === "signup" && !onboarding;
  const safeName = escapeHtml(profile.nome || "");
  const safePhone = escapeHtml(profile.telefone || "");

  app.innerHTML = `
    <main class="auth-page">
      <section class="auth-card${onboarding ? " onboarding" : ""}">
        <div class="auth-brand">
          <span class="auth-logo"><i class="fa-solid fa-fish-fins"></i></span>
          <span>Controle de <strong>Aquário</strong></span>
        </div>
        <div class="auth-intro">
          ${onboarding ? '<span class="step-label">Etapa 2 de 2</span>' : ""}
          <h1>${onboarding ? "Finalize seu perfil" : (isRecovery ? "Defina sua nova senha" : (isSignup ? "Crie sua conta" : "Bem-vindo de volta"))}</h1>
          <p>${onboarding
            ? (screen === "google" ? "Você já entrou com o Google. Confira seu nome e informe seu telefone com DDD para concluir o cadastro." : "Confira seu nome e informe seu telefone com DDD para concluir o cadastro.")
            : (isRecovery ? "Escolha uma nova senha para sua conta." : (isSignup ? "Cadastre-se para organizar e acompanhar seus aquários." : "Entre para continuar acompanhando seus aquários."))}</p>
        </div>

        ${onboarding ? `
          <form id="authform" class="auth-form">
            <div class="field"><label for="nome">Nome completo</label><input id="nome" name="nome" autocomplete="name" required minlength="2" value="${safeName}" placeholder="Como podemos chamar você?"></div>
            <div class="field"><label for="telefone">Telefone</label><input id="telefone" name="telefone" type="tel" autocomplete="tel" required placeholder="(21) 99999-9999" value="${safePhone}"></div>
            <button class="btn primary auth-submit" type="submit">Salvar e acessar meus aquários</button>
          </form>
        ` : isRecovery ? `
          <form id="authform" class="auth-form">
            <div class="field"><label for="senha">Nova senha</label><input id="senha" name="senha" type="password" autocomplete="new-password" minlength="6" required placeholder="Mínimo de 6 caracteres"></div>
            <div class="field"><label for="confirmarSenha">Confirmar nova senha</label><input id="confirmarSenha" name="confirmarSenha" type="password" autocomplete="new-password" minlength="6" required placeholder="Digite a senha novamente"></div>
            <button class="btn primary auth-submit" type="submit">Salvar nova senha</button>
          </form>
          <p class="auth-switch"><button type="button" class="auth-link" id="cancel-recovery">Cancelar e sair</button></p>
        ` : isSignup ? `
          <form id="authform" class="auth-form">
            <div class="field"><label for="email">E-mail</label><input id="email" name="email" type="email" autocomplete="email" required placeholder="voce@exemplo.com"></div>
            <div class="field"><label for="senha">Senha</label><input id="senha" name="senha" type="password" autocomplete="new-password" minlength="6" required placeholder="Mínimo de 6 caracteres"></div>
            <div class="field" hidden><label for="confirmarSenha">Confirmar senha</label><input id="confirmarSenha" name="confirmarSenha" type="password" autocomplete="new-password" minlength="6" disabled required placeholder="Digite a senha novamente"></div>
            <div class="field" hidden><label for="nome">Nome completo</label><input id="nome" name="nome" autocomplete="name" disabled required minlength="2" placeholder="Seu nome"></div>
            <div class="field" hidden><label for="telefone">Telefone</label><input id="telefone" name="telefone" type="tel" autocomplete="tel" disabled required placeholder="(21) 99999-9999"></div>
            <button class="btn primary auth-submit" type="submit">Criar minha conta</button>
          </form>
          <div class="auth-divider"><span>ou</span></div>
          <button class="btn auth-google" id="google" type="button"><i class="fa-brands fa-google"></i> Criar conta com o Google</button>
          <p class="auth-switch">Já tem uma conta? <button type="button" class="auth-link" id="show-login">Entrar</button></p>
          <p class="auth-footnote">Ao criar sua conta, você concorda com os <a href="/termos-de-servico" target="_blank" rel="noopener">Termos de Serviço</a> e reconhece que leu a <a href="/politica-de-privacidade" target="_blank" rel="noopener">Política de Privacidade</a>.</p>
        ` : `
          <form id="authform" class="auth-form">
            <div class="field"><label for="email">E-mail</label><input id="email" name="email" type="email" autocomplete="email" required placeholder="voce@exemplo.com"></div>
            <div class="field"><label for="senha">Senha</label><input id="senha" name="senha" type="password" autocomplete="current-password" required placeholder="Sua senha"></div>
            <div class="auth-forgot"><button type="button" class="auth-link" id="forgot">Esqueceu sua senha?</button></div>
            <button class="btn primary auth-submit" type="submit">Entrar</button>
          </form>
          <div class="auth-divider"><span>ou</span></div>
          <button class="btn auth-google" id="google" type="button"><i class="fa-brands fa-google"></i> Continuar com Google</button>
          <p class="auth-switch">Ainda não tem uma conta? <button type="button" class="auth-link" id="show-signup">Criar conta</button></p>
        `}
        ${onboarding ? `<p class="auth-footnote">Em seguida, você poderá cadastrar seu primeiro aquário.</p>` : ""}
      </section>
      <p class="auth-caption">Seu aquário organizado, cuidado a cuidado.</p>
    </main>`;

  const form = document.querySelector("#authform");
  attachBrazilPhoneMask(form.querySelector('[name="telefone"]'));
  const showField = (field, visible) => {
    field.disabled = !visible;
    field.closest(".field").hidden = !visible;
  };
  let details = false;
  if (isSignup) {
    const { senha, confirmarSenha } = form.elements;
    const updateConfirmation = () => {
      showField(confirmarSenha, senha.value.length >= 4);
      if (confirmarSenha.disabled) confirmarSenha.value = "";
    };
    senha.addEventListener("input", updateConfirmation);
    senha.addEventListener("change", updateConfirmation);
    updateConfirmation();
  }
  form.onsubmit = async event => {
    event.preventDefault();
    const button = form.querySelector('button[type="submit"]');
    const data = Object.fromEntries(new FormData(form));
    if (isSignup && !details) {
      if (data.senha !== data.confirmarSenha) return toast("As senhas não coincidem.");
      details = true;
      showField(form.elements.nome, true);
      showField(form.elements.telefone, true);
      button.textContent = "Finalizar criação de conta";
      form.elements.nome.focus();
      return;
    }
    button.disabled = true;
    button.textContent = onboarding || isRecovery ? "Salvando..." : (isSignup ? "Criando conta..." : "Entrando...");
    try {
      if (isRecovery) {
        if (data.senha !== data.confirmarSenha) throw new Error("As senhas não coincidem.");
        const { error } = await supabase.auth.updateUser({ password: data.senha });
        if (error) throw error;
        sessionStorage.removeItem(RECOVERY_SESSION_KEY);
        await refresh();
        toast("Senha atualizada.");
        return;
      }
      if (onboarding) {
        const phoneDigits = String(data.telefone || "").replace(/\D/g, "");
        if (phoneDigits.length < 10 || phoneDigits.length > 11) throw new Error("Informe um telefone brasileiro válido com DDD.");
        const { data: { user } } = await supabase.auth.getUser();
        const { error } = await supabase.from("profiles").update({ nome: data.nome.trim(), telefone: data.telefone.trim() }).eq("id", user.id);
        if (error) throw error;
        toast("Cadastro atualizado.");
        location.hash = "aquarios";
        location.reload();
        return;
      }
      if (isSignup) {
        const phoneDigits = String(data.telefone || "").replace(/\D/g, "");
        if (phoneDigits.length < 10 || phoneDigits.length > 11) throw new Error("Informe um telefone brasileiro válido com DDD.");
        if (String(data.nome || "").trim().length < 2) throw new Error("Informe seu nome completo.");
        if (data.senha !== data.confirmarSenha) throw new Error("As senhas não coincidem.");
        const { data: result, error } = await supabase.auth.signUp({
          email: data.email.trim(),
          password: data.senha,
          options: { data: { full_name: data.nome.trim(), phone: data.telefone.trim() } }
        });
        if (error) throw error;
        if (result.session) {
          toast("Conta criada com sucesso.");
        } else {
          toast("Cadastro enviado. Confirme seu e-mail para entrar.");
          renderAuth(false, {}, "login");
        }
      } else {
        const { error } = await supabase.auth.signInWithPassword({ email: data.email.trim(), password: data.senha });
        if (error) throw error;
      }
    } catch (error) {
      toast(error.message || "Não foi possível concluir. Tente novamente.");
      button.disabled = false;
      button.textContent = onboarding ? "Salvar e acessar meus aquários" : (isRecovery ? "Salvar nova senha" : (isSignup ? "Finalizar criação de conta" : "Entrar"));
    }
  };

  document.querySelector("#show-signup")?.addEventListener("click", () => renderAuth(false, {}, "signup"));
  document.querySelector("#show-login")?.addEventListener("click", () => renderAuth(false, {}, "login"));
  document.querySelector("#cancel-recovery")?.addEventListener("click", async event => {
    const button = event.currentTarget;
    button.disabled = true;
    try {
      const { error } = await supabase.auth.signOut();
      if (error) throw error;
      sessionStorage.removeItem(RECOVERY_SESSION_KEY);
      await refresh();
    } catch (error) {
      toast(error.message || "Não foi possível sair.");
      button.disabled = false;
    }
  });
  document.querySelector("#google")?.addEventListener("click", async event => {
    const button = event.currentTarget;
    button.disabled = true;
    try {
      if (window.Capacitor?.isNativePlatform?.()) {
        await window.startGoogleLogin();
        button.disabled = false;
        return;
      }
      const { error } = await supabase.auth.signInWithOAuth({ provider: "google", options: { redirectTo: location.origin + location.pathname } });
      if (error) throw error;
    } catch (error) {
      toast(error.message || "Não foi possível iniciar o acesso com Google.");
      button.disabled = false;
    }
  });
  document.querySelector("#forgot")?.addEventListener("click", async () => {
    const email = document.querySelector('[name="email"]').value.trim();
    if (!email) return toast("Informe seu e-mail para recuperar a senha.");
    const { error } = await supabase.auth.resetPasswordForEmail(email, { redirectTo: window.Capacitor?.isNativePlatform?.() ? "https://aquario.pettricor.com.br/" : location.origin + location.pathname });
    toast(error ? error.message : "Enviamos as instruções de recuperação para seu e-mail.");
  });
}
