import {createClient} from "https://esm.sh/@supabase/supabase-js@2";
export const SUPABASE_URL="https://dqtghqqnfcbajqqzdeof.supabase.co";
export const SUPABASE_ANON_KEY="sb_publishable_gU8f21TO_wjek1_EbUOrWg_2NgksJ66";
export const supabase=createClient(SUPABASE_URL,SUPABASE_ANON_KEY,{auth:{persistSession:true,autoRefreshToken:true,detectSessionInUrl:!window.Capacitor?.isNativePlatform?.(),flowType:window.Capacitor?.isNativePlatform?.()?"pkce":"implicit"}});
export const createPasswordVerificationClient=()=>createClient(SUPABASE_URL,SUPABASE_ANON_KEY,{auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false}});
export const BUCKET="aquamanager-media";
export const brl=v=>new Intl.NumberFormat("pt-BR",{style:"currency",currency:"BRL"}).format(Number(v||0));
export const dateBR=v=>v?new Intl.DateTimeFormat("pt-BR").format(new Date(v+"T12:00:00")):"—";
export function friendlyError(e){const m=e?.message||"Não foi possível concluir a operação.";if(/row-level security/i.test(m))return"Seu perfil precisa estar completo e ativo, ou você não tem permissão para esta ação.";if(/duplicate key/i.test(m))return"Este registro já existe.";if(/foreign key/i.test(m))return"Há um vínculo inválido com outro registro.";return m}
export async function uploadMedia(file,module){const {data:{user}}=await supabase.auth.getUser();if(!user)throw Error("Faça login novamente.");if(!file||file.size>5*1024*1024)throw Error("A imagem deve ter até 5 MB.");if(!["image/jpeg","image/png","image/webp"].includes(file.type))throw Error("Use JPG, PNG ou WEBP.");const safe=file.name.normalize("NFKD").replace(/[^a-zA-Z0-9._-]/g,"_");const path=`${user.id}/${module}/${Date.now()}_${safe}`;const {error}=await supabase.storage.from(BUCKET).upload(path,file,{contentType:file.type,upsert:false});if(error)throw error;return {path}}
export async function deleteMedia(path){if(!path)return;const {error}=await supabase.storage.from(BUCKET).remove([path]);if(error)throw error}
export async function signedMediaUrl(path){if(!path)return"";const {data,error}=await supabase.storage.from(BUCKET).createSignedUrl(path,3600);if(error)throw error;if(!data?.signedUrl)throw Error("Não foi possível gerar um link seguro para a imagem.");return data.signedUrl}
