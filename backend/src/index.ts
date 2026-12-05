// wait. backend. Empty for M0: just proves the Worker deploys.
// Sync, AI calls, the scheduler and push arrive in M3+ (see docs/ROADMAP.md).

export default {
  async fetch(request: Request): Promise<Response> {
    const url = new URL(request.url);

    if (url.pathname === "/health") {
      return Response.json({ app: "wait.", ok: true });
    }

    return new Response("Not found", { status: 404 });
  },
} satisfies ExportedHandler;
