# agentic-workflows

The same hello-agent, built once per designer, run across six agentic workflow
tools: **n8n, Flowise, Dify, Trigger.dev, LangGraph (MIT core), CrewAI**. All
six are self-hosted on one machine (a Kiri VM, Docker context `kiri`), all six
call the same local model through a LiteLLM router, and every lane returned
its own proof token. Zero cloud API keys were involved in any of the runs.

Why a repo of hello-worlds matters: the point is not the agent, the point is
the comparison. Every designer is deployed from the compose files in its
directory, every run is witnessed by the checked-in JSON in `results/`, and
the whole estate is driven through one MCP server so an AI assistant operates
all six through one surface (`mcp/agentic_mcp.py`).

![farm](assets/farm-layout.svg)

## Verify the claim without deploying anything

This is the whole smoke:

```bash
grep -h "HELLO-AGENT" results/*.json   # six lanes, six tokens
```

`results/n8n-run.json` records the webhook kick and the execution status
instead of an echoed token (n8n's webhook returns "Workflow was started",
and the execution log holds the model output).

## The six lanes as they actually run

| Lane | Deployment | Port on `$RIG_HOST` | Proof |
|---|---|---|---|
| n8n 3.0.1 | compose project `ad-n8n` (Kiri VM) | 5680 | workflow `FpHT8xuML7zgGfdq` -> `HELLO-AGENT-N8N-OK` |
| Flowise 3.1.4 | compose project `ad-flowise` | 3112 | chatflow `883273a0-9cb7-4b7a-a021-d2f9bd521ba0` -> `HELLO-AGENT-FLOWISE-OK` |
| Dify | upstream compose, project `docker` (see limits) | 8088 | workflow `2b81f83d-da80-48a3-a786-64818638dafd` -> `HELLO-AGENT-DIFY-OK` |
| Trigger.dev 4.6.3 | compose project `ad-trigger` + a dev worker on the farm host | 8030 | task `hello-agent` -> `HELLO-AGENT-TRIGGER-OK` |
| LangGraph (MIT core) | compose project `ad-langgraph` | 2100 | `POST /run` -> `HELLO-AGENT-LANGGRAPH-OK` |
| CrewAI | compose project `ad-crewai` | 8321 | `POST /run` -> `HELLO-AGENT-CREWAI-OK` |

Every lane talks to the router at `http://$RIG_HOST:4000/v1` using the
`long-context-local` model alias.

### Ports and the publish rule

The VM cannot bind a tailnet IP on a port Tailscale Serve already proxies
(`2100`, `3112`, `8030`, `8321` fail with "port is already allocated (in use
by ssh)"). So those four publish on `127.0.0.1` and stay reachable through
Serve, while n8n's `5680` is not served and binds the tailnet IP directly.

`AD_PUBLISH_IP` in each stack's `.env` carries that decision:
`"${AD_PUBLISH_IP:-127.0.0.1}:${PORT}:${PORT}"`.

### Secrets

Resolved in one order everywhere: **environment variable -> secrets file ->
macOS keychain**. The file fallback is
`~/.config/agentic-designers/secrets.env` (`0600`), keyed by the same service
names the keychain uses, e.g. `com.rig.env.N8N_API_KEY`,
`com.rig.env.FLOWISE_API_KEY`, `com.rig.env.TRIGGER_API_KEY`. The keychain can
hold a stale value after a key rotation, which is why the file wins.

The router master key lives in `~/.rig/model-router/master.key`. Do not read
it from `config.yaml`: that field is an environment reference and yields a
bogus token.

### Trigger.dev v4 specifics

- The project ref is `Project.externalRef` (`rig-hello`), not the cuid.
- The dev environment's `RuntimeEnvironment.slug` must be `dev` (not
  `development`); the API authenticates the dev environment by slug.
- The task API lives in `@trigger.dev/sdk/v3`. The `trigger.dev` package's own
  entry point is the CLI binary and exports nothing.
- `trigger.config.ts` must be a bare object export (`defineConfig` is gone in
  v4) and must set `maxDuration` and `dirs`.
- A triggered task only runs while the dev worker is connected. On the farm
  it runs as a launchd agent (`dev.rig.agentic-trigger.dev`).

## Layout

| Directory | What it is |
|---|---|
| `designers/n8n/` | n8n 3.0.1 compose; the proof workflow id is in `results/` |
| `designers/flowise/` | Flowise 3.1.4 compose; the proof chatflow id is in `results/` |
| `designers/dify/` | placeholder: Dify is deployed from its own upstream compose on the farm |
| `designers/trigger/` | Trigger.dev v4.6.3 self-hosted compose (+ ClickHouse, Postgres, Redis, MinIO, Electric, registry) and `hello/`, the proof task source |
| `designers/langgraph/` | LangGraph MIT core server: the agent graph (`app/agent.py`) and its serve config |
| `designers/crewai/` | CrewAI FastAPI service: the crew (`app/crew.py`) and its server |
| `mcp/agentic_mcp.py` | one stdio MCP server, six designers, scoped secret reads |
| `scripts/` | env generation and deploy orchestration |
| `results/` | the run evidence, HTTP-level, per designer |

## Standing up your own

```bash
./scripts/deploy.sh            # compose up the designers (docker required)
./scripts/generate-env.sh      # build each stack's env file
```

`deploy.sh` rsyncs `designers/` to the farm host, generates the env files
there, and brings each stack up under its own compose project with the
`kiri` Docker context.

Point the LiteLLM router (or any OpenAI-compatible endpoint) at a model, set
`OPENAI_BASE_URL`, and the same hello-agent runs in each lane.

## Honest limits

- The six proof tokens were produced against one local model
  (`long-context-local` alias); quality of the replies reflects that model,
  not the designers.
- n8n, Flowise and Trigger store their definitions in their own databases;
  the directories here hold the deployment, and the proofs hold the flow
  identifiers. Full node-level exports per flow are in the works.
- Dify is not defined in this repo: it is deployed from its own upstream
  compose on the farm, so only its proofs are checked in.
- LangGraph Studio and LangSmith hosted need licenses; this farm runs the MIT
  core server only.

Part of the [mrodgersjs-web](https://github.com/mrodgersjs-web) FDE studio fleet — control planes, gates, fleets, proof. [rodgersintelligence.com](https://rodgersintelligence.com)
