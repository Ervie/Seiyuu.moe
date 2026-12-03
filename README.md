# Seiyuu.moe

> A webpage searching for collaborate works between seiyuu.

## Link

Current version can be found under this [link](https://seiyuu.moe).

## Developer Docs

Repository guidance starts in [AGENTS.md](AGENTS.md). Durable project docs live under [docs/](docs/index.md).

## Build Setup

### App

``` bash
# install dependencies
npm install

# serve with hot reload at localhost:3000
npm run dev

# build for production with minification
npm run generate

# build and start with SSR at port 3000
npm run build
npm run start
```

Require npm, vue and nuxt installed.

The API and site URLs are inlined at build time from the `API_URL` and `BASE_URL` environment variables (defaults point to localhost, see `App/nuxt.config.js`).

### API

``` bash

# install dependencies
dotnet restore

# build project in Release configuration
dotnet build --configuration Release

# start project at port 5000
dotnet SeiyuuMoe.API.dll
```

Require .Net 10.0 installed.

## Deployment

Both apps are deployed to the on-premise Ubuntu server over SSH by a single script. Each script reads its settings from a git-ignored `.env` next to it (copy `.env.template`) and always prompts for the password; nothing secret is stored.

``` bash
# API: publishes, syncs and restarts the seiyuu-moe-api service
API/Deploy/deploy-api.sh

# App: syncs sources, builds on the server, restarts seiyuu-moe-app, checks the site responds
App/Deploy/deploy-app.sh
App/Deploy/deploy-app.sh --check    # log in and run pre-flight checks only
App/Deploy/deploy-app.sh --install  # also run `npm ci` on the server
```

The app deploy keeps the previous `.nuxt` build and restores it if the build or the health check fails. One-time server setup (systemd unit `App/Deploy/seiyuu-moe-app.service`, file ownership) is described in `docs/ARCHITECTURE.md`.

## Features

* Searching collaboration works between seiyuu (up to 6 at once).
    * Mode for grouping by series.
    * Three separate display modes.
    * Main roles only filter.
    * Timeline view.
    * Precached list for fast searching most popular seiyuu.
    * Details cards for extra information.
* Searching common seiyuu between anime (up to 6 titles at once).
    * Three separate display modes.
    * Details cards for extra information.
* Season summary
    * Showing seiyuu with most roles in season.
    * Pagination support.
    * Filtering by main roles and TV series only.

## Changelog

### Version 2.4 - 30 August 2026

* Migrated MAL data provider from JikanDotNet to [Tenrai.Net](https://www.nuget.org/packages/Tenrai.Net) 3.1.0 (Jikan successor, same schema).

### Version 2.3 - 23 August 2020

* Fix season displaying in anime card
* Rework mobile comparison tables and timeline to include images

**[Read More](https://github.com/Ervie/Seiyuu.moe/blob/master/Changelog.md)**

### Roadmap

Currently - rewriting backend to more DDD approach and adding unit tests

Most planned features can be found in [Projects](https://github.com/Ervie/Seiyuu.moe/projects) page.
  
## Special mentions

Project uses [Tenrai](https://tenrai.org), an unofficial MyAnimeList REST API. API documentation can be found at [api.tenrai.org/documentation](https://api.tenrai.org/documentation). Data provided by [MyAnimeList](https://myanimelist.net).
<div>Website icon made by <a href="https://www.flaticon.com/authors/icon-monk" title="Icon Monk">Icon Monk</a> from <a href="https://www.flaticon.com/" title="Flaticon">www.flaticon.com</a> is licensed by <a href="http://creativecommons.org/licenses/by/3.0/" title="Creative Commons BY 3.0" target="_blank">CC 3.0 BY.</a></div>