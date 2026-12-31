// Собирает BreakLock в games/breaklock/public: один app.js, один app.css, только русский язык.
import * as esbuild from 'esbuild'
import * as sass from 'sass'
import YAML from 'yaml'
import fs from 'node:fs'
import path from 'node:path'

const strings = YAML.parse(fs.readFileSync('src/l10n/ru.yml', 'utf8'))
const localize = text => text.replace(/#@([a-z_0-9]+)/g, (token, key) => {
  if (strings[key] === undefined) throw new Error(`Нет перевода для ${token}`)
  return strings[key]
})

fs.rmSync('public', { recursive: true, force: true })
fs.mkdirSync('public')

const css = []
await esbuild.build({
  entryPoints: ['src/app.js'],
  outfile: 'public/app.js',
  bundle: true,
  minify: true,
  target: 'safari17',
  plugins: [{
    name: 'scss',
    setup (build) {
      build.onLoad({ filter: /\.scss$/ }, args => {
        css.push({ file: args.path, text: sass.compile(args.path, {
          style: 'compressed', silenceDeprecations: ['import', 'slash-div'] }).css })
        return { contents: '', loader: 'js' }
      })
      build.onLoad({ filter: /\.js$/ }, args => ({
        contents: localize(fs.readFileSync(args.path, 'utf8')), loader: 'js' }))
    }
  }]
})

// Порядок стилей не должен зависеть от параллельной загрузки: общие, компоненты, правки Portic.
const rank = file => file.endsWith(`src${path.sep}style.scss`) ? 0 : file.endsWith('portic.scss') ? 2 : 1
css.sort((a, b) => rank(a.file) - rank(b.file) || a.file.localeCompare(b.file))
fs.writeFileSync('public/app.css', css.map(c => c.text).join('\n'))
fs.writeFileSync('public/index.html', localize(fs.readFileSync('index.html', 'utf8')))
fs.copyFileSync('static/intro.svg', 'public/intro.svg')
fs.copyFileSync('LICENSE.txt', 'public/LICENSE.txt')
