# space-architect-server

A Ruby/Hanami application for exploring and sharing AI chat transcripts. Upload
a Claude conversation export, browse it with rich markdown and code rendering,
annotate individual turns, and share a read-only link with others.

## Setup

```sh
bundle install
npm install
```

Credentials are managed via Hanami's encrypted credentials store:

```sh
bin/credentials edit   # opens $EDITOR; set github_oauth_id/secret and db url
```

## Run

```sh
bin/dev   # starts web server (:3000), Vite (:3036), and the import worker
```

## Test

```sh
bundle exec rake test  # Ruby suite
npm test               # Vitest (TypeScript/component tests)
npm run check          # TypeScript type check
```
