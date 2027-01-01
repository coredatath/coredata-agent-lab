// Cambia el titulo y el icono de la pestaña del panel Breeze, sin tocar el servidor.
// Ruta del Worker: sos.coredata.pro/*
const MARCA = "CoreData RMM";
const ICONO = "https://raw.githubusercontent.com/coredatath/coredata-agent-lab/main/marca/favicon-180.png";

export default {
  async fetch(request) {
    const url = new URL(request.url);
    // El icono: se sirve el de CoreData en lugar del archivo de Breeze.
    if (url.pathname === "/favicon.svg" || url.pathname === "/favicon.ico") {
      const r = await fetch(ICONO, { cf: { cacheTtl: 86400, cacheEverything: true } });
      return new Response(r.body, { headers: { "content-type": "image/png", "cache-control": "public, max-age=86400" } });
    }
    const res = await fetch(request);
    // Solo paginas HTML; API, WebSocket, descargas y archivos pasan intactos.
    if (request.method !== "GET" || !(res.headers.get("content-type") || "").includes("text/html")) return res;
    return new HTMLRewriter()
      .on("title", { text(t) { if (t.text.includes("Breeze RMM")) t.replace(t.text.replace("Breeze RMM", MARCA)); } })
      .on('link[rel="icon"]', { element(e) { e.setAttribute("href", "/favicon.ico"); e.setAttribute("type", "image/png"); } })
      .transform(res);
  },
};
