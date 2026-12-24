import "../js/modules/mobilePush.js";
import { App } from "@capacitor/app";
import { Browser } from "@capacitor/browser";
import { supabase } from "../js/supabaseClient.js";
import { toast } from "../js/app.js";

const callback = "br.com.pettricor.controleaquario://auth/callback";
let lastUrl;
async function finishGoogleLogin({ url } = {}) {
  if (!url || lastUrl === url || url.split(/[?#]/)[0] !== callback) return;
  lastUrl = url;
  try {
    const code = new URL(url).searchParams.get("code");
    if (!code) throw new Error();
    const { error } = await supabase.auth.exchangeCodeForSession(code);
    if (error) throw error;
  } catch {
    toast("Não foi possível concluir o acesso com Google. Tente novamente.");
  }
}

const ready = App.addListener("appUrlOpen", finishGoogleLogin);
ready.then(() => App.getLaunchUrl()).then(finishGoogleLogin).catch(() => {
  toast("Não foi possível verificar o retorno do Google.");
});

window.startGoogleLogin = async () => {
  await ready;
  const { data, error } = await supabase.auth.signInWithOAuth({
    provider: "google",
    options: { redirectTo: callback, skipBrowserRedirect: true }
  });
  if (error) throw error;
  await Browser.open({ url: data.url });
};
