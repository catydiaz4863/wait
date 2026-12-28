// A stand-in for the Workers runtime's "cloudflare:workers" module under vitest
// (see vitest.config.ts): just enough of DurableObject for src/replies.ts.
export class DurableObject<Env = unknown> {
  constructor(protected ctx: DurableObjectState, protected env: Env) {}
}
