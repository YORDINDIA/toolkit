# Agent notes

## Deploy

The site runs on Cloudflare Workers with static assets. Wrangler reads `wrangler.jsonc`. The assets come from `dist/`, which `npm run build` creates.

Set these variables in the local `.env` file. The file is git-ignored. Never print or commit the values.

- `CLOUDFLARE_API_TOKEN`: API token that can deploy Workers.
- `CLOUDFLARE_ACCOUNT_ID`: Cloudflare account ID.

Deploy a clean build of the committed tree:

```sh
npm run build
set -a && . ./.env && set +a
npx --yes wrangler@4.171.0 deploy
```

Do not push to `main` without approval.
