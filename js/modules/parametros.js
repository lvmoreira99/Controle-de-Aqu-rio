import { supabase } from "../supabaseClient.js";
import { run, setAquariumContext, state, toast } from "../app.js";
import { aquariumOptions, esc, formModal, localDate } from "./shared.js";

const parameters = [
  ["temperatura", "Temperatura (°C)"],
  ["ph", "pH"],
  ["amonia", "Amônia"],
  ["nitrito", "Nitrito"],
  ["nitrato", "Nitrato"],
  ["gh", "GH"],
  ["kh", "KH"],
  ["fosfato", "Fosfato"],
  ["co2", "CO₂"]
];
const marineParameters = [
  ["salinidade", "Salinidade"],
  ["calcio", "Cálcio"],
  ["magnesio", "Magnésio"],
  ["reserva_alcalina", "Reserva alcalina"]
];

export async function renderParametros() {
  const root = document.querySelector("#view");
  root.innerHTML = `<div class="pagehead">
      <div><div class="eyebrow">QUALIDADE DA ÁGUA</div><h1>Parâmetros</h1>
      <p class="muted">Registre medições, acompanhe tendências e compare com suas faixas ideais.</p></div>
      <button class="btn primary" id="measurement-add"><i class="fa-solid fa-plus"></i> Nova medição</button>
    </div>
    <div class="toolbar">
      <label class="field inline-field">Aquário<select class="search" id="parameter-aquarium"></select></label>
      <label class="field inline-field">Parâmetro<select class="search" id="chart-parameter"></select></label>
      <label class="field inline-field">Período<select class="search" id="chart-period">
        <option value="10">Últimas 10 medições</option><option value="30">Últimos 30 dias</option>
        <option value="90">Últimos 90 dias</option><option value="all">Tudo</option></select></label>
    </div>
    <section class="card chart-card"><canvas id="parameter-chart" aria-label="Gráfico de evolução do parâmetro" role="img"></canvas>
      <p id="chart-empty" class="empty" hidden>Nenhuma medição disponível para este filtro.</p></section>
    <section class="card tablewrap"><table><thead><tr id="measurement-head"></tr></thead>
      <tbody id="measurement-rows"><tr><td colspan="8" class="empty">Selecione um aquário.</td></tr></tbody></table></section>`;

  const aquariumSelect = root.querySelector("#parameter-aquarium");
  const parameterSelect = root.querySelector("#chart-parameter");
  const [aquariums, initialMeasurements] = await Promise.all([
    aquariumOptions(),
    supabase.from("parametros_agua").select("*").order("data_hora", { ascending: false })
  ]);
  if (initialMeasurements.error) throw initialMeasurements.error;
  const aquariumById = new Map(aquariums.map(aquarium => [aquarium.id, aquarium]));
  aquariumSelect.innerHTML = `<option value="">Selecione um aquário</option>${aquariums.map(aquarium =>
    `<option value="${esc(aquarium.id)}">${esc(aquarium.nome)}</option>`).join("")}`;
  aquariumSelect.value = state.aquarioId && aquariumById.has(state.aquarioId) ? state.aquarioId : "";
  let measurements = initialMeasurements.data || [];
  let ranges = [];
  let activeChart;

  const availableParameters = aquarium => [
    ...parameters,
    ...(aquarium?.categoria_agua === "marinho" || aquarium?.categoria_agua === "salobro" ? marineParameters : [])
  ];

  const selectedAquarium = () => aquariumById.get(aquariumSelect.value);

  const drawChart = () => {
    if (activeChart) activeChart.destroy();
    const aquarium = selectedAquarium();
    const key = parameterSelect.value;
    const period = root.querySelector("#chart-period").value;
    let data = measurements.filter(row => row.aquario_id === aquarium?.id && row[key] !== null && row[key] !== undefined);
    if (period === "10") data = data.slice(0, 10).reverse();
    if (period !== "10" && period !== "all") {
      const cutoff = new Date();
      cutoff.setDate(cutoff.getDate() - Number(period));
      data = data.filter(row => new Date(row.data_hora) >= cutoff).reverse();
    }
    if (period === "all") data = data.reverse();

    const canvas = root.querySelector("#parameter-chart");
    const empty = root.querySelector("#chart-empty");
    canvas.hidden = data.length === 0;
    empty.hidden = data.length > 0;
    if (!data.length) return;
    if (!window.Chart) throw new Error("O gráfico não carregou. Verifique a conexão e tente novamente.");

    const range = ranges.find(item => item.parametro_chave === key && item.ativo);
    const labels = data.map(row => new Date(row.data_hora).toLocaleDateString("pt-BR"));
    const datasets = [{
      label: availableParameters(aquarium).find(([value]) => value === key)?.[1] || key,
      data: data.map(row => Number(row[key])),
      borderColor: "#22d3ee",
      backgroundColor: "#22d3ee22",
      fill: true,
      tension: 0.25
    }];
    if (range) {
      datasets.push({
        label: `Mínimo ideal (${range.valor_min})`,
        data: data.map(() => Number(range.valor_min)),
        borderColor: "#fbbf24",
        borderDash: [6, 5],
        pointRadius: 0,
        fill: false
      }, {
        label: `Máximo ideal (${range.valor_max})`,
        data: data.map(() => Number(range.valor_max)),
        borderColor: "#fb7185",
        borderDash: [6, 5],
        pointRadius: 0,
        fill: false
      });
    }
    activeChart = new window.Chart(canvas, {
      type: "line",
      data: { labels, datasets },
      options: {
        responsive: true,
        maintainAspectRatio: false,
        interaction: { intersect: false, mode: "index" },
        scales: {
          x: { ticks: { color: "#91a6b7" }, grid: { color: "#263c4d" } },
          y: { ticks: { color: "#91a6b7" }, grid: { color: "#263c4d" } }
        },
        plugins: {
          legend: { labels: { color: "#e8f2f8" } }
        }
      }
    });
  };

  const isOutsideRange = (row, key) => {
    const range = ranges.find(item => item.parametro_chave === key && item.ativo);
    if (!range || row[key] === null || row[key] === undefined) return false;
    const value = Number(row[key]);
    return value < Number(range.valor_min) || value > Number(range.valor_max);
  };

  const drawRows = () => {
    const aquariumId = aquariumSelect.value;
    const rows = measurements.filter(row => row.aquario_id === aquariumId);
    const body = root.querySelector("#measurement-rows");
    const keys = availableParameters(selectedAquarium()).map(([key]) => key);
    const columnCount = keys.length + 3;
    if (!aquariumId || !rows.length) {
      body.innerHTML = `<tr><td colspan="${columnCount}" class="empty">${aquariumId ? "Nenhuma medição registrada." : "Selecione um aquário."}</td></tr>`;
      return;
    }
    body.innerHTML = rows.map(row => `<tr>
      <td>${new Date(row.data_hora).toLocaleString("pt-BR")}</td>
      ${keys.map(key =>
        `<td class="${isOutsideRange(row, key) ? "out-of-range" : ""}">${row[key] ?? "—"}</td>`).join("")}
      <td>${esc(row.observacoes || "—")}</td>
      <td><div class="row-actions"><button class="btn" data-edit="${esc(row.id)}">Editar</button><button class="btn danger" data-delete="${esc(row.id)}">Excluir</button></div></td>
    </tr>`).join("");
  };

  const updateParameterOptions = () => {
    const options = availableParameters(selectedAquarium());
    parameterSelect.innerHTML = options.map(([value, label]) => `<option value="${value}">${label}</option>`).join("");
    root.querySelector("#measurement-head").innerHTML = `<th>Data</th>${options.map(([, label]) => `<th>${esc(label)}</th>`).join("")}<th>Observações</th><th>Ações</th>`;
  };

  const reload = async () => {
    if (!aquariumSelect.value) {
      ranges = [];
      drawRows();
      drawChart();
      return;
    }
    const [measurementResult, rangeResult] = await Promise.all([
      supabase.from("parametros_agua").select("*").order("data_hora", { ascending: false }),
      supabase.from("faixas_ideais_parametros").select("*").eq("aquario_id", aquariumSelect.value)
    ]);
    if (measurementResult.error) throw measurementResult.error;
    if (rangeResult.error) throw rangeResult.error;
    measurements = measurementResult.data || [];
    ranges = rangeResult.data || [];
    drawRows();
    drawChart();
  };

  const openForm = async existing => {
    const aquarium = selectedAquarium();
    if (!existing && !aquarium) return toast("Selecione um aquário antes de adicionar uma medição.");
    const currentAquarium = existing ? aquariumById.get(existing.aquario_id) : aquarium;
    const visibleFields = availableParameters(currentAquarium);
    const record = existing ? {
      ...existing,
      data_hora: new Date(new Date(existing.data_hora).getTime() - new Date(existing.data_hora).getTimezoneOffset() * 60000).toISOString().slice(0, 16)
    } : {
      data_hora: `${localDate()}T${new Date().toTimeString().slice(0, 5)}`
    };
    const fields = [
      { name: "data_hora", label: "Data e hora", type: "datetime-local", required: true },
      ...visibleFields.map(([name, label]) => ({ name, label, type: "number", step: "0.001" })),
      { name: "observacoes", label: "Observações", type: "textarea", rows: 3, fullWidth: true }
    ];
    await formModal({
      title: existing ? "Editar medição" : "Nova medição",
      fields,
      record,
      onSave: async (values, _record, modalRoot) => {
        const allKeys = [...parameters, ...marineParameters].map(([key]) => key);
        const numeric = Object.fromEntries(allKeys.filter(key => key in values).map(key => [key, values[key]]));
        const payload = {
          ...numeric,
          aquario_id: existing?.aquario_id || currentAquarium.id,
          data_hora: new Date(values.data_hora).toISOString(),
          observacoes: values.observacoes
        };
        const result = existing
          ? await supabase.from("parametros_agua").update(payload).eq("id", existing.id)
          : await supabase.from("parametros_agua").insert(payload);
        if (result.error) throw result.error;
        modalRoot.remove();
        toast("Medição salva.");
        await reload();
      }
    });
  };

  const deleteMeasurement = async row => {
    if (!confirm("Excluir esta medição?")) return;
    await run(async () => {
      const { error } = await supabase.from("parametros_agua").delete().eq("id", row.id);
      if (error) throw error;
      toast("Medição excluída.");
      await reload();
    });
  };

  root.querySelector("#measurement-add").onclick = () => run(() => openForm());
  aquariumSelect.onchange = () => {
    setAquariumContext(aquariumSelect.value);
    updateParameterOptions();
    run(reload);
  };
  parameterSelect.onchange = drawChart;
  root.querySelector("#chart-period").onchange = drawChart;
  root.querySelector("#measurement-rows").addEventListener("click", event => {
    const edit = event.target.closest("[data-edit]");
    const remove = event.target.closest("[data-delete]");
    const row = measurements.find(item => item.id === (edit?.dataset.edit || remove?.dataset.delete));
    if (edit) run(() => openForm(row));
    if (remove) run(() => deleteMeasurement(row));
  });

  if (!aquariums.length) {
    root.querySelector("#measurement-add").disabled = true;
    parameterSelect.innerHTML = "";
    return;
  }
  updateParameterOptions();
  if (aquariumSelect.value) {
    await reload();
  } else {
    drawRows();
    root.querySelector("#parameter-chart").hidden = true;
  }
}
