const pkg = require('./package')

const nodeExternals = require('webpack-node-externals')

module.exports = {
  mode: 'universal',

  /*
  ** Headers of the page
  */
  head: {
    title: 'Seiyuu.Moe - Find Japanese voice actors joint works',
    meta: [
      { charset: 'utf-8' },
      { name: 'viewport', content: 'width=device-width, initial-scale=1' },
      { hid: 'description', name: 'description', content: 'Did you ever wonder if those two seiyū worked together? This website allows you to select them from the list and find common works between Japanese voice actors' },
      { name:"keywords", content:"Seiyuu, joint works, list, comparison, 2018, find, compare, find, voice actor, anime, connection, 2019, casting, common, database, works, 2020, 2021"},
      { name:"author", content:"Bartłomiej Buchała"},
      { name:"theme-color", content:"#26A69A"},
      { property:"og:image", content:"https://image.flaticon.com/icons/svg/186/186067.svg"},
      { property:"og:site_name", content:"Seiyuu.Moe"},
      { property:"og:type", content:"list.table"},
      { property:"og:url", content:"https://seiyuu.moe"},
    ],
    link: [
      { rel: 'icon', type: 'image/x-icon', href: '/mic.ico' },
      { rel: 'manifest', href: '/manifest/manifest.json' },
      { rel: 'stylesheet', href: 'https://fonts.googleapis.com/css?family=Roboto:300,400,500,700|Material+Icons' },
      { rel: 'stylesheet', href: 'https://fonts.googleapis.com/css?family=Lato|Merienda' }
    ],
  },

  // Inlined at build time. Production values are supplied by Deploy/deploy-app.sh
  // through the BASE_URL / API_URL environment variables.
  env: {
    baseUrl: process.env.BASE_URL || "http://localhost:3000",
    apiUrl: process.env.API_URL || "https://localhost:5001",
  },

  /*
  ** Customize the progress-bar color
  */
  loading: { color: '#E0F2F1' },

  /*
  ** Global CSS
  */
  css: [
    'vuetify/src/stylus/main.styl',
    '@fortawesome/fontawesome-svg-core/styles.css'
  ],

  /*
  ** Plugins to load before mounting the App
  */
  plugins: [
    '@/plugins/vuetify',
    '@/plugins/vuelidate',
    '@/plugins/mixinCommonMethods',
    '@/plugins/fontAwesome.js',
    '@/plugins/gtag'
  ],

  /*
  ** Nuxt.js modules
  */
  modules: [
    // Doc: https://github.com/nuxt-community/axios-module#usage
    '@nuxtjs/axios',
    'nuxt-clipboard2',
    '@nuxtjs/dotenv',
    '@nuxtjs/pwa'
  ],
  /*
  ** Axios module configuration
  */
  axios: {
    // See https://github.com/nuxt-community/axios-module#options
    retry: { retries: 1}
  },

  /*
  ** Build configuration
  */
  build: {
    /*
    ** You can extend webpack config here
    */
    extend(config, ctx) {
      // Run ESLint on save
      if (ctx.isDev && ctx.isClient) {
        config.module.rules.push({
          enforce: 'pre',
          test: /\.(js|vue)$/,
          loader: 'eslint-loader',
          exclude: /(node_modules)/
        })
      }
      if (ctx.isServer) {
        config.externals = [
          nodeExternals({
            allowlist: [/^vuetify/]
          })
        ]
      }
    }
  }
}
