import {supabase,friendlyError} from "./supabaseClient.js";
import {renderAuth} from "./modules/auth.js";
import {renderAquarios} from "./modules/aquarios.js";
import {renderFauna} from "./modules/fauna.js";
import {renderItens} from "./modules/itens.js";
import {renderParametros} from "./modules/parametros.js";
import {renderFinanceiro} from "./modules/financeiro.js";
import {renderConfiguracoes} from "./modules/configuracoes.js";
const tabs=[["aquarios","Aquários","fa-solid fa-fish"],["fauna","Fauna","fa-solid fa-water"],["itens","Itens & Estoque","fa-solid fa-boxes-stacked"],["parametros","Parâmetros","fa-solid fa-flask"],["financeiro","Financeiro & Rotinas","fa-solid fa-chart-line"],["configuracoes","Configurações","fa-solid fa-gear"]];
const renderers={aquarios:renderAquarios,fauna:renderFauna,itens:renderItens,parametros:renderParametros,financeiro:renderFinanceiro,configuracoes:renderConfiguracoes};
export const state={user:null,profile:null,aquarioId:""};
export function toast(msg){const el=document.querySelector("#toast");el.className="toast";el.textContent=msg;setTimeout(()=>{el.className=""},4500)}
export async function run(action){try{return await action()}catch(e){console.error(e);toast(friendlyError(e));throw e}}
export function modal(title,body){const w=document.createElement("div");w.className="modalback";w.innerHTML=`<section class="modal"><div class="modalhead"><h2>${title}</h2><button class="btn" data-close>✕</button></div>${body}</section>`;w.addEventListener("click",e=>{if(e.target===w||e.target.closest("[data-close]"))w.remove()});document.body.append(w);return w}
export async function refresh(){const {data:{user}}=await supabase.auth.getUser();state.user=user;if(!user){renderAuth();return}const {data:profile,error}=await supabase.from("profiles").select("*").eq("id",user.id).single();if(error){toast(friendlyError(error));return}state.profile=profile;if(!profile.cadastro_completo){renderAuth(true,profile);return}renderShell(location.hash.slice(1)||"aquarios")}
function renderShell(tab){if(!renderers[tab])tab="aquarios";const nav=()=>tabs.map(([id,label,icon])=>`<button class="navbtn ${id===tab?"active":""}" data-tab="${id}"><i class="${icon}"></i>${label}</button>`).join("");document.querySelector("#app").innerHTML=`<div class="shell"><header class="top"><div class="brand"><i class="fa-solid fa-fish-fins"></i> Controle de Aquário</div><div class="topright"><span class="muted useremail">${state.profile?.nome||state.user.email}</span><button class="btn" id="signout" title="Sair"><i class="fa-solid fa-right-from-bracket"></i></button></div></header><div class="layout"><aside class="side">${nav()}</aside><main id="view"></main><nav class="bottom">${nav()}</nav></div></div>`;document.querySelectorAll("[data-tab]").forEach(b=>b.onclick=()=>{location.hash=b.dataset.tab});document.querySelector("#signout").onclick=async()=>{await supabase.auth.signOut();refresh()};renderers[tab]();}
window.addEventListener("hashchange",()=>{if(state.user)renderShell(location.hash.slice(1))});supabase.auth.onAuthStateChange(()=>setTimeout(refresh,0));if("serviceWorker"in navigator)window.addEventListener("load",()=>navigator.serviceWorker.register("./sw.js").catch(console.warn));refresh();
