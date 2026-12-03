import { supabase } from "../supabaseClient.js";
import { modal, run, toast } from "../app.js";
import { attachCatalogManager, brl, dateBR, esc, fetchCatalogOptions, formModal, localDate } from "./shared.js";

const statuses = [
  { value: "ativo", label: "Ativo" },
  { value: "reserva", label: "Reserva" },
  { value: "manutencao", label: "Em manutenção" },
  { value: "desativado", label: "Desativado" },
  { value: "descartado", label: "Descartado" }
];
const eventLabels = { manutencao: "Manutenção", reparo: "Reparo", calibracao: "Calibração" };

export async function openPatrimonio(item, aquariums) {
  const [unitsResult, locationsResult] = await Promise.all([
    supabase.from("itens_unidades").select("*").eq("item_id", item.id).order("created_at", { ascending: false }),
    supabase.from("itens_estoque_locais").select("id,nome").order("nome", { ascending: true })
  ]);
  if (unitsResult.error) throw unitsResult.error;
  if (locationsResult.error) throw locationsResult.error;
  const data = unitsResult.data;
  const units = data || [];
  const locations = locationsResult.data || [];
  let suppliers = await fetchCatalogOptions("fornecedores");
  const locationById = new Map(locations.map(location => [location.id, location.nome]));
  const aquariumById = new Map(aquariums.map(aquarium => [aquarium.id, aquarium.nome]));
  const container = modal(`Unidades — ${item.subcategoria_item}`, `<p class="muted">Cada unidade física é contabilizada no saldo do item. Cadastrar uma unidade converte uma unidade genérica existente, sem duplicar o total.</p>
    <button class="btn primary" type="button" id="unit-add">+ Nova unidade</button>
    <div class="tablewrap"><table><thead><tr><th>Identificação</th><th>Série</th><th>Local / aquário</th><th>Situação</th><th>Ações</th></tr></thead><tbody>
      ${units.map(unit => `<tr><td>${esc(unit.identificacao)}</td><td>${esc(unit.numero_serie || "—")}</td>
        <td>${esc([locationById.get(unit.local_id), aquariumById.get(unit.aquario_id)].filter(Boolean).join(" · ") || "—")}</td>
        <td>${esc(statuses.find(status => status.value === unit.status)?.label || unit.status)}</td>
        <td><div class="row-actions"><button class="btn" data-unit-edit="${esc(unit.id)}">Editar</button>
        <button class="btn" data-unit-events="${esc(unit.id)}">Manutenção e calibração</button></div></td></tr>`).join("")}
      ${units.length ? "" : `<tr><td colspan="5" class="empty">Nenhuma unidade cadastrada.</td></tr>`}
    </tbody></table></div>`);

  const refresh = async child => {
    child.remove();
    container.remove();
    await openPatrimonio(item, aquariums);
  };
  const edit = async existing => {
    await formModal({
      title: existing ? "Editar unidade" : "Nova unidade",
      record: {
        ...(existing || {}),
        fornecedor_id: existing?.fornecedor_id || suppliers.find(row =>
          row.nome.toLocaleLowerCase("pt-BR") === (existing?.fornecedor || "").toLocaleLowerCase("pt-BR"))?.id
      },
      fields: [
        { name: "identificacao", label: "Identificação patrimonial", required: true },
        { name: "numero_serie", label: "Número de série" },
        { name: "aquario_id", label: "Aquário (opcional)", type: "search-select", options: aquariums.map(aquarium => ({ value: aquarium.id, label: aquarium.nome })) },
        { name: "local_id", label: "Local de estoque", type: "select", required: true,
          options: locations.map(location => ({ value: location.id, label: location.nome })) },
        { name: "status", label: "Situação", type: "select", options: statuses, value: "ativo" },
        { name: "estado", label: "Estado de conservação" },
        { name: "data_compra", label: "Data de compra", type: "date" },
        { name: "valor_compra", label: "Valor de compra da unidade (R$)", type: "number", min: 0, step: "0.01",
          value: existing ? undefined : Number(item.custo_aquisicao || 0) },
        { name: "fornecedor_id", label: "Fornecedor", type: "select", placeholder: "Selecione...", options: suppliers.map(row => ({ value: row.id, label: row.nome })) },
        { name: "garantia_ate", label: "Garantia até", type: "date" },
        { name: "data_instalacao", label: "Data de instalação", type: "date" },
        { name: "ultima_manutencao", label: "Última manutenção", type: "date" },
        { name: "proxima_manutencao", label: "Próxima manutenção", type: "date" },
        { name: "instrumento", label: "É um instrumento de medição", type: "checkbox" },
        { name: "ultima_calibracao", label: "Última calibração", type: "date" },
        { name: "proxima_calibracao", label: "Próxima calibração", type: "date" },
        { name: "faixa_medicao", label: "Faixa de medição" },
        { name: "resolucao", label: "Resolução" },
        { name: "precisao", label: "Precisão" },
        { name: "bateria", label: "Bateria" },
        { name: "sensores", label: "Sensores" },
        { name: "observacoes", label: "Observações", type: "textarea", rows: 3, fullWidth: true }
      ],
      onOpen: modalRoot => {
        attachCatalogManager(modalRoot.querySelector('[name="fornecedor_id"]'), {
          table: "fornecedores", title: "Fornecedor", onChange: rows => { suppliers = rows; }
        });
        const instrument = modalRoot.querySelector('[name="instrumento"]');
        const toggle = () => {
          ["ultima_calibracao", "proxima_calibracao", "faixa_medicao", "resolucao", "precisao", "bateria", "sensores"]
            .forEach(name => { modalRoot.querySelector(`[name="${name}"]`).closest(".field").hidden = !instrument.checked; });
        };
        instrument.addEventListener("change", toggle);
        toggle();
      },
      onSave: async (values, record, modalRoot) => {
        values.identificacao = values.identificacao.trim();
        if (!values.identificacao) throw new Error("Informe a identificação da unidade.");
        values.valor_compra = values.valor_compra === null ? null : Number(values.valor_compra);
        values.fornecedor = suppliers.find(row => row.id === values.fornecedor_id)?.nome || null;
        values.fornecedor_id = values.fornecedor_id || null;
        const result = record.id
          ? await supabase.from("itens_unidades").update(values).eq("id", record.id)
          : await supabase.from("itens_unidades").insert({ ...values, item_id: item.id });
        if (result.error) throw result.error;
        toast("Unidade salva.");
        await refresh(modalRoot);
      }
    });
  };
  const events = async unit => {
    const result = await supabase.from("itens_unidades_eventos").select("*")
      .eq("unidade_id", unit.id).order("data_evento", { ascending: false });
    if (result.error) throw result.error;
    const rows = result.data || [];
    const eventsModal = modal(`Histórico — ${unit.identificacao}`, `<p class="muted">Última manutenção: ${dateBR(unit.ultima_manutencao)} · Próxima: ${dateBR(unit.proxima_manutencao)}</p>
      ${unit.instrumento ? `<p class="muted">Última calibração: ${dateBR(unit.ultima_calibracao)} · Próxima: ${dateBR(unit.proxima_calibracao)}</p>` : ""}
      <button class="btn primary" type="button" id="unit-event-add">+ Registrar evento</button>
      <div class="tablewrap"><table><thead><tr><th>Data</th><th>Tipo</th><th>Próxima</th><th>Custo</th><th>Observações</th></tr></thead><tbody>
      ${rows.map(row => `<tr><td>${dateBR(row.data_evento)}</td><td>${esc(eventLabels[row.tipo] || row.tipo)}</td>
        <td>${dateBR(row.proxima_data)}</td><td>${row.custo == null ? "—" : brl(row.custo)}</td><td>${esc(row.observacoes || "—")}</td></tr>`).join("")}
      ${rows.length ? "" : `<tr><td colspan="5" class="empty">Nenhum evento registrado.</td></tr>`}
      </tbody></table></div>`);
    eventsModal.querySelector("#unit-event-add").onclick = () => {
      void run(() => formModal({
        title: `Novo evento — ${unit.identificacao}`,
        fields: [
          { name: "tipo", label: "Tipo", type: "select", required: true, options: Object.entries(eventLabels).map(([value, label]) => ({ value, label })) },
          { name: "data_evento", label: "Data", type: "date", required: true, value: localDate() },
          { name: "proxima_data", label: "Próxima data", type: "date" },
          { name: "custo", label: "Custo (R$)", type: "number", min: 0, step: "0.01" },
          { name: "observacoes", label: "Observações", type: "textarea", rows: 3, fullWidth: true }
        ],
        onSave: async (values, _record, eventForm) => {
          const { error: rpcError } = await supabase.rpc("registrar_evento_unidade", {
            p_unidade_id: unit.id, p_tipo: values.tipo, p_data: values.data_evento,
            p_proxima: values.proxima_data, p_custo: values.custo === null ? null : Number(values.custo),
            p_observacoes: values.observacoes
          });
          if (rpcError) throw rpcError;
          eventForm.remove();
          eventsModal.remove();
          toast("Evento registrado.");
          container.remove();
          await openPatrimonio(item, aquariums);
        }
      })).catch(() => {});
    };
  };
  container.querySelector("#unit-add").onclick = () => { void run(() => edit(null)).catch(() => {}); };
  container.addEventListener("click", event => {
    const button = event.target.closest("[data-unit-edit],[data-unit-events]");
    if (!button) return;
    const unit = units.find(row => row.id === (button.dataset.unitEdit || button.dataset.unitEvents));
    if (button.dataset.unitEdit) void run(() => edit(unit)).catch(() => {});
    if (button.dataset.unitEvents) void run(() => events(unit)).catch(() => {});
  });
}
