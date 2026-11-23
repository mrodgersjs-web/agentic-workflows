// trigger.dev@4.6.3's own entry point is the CLI binary (no exports), so the
// task API has to come from the SDK package: @trigger.dev/sdk/v3.
import { task } from "@trigger.dev/sdk/v3";

/**
 * Proof task: calls the RIG model router and returns the exact proof token.
 * The router URL and key come from the environment (no literals in the repo).
 */
export const helloAgent = task({
  id: "hello-agent",
  run: async () => {
    const base = process.env.RIG_HOST ?? "127.0.0.1";
    const url = `http://${base}:4000/v1/chat/completions`;
    const res = await fetch(url, {
      method: "POST",
      headers: {
        "content-type": "application/json",
        authorization: `Bearer ${process.env.ROUTER_KEY ?? ""}`,
      },
      body: JSON.stringify({
        model: "long-context-local",
        messages: [
          { role: "system", content: "Reply with exactly HELLO-AGENT-TRIGGER-OK" },
          { role: "user", content: "say hello" },
        ],
      }),
    });
    const body: any = await res.json();
    return {
      token: body?.choices?.[0]?.message?.content ?? null,
      status: res.status,
    };
  },
});
