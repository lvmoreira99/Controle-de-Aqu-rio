import { registerPlugin } from "@capacitor/core";
import { App } from "@capacitor/app";
import { PushNotifications as Push } from "@capacitor/push-notifications";
import { supabase } from "../supabaseClient.js";
import { state, modal, toast, navigateToRoutine } from "../app.js";

const gate = registerPlugin("MobileGate");
const groups = [
  ["Cuidados com o aquário", ["tpa","Trocas parciais de água"], ["rotina_prevista","Tarefas e manutenções"],
    ["ciclagem_concluida","Conclusão de ciclagem"], ["sem_medicao","45 dias sem registrar parâmetros"]],
  ["Produtos", ["item_validade_proxima","Cinco dias antes do vencimento"], ["item_validade_hoje","Vencimento no dia"]]
];
const tokenKey = "mobile-token";
let uid, prefs, muted = [], pending, ready = false, active = false;
const save = () => localStorage.setItem("mobile:" + uid, JSON.stringify(prefs));
const fail = () => toast("Não foi possível atualizar as notificações. Tente novamente.");
let tasks = Promise.resolve();
function enqueue(fn) {
  const result = tasks.then(fn);
  tasks = result.catch(fail);
  return result;
}
async function config(args = {}) {
  const {data,error} = await supabase.rpc("mobile_config", args);
  if (error) throw error;
  muted = data.muted;
  return data;
}
async function bind(enabled) {
  active = enabled;
  await gate.bind({uid:enabled ? uid : "", muted:muted.join(",")});
}
async function disable() {
  await bind(false);
  const token = localStorage.getItem(tokenKey);
  if (token) {
    await config({p_token:token,p_enable:false});
    localStorage.removeItem(tokenKey);
  }
}
async function refresh() {
  const status = await gate.status();
  ready = status.ready;
  if (!ready || !status.allowed || !prefs.enabled) return disable();
  await config();
  await bind(true);
  await Push.register();
}
Push.addListener("registration", ({value}) => enqueue(async () => {
  if (!uid || uid!==state.user?.id || !active || !(await gate.status()).allowed) return;
  const previous = localStorage.getItem(tokenKey);
  if (previous && previous!==value) await config({p_token:previous});
  localStorage.setItem(tokenKey,value);
  await config({p_token:value,p_enable:true});
}));
Push.addListener("registrationError",fail);
function route() {
  if (!pending || !uid) return;
  const data = pending;
  pending = null;
  if (data.uid!==uid) return;
  if (["tpa","rotina_prevista"].includes(data.category)) navigateToRoutine(data.date);
  else location.hash = data.category==="sem_medicao" ? "parametros" :
    data.category==="ciclagem_concluida" ? "aquarios" : "itens";
}
Push.addListener("pushNotificationActionPerformed", ({notification}) => {
  pending = notification.data;
  route();
});

async function enable() {
  if (!ready) return toast("O envio ainda não está configurado nesta versão.");
  prefs.enabled=true;
  prefs.stop=true;
  save();
  const before=await Push.checkPermissions();
  if (before.receive==="denied" || (before.receive==="granted" && !(await gate.status()).allowed)) {
    prefs.stop=Boolean(prefs.last);
    save();
    await gate.settings();
  } else {
    if (before.receive!=="granted") await Push.requestPermissions();
    if (!(await gate.status()).allowed) {
      prefs.stop=false;
      save();
    }
    await refresh();
  }
}
async function offer(reason) {
  if (!ready || active || prefs.stop || prefs.last || prefs[reason]) return;
  if (reason!=="existing" && reason!=="last" && reason!=="aquarios" && !prefs.aquarios && !prefs.existing) return;
  const first = !prefs.lastAt;
  const {receive} = await Push.checkPermissions();
  prefs[reason]=true;
  prefs.lastAt=Date.now();
  if (reason==="last") prefs.stop=true;
  save();
  if (first && receive==="prompt") return enable();
  const dialog=modal("Lembretes no celular",`
    <p>Receba avisos de manutenção, trocas de água e vencimento de produtos. Você escolhe o que receber em <strong>Minha Conta</strong>.</p>
    <button type="button" class="btn primary" data-allow>Ativar notificações</button>`);
  dialog.querySelector(".modal").classList.add("mobile-reminder");
  dialog.querySelector("h2").insertAdjacentHTML("afterbegin", '<i class="fa-regular fa-bell" aria-hidden="true"></i>');
  dialog.querySelector("[data-allow]").onclick=()=>{
    dialog.remove();
    enqueue(enable);
  };
}
async function resume() {
  if (!uid || uid!==state.user?.id) return;
  await refresh();
  if (active) { prefs.stop=true; save(); }
  else if (prefs.lastAt && Date.now()-prefs.lastAt>=30*86400000) await offer("last");
}
App.addListener("appStateChange",({isActive})=>{ if(isActive) enqueue(resume); });
async function start(id) {
  const info=await config();
  uid=id;
  prefs=JSON.parse(localStorage.getItem("mobile:"+uid)||"null");
  if (!prefs) {
    prefs={};
    for(const key of ["aquarios","rotinas","fauna","itens"]) prefs[key]=info[key];
    save();
  }
  await resume();
  if (info.existing && !prefs.lastAt) await offer("existing");
  route();
}
function settings() {
  const dialog=modal("Notificações",`<div class="mobile-choices">
    <label>Receber neste aparelho<input type="checkbox" role="switch" value="device" ${active?"checked":""}></label>
    ${groups.map(([title,...rows])=>`<h3>${title}</h3>${rows.map(([key,label])=>
      `<label>${label}<input type="checkbox" role="switch" value="${key}" ${muted.includes(key)?"":"checked"}></label>`).join("")}`).join("")}
    <p class="muted">As categorias valem para todos os seus aparelhos. Os avisos continuam disponíveis no sininho.</p></div>`);
  dialog.onchange=event=>{
    const input=event.target;
    input.disabled=true;
    enqueue(async()=>{
      try {
        if(input.value==="device") {
          if(input.checked) await enable();
          else { prefs.enabled=false; prefs.stop=true; save(); await disable(); }
        } else {
          const next=new Set(muted);
          if(input.checked) next.delete(input.value); else next.add(input.value);
          await config({p_muted:[...next]});
          await bind(active);
        }
      } finally {
        input.checked=input.value==="device"?active:!muted.includes(input.value);
        input.disabled=false;
      }
    });
  };
}
window.mobilePush={
  login:id=>{if(uid!==id) enqueue(async()=>{ if(uid!==id && state.user?.id===id) await start(id); });},
  created:key=>enqueue(()=>{if(uid && uid===state.user?.id) return offer(key);}),
  settings:()=>enqueue(async()=>{await resume(); if(uid) settings();}),
  signedOut:()=>enqueue(async()=>{
    uid=null;
    pending=null;
    await bind(false);
  }),
  logout:()=>enqueue(async()=>{
    try { await disable(); } catch { await gate.bind({uid:""}); }
    uid=null;
    pending=null;
  })
};
