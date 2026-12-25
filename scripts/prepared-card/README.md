# Prepared document tests

`prepared-card.browser.test.mjs` checks `RC.prepareDocument` in `dist/bundle.js`: cards that share one
document draw the same pixels as cards with a player each, and a pressed card gets its own player.
Run it with `PLAYWRIGHT_MODULE` set to Playwright's `index.mjs`:

```sh
node --test scripts/prepared-card/prepared-card.browser.test.mjs
```

`speaker.rc` (one photo) and `session.rc` (a LIVE badge) are in-app designs of
[Confetti](https://github.com/joreilly/Confetti) (Apache-2.0), from its published catalog.
