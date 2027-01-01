/** Erro com resposta pronta: `message` aparece para a pessoa no painel. */
export class HttpError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

export function json(status, body) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' },
  });
}

/** Lê o corpo JSON, roda a função e traduz qualquer erro em resposta. */
export function jsonHandler(run) {
  return async (request) => {
    try {
      let body;
      try {
        body = await request.json();
      } catch {
        body = null;
      }
      if (body === null || typeof body !== 'object') throw new HttpError(400, 'Pedido inválido.');
      return json(200, await run(request, body));
    } catch (error) {
      if (error instanceof HttpError) return json(error.status, { error: error.message });
      // Só a mensagem: o objeto inteiro pode trazer dados de pessoas ou chaves.
      console.error('[api]', error?.message);
      return json(500, { error: 'Algo deu errado no servidor. Tente de novo em instantes.' });
    }
  };
}
