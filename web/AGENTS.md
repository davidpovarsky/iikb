# web

| Surface | Edit | Verify from the repo root |
| --- | --- | --- |
| iikb.vercel.app | Next.js under `site/` | `bun run site` locally, `bun run check` for TypeScript, `scripts/site` to export into `web/dist/` |
| WebAssembly demo | `Sources/KeyboardWeb` forwards to Swift’s `TypingEngine`. Page code lives in `demo/`. | `scripts/web` compiles to `web/.build/demo/` with the Swift Wasm SDK and wasm-opt. No deployed page loads it. |

## Site

- The folding phone in `site/components/site/fold.tsx` mounts `site/lib/keyboard.js`. That file owns both interactive typing and scripted playback. Changes to KeyboardCore don’t reach the hero.
- Keep `site/lib/themes.js` in sync with `KeyboardCore/Keys/Themes.swift`. The header follows the visible phone or the theme picker through `site/lib/bus.ts`.
- Use shadcn/ui controls and tokens from `site/app/globals.css`. Edges use a solid 1px border with the border token.
- `site/lib/data.ts` reads facts and the Git changelog at build time. See [the screenshot guide](site/public/shots/README.md) for images.

Production deployment is manual from `web/dist/` to the Vercel project `iikb`. A push alone leaves the live site unchanged. `redirect/` serves the old address.
