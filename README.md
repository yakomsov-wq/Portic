# Portic

Лаунчер игр для iPhone и iPad. Игры скачиваются внутрь приложения и там же запускаются, даже без интернета. Ставится как IPA через Sideloadly или AltStore Classic. Нужна iOS 17 или новее, хватает бесплатного Apple ID.

<p>
  <img src="docs/screenshots/iphone-1.jpg" width="24%" alt="Мои игры на айфоне">
  <img src="docs/screenshots/iphone-2.jpg" width="24%" alt="Страница игры">
  <img src="docs/screenshots/iphone-3.jpg" width="24%" alt="Каталог">
  <img src="docs/screenshots/iphone-4.jpg" width="24%" alt="Игра 2048">
</p>
<p><img src="docs/screenshots/ipad-1.jpg" alt="Мои игры на айпаде"></p>

## Установка

**AltStore Classic.** Откройте [source.json](../../raw/main/source.json), скопируйте адрес страницы. В AltStore откройте «Sources», нажмите «+» и вставьте его. Файл появляется после первого релиза.

**Sideloadly.** Скачайте `Portic.ipa` из [последнего релиза](../../releases/latest), перетащите в Sideloadly, выберите устройство и нажмите «Start».

Обновляйте тем же способом и с тем же Apple ID, каким ставили. Тогда игры и сохранения останутся на месте.

## Игры в каталоге

| Игра | Автор | Лицензия | Управление |
| --- | --- | --- | --- |
| [2048](https://github.com/gabrielecirulli/2048) | Gabriele Cirulli | MIT | Одним пальцем, геймпад |
| [BreakLock](https://github.com/maxwellito/breaklock) | maxwellito | MIT | Одним пальцем |
| [Radius Raid](https://github.com/jackrugile/radius-raid-js13k) | Jack Rugile | MIT, звук jsfxr под Apache 2.0 | Двумя пальцами, геймпад |

Чужой графики и записанного звука в играх нет: всё рисуется и звучит кодом. Обложки сделаны для Portic. Текст лицензии лежит в архиве каждой игры.

## Как устроено

- `Core/` ядро без интерфейса: каталог, sha256, распаковка, установка, сохранения. Проверяется командой `swift test` и на Linux.
- `App/` приложение на SwiftUI. Движок игры скрыт за протоколом [`GameRunner`](App/Runner/GameRunner.swift), сейчас есть один: `HTML5Runner`.
- `games/` исходники игр, архивы и обложки. `catalog.json` собирает `scripts/pack_games.py`.
- `Tests/` тесты приложения и полный путь в симуляторе. Сервер для них: `scripts/test_server.py`.

Каждая игра работает в своём `WKWebView` с адресом `portic://<id>/`, поэтому не видит чужих данных. Если в каталоге не сказано, что игре нужен интернет, сеть для неё закрыта. `localStorage` копируется в файлы приложения и восстанавливается, если WebKit его потерял. IndexedDB хранит сам WebKit, отдельной копии у неё нет.

### Добавить игру

1. Положите её в `games/<id>/` вместе с `index.html` и `LICENSE.txt`.
2. Добавьте запись в `games/games.json` и обложки в `games/covers/`: `<id>.jpg` (3:4), `<id>-tall.jpg`, `<id>-wide.jpg`.
3. Запустите `python3 scripts/pack_games.py`.

BreakLock перед упаковкой собирается: `cd games/breaklock && npm ci && npm run build`.

### Собрать приложение

```
brew install xcodegen && xcodegen generate
```

Нужен Xcode с SDK iOS 26 или новее. На каждый push GitHub Actions прогоняет тесты и собирает `Portic.ipa`. Тег `v*` выпускает релиз и обновляет `source.json`.

## Лицензия

Код Portic под [MIT](LICENSE). У игр лицензии свои.
