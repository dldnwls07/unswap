@AGENTS.md

# Claude Code only

Everything above applies to every agent. This part covers tools only Claude Code has.

- **Review**: use the advisor and `/code-review` for Working Rule 4.
- **Advisor**: when Paseo Advisor (`/paseo-advisor`, `[Advisor]`) is available, use Advisor (Claude) unless the user names another. Call Advisor Fallback (GPT) once, with the same request, only when Claude is unavailable, over its limit or returns a service error, and tell the user you switched. Do not switch after a refusal, a cancellation or while a permission is pending. Without Paseo, use `/code-review` and say so.
- **graphify (required)**: use the global `graphify` CLI: `graphify query "<question>"` before broad code searches; the `post-merge` hook runs `graphify update .` when the root checkout pulls `main` (Working Rule 9), so run it by hand only if the hook reports a failure. Use only these local commands: no LLM extraction or labeling, uploads or global hooks.
- **Design skills (optional)**: the app follows `docs/design-system.md` and Apple HIG, which win over any skill. `swiftui-pro` fits SwiftUI reviews, `impeccable` UI critique, `unslop` AI-looking UI; `hallmark` only for new web pages.
- **Security (optional)**: `cloudflare/security-audit-skill` when it is installed, for changes to termination, deletion or release.
- **Context Mode**: keep it on. Use Code Mode (`ctx_execute`) when a step counts, filters or searches large output, and print only the answer.
