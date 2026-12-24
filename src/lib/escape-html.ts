// Serialização de texto em HTML não escapa aspas (só é exigido em valor de
// atributo) — como este helper também é usado dentro de atributos (href,
// value, data-*), aspas precisam de escape manual além do textContent/innerHTML.
export function escapeHtml(value: string): string {
  const div = document.createElement('div');
  div.textContent = value;
  return div.innerHTML.replaceAll('"', '&quot;').replaceAll("'", '&#39;');
}
