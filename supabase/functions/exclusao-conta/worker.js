const BUCKET = "aquamanager-media";

async function rpc(client, name, args) {
  const { data, error } = await client.rpc(name, args);
  if (error) throw new Error(`Falha na etapa ${name}.`);
  return data;
}

export async function processarExclusao(client, userId = null, maxBatches = 10) {
  const trabalho = await rpc(client, "ec_obter_trabalho", { p_user_id: userId });
  if (!trabalho) return "pendente";
  const { user_id: id, lease } = trabalho;
  if (typeof id !== "string" || typeof lease !== "string" || (userId && id !== userId)) {
    throw new Error("Reserva de exclusão inválida.");
  }
  const args = { p_user_id: id, p_lease: lease };
  try {
    for (let batch = 0; batch < maxBatches; batch += 1) {
      const arquivos = await rpc(client, "ec_listar_arquivos", args);
      if (!Array.isArray(arquivos)) throw new Error("Inventário de arquivos inválido.");
      if (arquivos.length === 0) {
        await rpc(client, "ec_finalizar", args);
        return "concluida";
      }
      const paths = arquivos.map(item => item.nome);
      if (paths.some(path => typeof path !== "string" || !path.startsWith(`${id}/`))) {
        throw new Error("Caminho de arquivo inconsistente.");
      }
      const { error } = await client.storage.from(BUCKET).remove(paths);
      if (error) throw new Error("Falha na remoção dos arquivos.");
    }
    await rpc(client, "ec_falhar", args);
    return "pendente";
  } catch (error) {
    try {
      await rpc(client, "ec_falhar", args);
    } catch {
      console.error("Não foi possível liberar a reserva de exclusão.");
    }
    throw error;
  }
}

export async function processarEmail(client, resendKey, remetente, enviar = fetch) {
  const pedido = await rpc(client, "ec_obter_email");
  if (!pedido || pedido.tipo === "ignorado") return;
  const concluida = pedido.tipo === "conclusao";
  if ((!concluida && (pedido.tipo !== "enviar" || !pedido.token)) || !pedido.id || !pedido.lease || !pedido.email) {
    throw new Error("Reserva de envio inválida.");
  }
  const args = { p_id: pedido.id, p_lease: pedido.lease };
  try {
    const link = concluida ? null : `https://aquario.pettricor.com.br/excluir-conta#token=${encodeURIComponent(pedido.token)}`;
    const response = await enviar("https://api.resend.com/emails", {
      method: "POST",
      headers: {
        authorization: `Bearer ${resendKey}`,
        "content-type": "application/json",
        "idempotency-key": `exclusao-conta/${pedido.id}`
      },
      body: JSON.stringify({
        from: remetente,
        to: [pedido.email],
        subject: concluida ? "Sua conta foi excluída – Controle de Aquário" : "Confirmação de exclusão da conta - Controle de Aquário",
        text: concluida
          ? "Olá!\n\nConfirmamos que sua conta do Controle de Aquário e os dados associados a ela foram excluídos definitivamente.\n\nEssa operação é irreversível e nenhuma outra ação é necessária.\n\nAgradecemos por ter utilizado o Controle de Aquário. Esperamos encontrar você novamente no futuro!\n\nAtenciosamente,\nEquipe Controle de Aquário."
          : `Olá!\n\nLamentamos que você tenha decidido encerrar sua conta no Controle de Aquário.\n\nPara confirmar a exclusão definitiva da sua conta e dos dados associados, acesse:\n${link}\n\nSe você não solicitou essa exclusão, ignore este e-mail. Nenhuma alteração será realizada sem confirmação.\n\nAtenciosamente,\nEquipe Controle de Aquário.`
      }),
      signal: AbortSignal.timeout(10000)
    });
    if (!response.ok) throw new Error("Falha no envio de confirmação.");
    await rpc(client, "ec_resultado_email", { ...args, p_sucesso: true });
  } catch (error) {
    try {
      await rpc(client, "ec_resultado_email", { ...args, p_sucesso: false });
    } catch {
      console.error("Não foi possível liberar a reserva de envio.");
    }
    throw error;
  }
}
