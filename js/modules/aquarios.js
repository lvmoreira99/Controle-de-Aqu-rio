import { crudPage } from "./shared.js";

export function renderAquarios() {
  return crudPage({
    title: "Seus aquários",
    subtitle: "Dimensões, litragem, tipo de água e filtragem de cada tanque.",
    table: "aquarios",
    normalizeRecord: record => ({
      ...record,
      // Registros antigos salobros também são apresentados na opção Salgado.
      categoria_agua: record.categoria_agua === "doce" ? "doce" : "marinho"
    }),
    beforeSave: data => {
      // Mantém compatibilidade com os valores aceitos pelo schema atual.
      data.tipo = data.categoria_agua === "doce" ? "doce_comunitario" : "marinho_fish_only";
      return data;
    },
    fields: [
      { name: "nome", label: "Nome do aquário", required: true },
      { name: "categoria_agua", label: "Tipo de água", type: "select", required: true, value: "doce", options: [
        { value: "doce", label: "Doce" },
        { value: "marinho", label: "Salgado" }
      ] },
      ...["comprimento_cm", "largura_cm", "altura_cm"].map(name => ({ name, label: name.replace("_cm", " (cm)"), type: "number", step: "0.01", min: 0.01, required: true })),
      { name: "tipo_filtragem", label: "Tipo de filtragem", required: true },
      { name: "descricao_filtragem", label: "Detalhes da filtragem" },
      { name: "data_montagem", label: "Data da montagem", type: "date" },
      { name: "status", label: "Status", type: "select", value: "ativo", options: [
        { value: "ativo", label: "Ativo" },
        { value: "em_ciclagem", label: "Em ciclagem" },
        { value: "desativado", label: "Desativado" }
      ] },
      { name: "observacoes", label: "Observações" }
    ],
    columns: [
      { key: "nome", label: "Aquário" },
      { key: "categoria_agua", label: "Água", format: value => value === "doce" ? "Doce" : "Salgado" },
      { key: "litragem_bruta", label: "Litros", format: value => `${value} L` },
      { key: "status", label: "Status", format: value => ({ ativo: "Ativo", em_ciclagem: "Em ciclagem", desativado: "Desativado" }[value] || value) }
    ]
  });
}
