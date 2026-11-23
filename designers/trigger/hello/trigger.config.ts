/**
 * Trigger.dev v4 project config.
 *
 * v4 accepts a bare object export: `defineConfig` is no longer exported by
 * trigger.dev@4.x, and importing it throws
 * "TypeError: (0 , _trigger.defineConfig) is not a function", which makes the
 * CLI reload the config forever. The v4 dev CLI also requires `maxDuration`
 * (at least 5 seconds). The CLI reloads this file on every command, so keep
 * it side-effect free and read the project ref from the environment.
 */
export default {
  // Project ref on the self-hosted farm (Project.externalRef).
  project: process.env.TRIGGER_PROJECT_REF ?? "rig-hello",
  runtime: "node",
  logLevel: "info",
  maxDuration: 300,
  // v4 needs the task search path declared: without it the dev CLI fails with
  // "No trigger files found" (Dirs config: empty).
  dirs: ["./src"],
};
