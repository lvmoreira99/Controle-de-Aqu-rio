export const tables = new Map([
  ...["profiles", "aquarios", "aquario_galeria", "fauna", "fauna_movimentacoes_log",
    "fauna_grupos", "fauna_entradas", "fauna_movimentos", "itens", "faixas_ideais_parametros",
    "parametros_agua", "rotinas", "rotinas_historico_execucoes", "custos_manutencao",
    "notificacoes"].map(name => [name, ["id"]]),
  ["user_settings", ["user_id"]],
  ["fauna_saldos", ["grupo_id", "aquario_id"]],
  ["itens_energia_aquarios", ["item_id", "posicao"]]
]);

export async function collectPages(keys, total, read) {
  const rows = [];
  const seen = new Set();
  while (rows.length < total) {
    const page = await read(rows.length, Math.min(500, total - rows.length));
    if (!page.length || rows.length + page.length > total) throw Error("Contagem inválida");
    for (const row of page) {
      const id = JSON.stringify(keys.map(key => row[key]));
      if (seen.has(id)) throw Error("Registro duplicado");
      seen.add(id);
      rows.push(row);
    }
  }
  return rows;
}
