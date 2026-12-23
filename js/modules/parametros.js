import { confirmAction } from "./confirm.js";
import { supabase } from "../supabaseClient.js";
import { run, toast } from "../app.js";
import { aquariumOptions, esc, fetchWaterParameters, formModal, localDate } from "./shared.js";

let chartRequest;
function loadChart() {
  if (!chartRequest) {
    chartRequest = new Promise((resolve, reject) => {
      const script = document.createElement("script");
      script.src = window.Capacitor?.isNativePlatform?.() ? "./chart.js" : "https://cdn.jsdelivr.net/npm/chart.js";
      script.onload = () => window.Chart ? resolve() : reject();
      script.onerror = reject;
      document.head.append(script);
    }).catch(error => {
      chartRequest = null;
      throw error;
    });
  }
  return chartRequest;
}

export async function renderParametros(initialAquariumId = "") {
  const root = document.querySelector("#view");
  root.innerHTML = `<div class="pagehead">
      <div><div class="eyebrow">QUALIDADE DA ÁGUA</div><h1>Parâmetros</h1>
      <p class="muted">Registre medições, acompanhe tendências e compare com suas faixas ideais.</p></div>
      <button class="btn primary" id="measurement-add"><i class="fa-solid fa-plus"></i> Nova medição</button>
    </div>
    <div class="toolbar chart-filters">
      <label class="field inline-field">Aquário<select class="search" id="parameter-aquarium"></select></label>
      <label class="field inline-field">Parâmetro<select class="search" id="chart-parameter"></select></label>
      <label class="field inline-field">Período<select class="search" id="chart-period">
        <option value="10">Últimas 10 medições</option><option value="30">Últimos 30 dias</option>
        <option value="90">Últimos 90 dias</option><option value="all">Tudo</option>
        <option value="custom">Personalizado</option></select></label>
      <label class="field inline-field" id="start-field" hidden>Data de início<input type="date" id="chart-start"></label>
      <label class="field inline-field" id="end-field" hidden>Data de fim<input type="date" id="chart-end"></label>
    </div>
    <p class="period-error" id="period-error" role="status" hidden></p>
    <section class="card chart-card"><canvas id="parameter-chart" aria-label="Gráfico de evolução do parâmetro" role="img"></canvas>
      <p id="chart-empty" class="empty" hidden>Nenhuma medição disponível para este filtro.</p></section>
    <section class="card tablewrap"><table><thead><tr id="measurement-head"></tr></thead>
      <tbody id="measurement-rows"><tr><td colspan="8" class="empty">Selecione um aquário.</td></tr></tbody></table></section>`;

  const aquariumSelect = root.querySelector("#parameter-aquarium");
  const parameterSelect = root.querySelector("#chart-parameter");
  const [aquariums, initialMeasurements, catalog] = await Promise.all([
    aquariumOptions("created_at"),
    supabase.from("parametros_agua").select("*").order("data_hora", { ascending: false }),
    fetchWaterParameters()
  ]);
  if (initialMeasurements.error) throw initialMeasurements.error;
  const aquariumById = new Map(aquariums.map(aquarium => [aquarium.id, aquarium]));
  aquariumSelect.innerHTML = `<option value="">Selecione um aquário</option>${aquariums.map(aquarium =>
    `<option value="${esc(aquarium.id)}">${esc(aquarium.nome)}</option>`).join("")}`;
  aquariumSelect.value = initialAquariumId && aquariumById.has(initialAquariumId) ? initialAquariumId : aquariums[0]?.id || "";
  let measurements = initialMeasurements.data || [];
  let ranges = [];
  let activeChart;
  let waitingForChart = false;

  const selectedAquarium = () => aquariumById.get(aquariumSelect.value);

  const availableParameters = () => catalog
    .filter(parameter => !parameter.legado ||
      measurements.some(row => row.aquario_id === aquariumSelect.value && row[parameter.chave] != null) ||
      ranges.some(range => range.parametro_chave === parameter.chave))
    .map(parameter => [parameter.chave, parameter.nome]);

  const periodRows = rows => {
    const period = root.querySelector("#chart-period").value;
    const error = root.querySelector("#period-error");
    error.hidden = true;
    if (period === "custom") {
      const start = root.querySelector("#chart-start").value;
      const end = root.querySelector("#chart-end").value;
      if (!start || !end) {
        error.textContent = "Informe as datas de início e fim.";
      } else {
        const days = (Date.parse(`${end}T00:00:00Z`) - Date.parse(`${start}T00:00:00Z`)) / 86400000;
        if (!Number.isFinite(days) || days < 0 || days > 366) {
          error.textContent = "A data final deve ser posterior ou igual à inicial, com intervalo máximo de 366 dias.";
        } else {
          return rows.filter(row => {
            const date = localDate(new Date(row.data_hora));
            return date >= start && date <= end;
          });
        }
      }
      error.hidden = false;
      return [];
    }
    if (period === "10") return rows.slice(0, 10);
    if (period === "all") return rows;
    const cutoff = new Date();
    cutoff.setDate(cutoff.getDate() - Number(period));
    return rows.filter(row => new Date(row.data_hora) >= cutoff);
  };

  const drawChart = () => {
    const light = document.documentElement?.dataset.theme === "light";
    if (activeChart) activeChart.destroy();
    const aquarium = selectedAquarium();
    const key = parameterSelect.value;
    let data = measurements.filter(row => row.aquario_id === aquarium?.id && row[key] !== null && row[key] !== undefined);
    data = periodRows(data).reverse();

    const canvas = root.querySelector("#parameter-chart");
    const empty = root.querySelector("#chart-empty");
    canvas.hidden = data.length === 0;
    empty.hidden = data.length > 0;
    if (!data.length) {
      empty.textContent = "Nenhuma medição disponível para este filtro.";
      return;
    }
    if (!window.Chart) {
      canvas.hidden = true;
      empty.hidden = false;
      empty.textContent = "Carregando gráfico...";
      if (waitingForChart) return;
      waitingForChart = true;
      loadChart().then(() => {
        waitingForChart = false;
        if (canvas.isConnected) drawChart();
      }, () => {
        waitingForChart = false;
        if (canvas.isConnected && empty.textContent === "Carregando gráfico...") {
          empty.textContent = "O gráfico não carregou. Verifique a conexão e altere o filtro para tentar novamente.";
        }
      });
      return;
    }

    const range = ranges.find(item => item.parametro_chave === key && item.ativo);
    const labels = data.map(row => new Date(row.data_hora).toLocaleDateString("pt-BR"));
    const datasets = [{
      label: availableParameters().find(([value]) => value === key)?.[1] || key,
      data: data.map(row => Number(row[key])),
      borderColor: light ? "#145ec5" : "#22d3ee",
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
          x: { ticks: { color: light ? "#526072" : "#91a6b7" }, grid: { color: light ? "#dde3eb" : "#263c4d" } },
          y: { ticks: { color: light ? "#526072" : "#91a6b7" }, grid: { color: light ? "#dde3eb" : "#263c4d" } }
        },
        plugins: {
          legend: { labels: { color: light ? "#202733" : "#e8f2f8" } }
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
    const rows = periodRows(measurements.filter(row => row.aquario_id === aquariumId));
    const body = root.querySelector("#measurement-rows");
    const keys = availableParameters().map(([key]) => key);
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
    const options = availableParameters();
    parameterSelect.innerHTML = options.map(([value, label]) => `<option value="${esc(value)}">${esc(label)}</option>`).join("");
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
    const previousParameter = parameterSelect.value;
    updateParameterOptions();
    if (availableParameters().some(([key]) => key === previousParameter)) parameterSelect.value = previousParameter;
    drawRows();
    drawChart();
  };

  const openForm = async existing => {
    const visibleFields = catalog.filter(parameter => !parameter.legado || existing?.[parameter.chave] != null)
      .map(parameter => [parameter.chave, parameter.nome]);
    const record = existing ? {
      ...existing,
      data_hora: new Date(new Date(existing.data_hora).getTime() - new Date(existing.data_hora).getTimezoneOffset() * 60000).toISOString().slice(0, 16)
    } : {
      data_hora: `${localDate()}T${new Date().toTimeString().slice(0, 5)}`
    };
    const fields = [
      { name: "aquario_id", label: "Aquário", type: "select", required: true,
        placeholder: "Selecione um aquário", options: aquariums.map(aquarium => ({ value: aquarium.id, label: aquarium.nome })) },
      { name: "data_hora", label: "Data e hora", type: "datetime-local", required: true },
      ...visibleFields.map(([name, label]) => ({ name, label, type: "number", step: "0.001" })),
      { name: "observacoes", label: "Observações", type: "textarea", rows: 3, fullWidth: true }
    ];
    await formModal({
      title: existing ? "Editar medição" : "Nova medição",
      fields,
      record,
      onSave: async (values, _record, modalRoot) => {
        const allKeys = visibleFields.map(([key]) => key);
        if (!aquariumById.has(values.aquario_id)) throw new Error("Selecione um aquário da lista.");
        if (!allKeys.some(key => values[key] !== null && values[key] !== undefined && values[key] !== "")) {
          throw new Error("Informe ao menos um parâmetro para salvar a medição.");
        }
        const numeric = Object.fromEntries(allKeys.filter(key => key in values).map(key => [key, values[key]]));
        const payload = {
          ...numeric,
          aquario_id: values.aquario_id,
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
    if (!await confirmAction("Excluir esta medição?")) return;
    await run(async () => {
      const { error } = await supabase.from("parametros_agua").delete().eq("id", row.id);
      if (error) throw error;
      toast("Medição excluída.");
      await reload();
    });
  };

  root.querySelector("#measurement-add").onclick = () => run(() => openForm());
  aquariumSelect.onchange = () => {
    updateParameterOptions();
    run(reload);
  };
  parameterSelect.onchange = drawChart;
  const updatePeriod = () => {
    const custom = root.querySelector("#chart-period").value === "custom";
    root.querySelector("#start-field").hidden = !custom;
    root.querySelector("#end-field").hidden = !custom;
    drawRows();
    drawChart();
  };
  root.querySelector("#chart-period").onchange = () => {
    if (root.querySelector("#chart-period").value === "custom") {
      const end = new Date();
      root.querySelector("#chart-end").value = localDate(end);
      end.setDate(end.getDate() - 30);
      root.querySelector("#chart-start").value = localDate(end);
    }
    updatePeriod();
  };
  root.querySelector("#chart-start").onchange = updatePeriod;
  root.querySelector("#chart-end").onchange = updatePeriod;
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
