# Horizon PE

Экспериментальный лаунчер для iPhone на SwiftUI с [клиентом Horizon iOS](https://github.com/meehandaniel4/horizon-iOS/tree/69462f01ee04c2d1040eb553fdbfc70217f71ff3). Клиент написан на Rust и поддерживает форматы Minecraft: Java Edition 26.3. На iPhone не нужны JVM или JIT.

**Альфа · iOS 17+ · ARM64.** Это независимый проект, не связанный с Mojang или Microsoft. Игровые ресурсы не входят в приложение. Совместимый ZIP с ресурсами можно импортировать через лаунчер.

## Установка на iPhone

1. В Safari войди в GitHub и открой вкладку **Actions** этого репозитория. Выбери успешную сборку для iPhone и скачай архив из раздела **Artifacts**.
2. Распакуй ZIP в приложении «Файлы». Внутри нужен файл с расширением `.ipa`.
3. Если SideStore уже настроен, включи его VPN, открой **My Apps → +** и выбери распакованный `.ipa`. Для [первой настройки SideStore](https://docs.sidestore.io/) потребуется компьютер. Перед заменой установленной сборки сделай резервную копию миров.

<a id="resources"></a>

## Игровые ресурсы

1. Подготовь папку `resources` по [инструкции Horizon для iPhone](https://github.com/meehandaniel4/horizon-iOS/blob/69462f01ee04c2d1040eb553fdbfc70217f71ff3/packaging/ios/README.md#give-it-the-games-resources). Используй только ресурсы, на которые у тебя есть права. Если используешь GitHub для подготовки, работай в отдельном приватном репозитории. Не публикуй игровые файлы, аккаунты или пароли в этом репозитории.
2. Импортируй подготовленные ресурсы через лаунчер. Если твоя сборка предлагает выбрать папку, сначала распакуй ZIP в «Файлах» и выбери саму папку `resources`, а не её родительскую папку. В корне должны быть `horizon-resources.json`, `block-tags.json` и `items.json`.
3. Когда лаунчер распознает ресурсы, нажми **Играть**. Для проверки альфы используй новый мир: проверь управление, сохранение и повторный вход. Если игра не запускается, запиши точный текст ошибки и номер или ссылку на сборку.

## Сборка из исходников

На Mac понадобятся Xcode и rustup. Выполняй команды из чистой копии этого репозитория: скрипт интеграции ожидает неизменённые исходники Horizon на указанном коммите.

```sh
git clone --branch ios-build https://github.com/meehandaniel4/horizon-iOS.git engine
git -C engine checkout 69462f01ee04c2d1040eb553fdbfc70217f71ff3
export IPHONEOS_DEPLOYMENT_TARGET=17.0
rustup target add aarch64-apple-ios
cargo test --locked
python3 scripts/integrate.py engine
bash scripts/package.sh
```

Сборка в GitHub Actions не заменяет проверку на iPhone. Код лаунчера и его настроек распространяется по MIT; лицензия Horizon и уведомления о сторонних компонентах включены в IPA.
