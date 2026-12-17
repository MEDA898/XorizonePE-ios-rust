# VOXEL iOS · 0.17.0 alpha

[Actions](https://github.com/MEDA898/voxel-ios-rust/actions/workflows/ios.yml) · iPhone ARM64 · iOS 17+ · MIT

Независимый русскоязычный лаунчер для отдельно установленного Horizon. Движок, файлы игры и учётные данные в IPA не включены. Проект не связан с Mojang или Microsoft.

## Запуск

1. Открой успешный запуск VOXEL iOS в Safari под своим аккаунтом GitHub. Нажми Artifacts → VOXEL-iOS. Распакуй ZIP в «Файлах».
2. Если SideStore уже настроен, включи его VPN, открой My Apps → «+», выбери VOXEL.ipa и подпиши своим Apple ID. Для первоначальной настройки см. [инструкции SideStore](https://docs.sidestore.io/). Sideloadly требует компьютер. JIT лаунчеру не нужен.
3. Для кнопки «Играть» нужен [Horizon iOS](https://github.com/meehandaniel4/horizon-iOS/blob/69462f01ee04c2d1040eb553fdbfc70217f71ff3/packaging/ios/README.md) с зарегистрированной схемой horizon:// и подготовленными ресурсами из своей копии Java 26.3. Клиент сам показывает меню выбора мира. Ссылка не подтверждает запуск мира.
4. Закрой Horizon перед правкой настроек. Выбери в системном диалоге его папку Documents, где лежит resources. Проверка читает minecraft и schema из horizon-resources.json. Она не доказывает целостность всех файлов. При запрете доступа со стороны iOS запись невозможна. Для отмены закрой клиент и верни соответствующему файлу .bak исходное имя.
5. Профиль и вращающийся робот локальны. Версии 26.3 и 1.12.2 служат фильтрами поиска Modrinth. Нет автоматической установки, авторизации, чата или встроенной игры. Вместо неизвестной ссылки TG в шапке открывается GitHub.

## Сборка

На macOS с Xcode и Rust запусти из корня проекта

```sh
export IPHONEOS_DEPLOYMENT_TARGET=17.0
rustup target add aarch64-apple-ios
cargo test --locked
cargo build --release --locked --target aarch64-apple-ios
bash scripts/package.sh
```

Скрипт генерирует иконку 1024×1024 в Assets.xcassets, линкует SwiftUI с libvoxel_bridge.a, проверяет arm64, определения voxel_transform и voxel_free и отсутствие неразрешённых ссылок на эти функции. Стандартные импорты iOS разрешаются системой. Результаты находятся в dist. Проверка символов относится только к лаунчеру.

Форматы сверены с веткой ios-build по ссылке выше, файлами packaging/ios/Info.plist, crates/horizon-client-input/src/touch/controls.rs, crates/horizon-client-render/src/settings.rs и crates/horizon-prepare/src/check.rs. Исходники Horizon не скопированы. Rust генерирует офлайн-UUID по имени и меняет только выбранные поля конфигурации. Не публикуй свои файлы игры в репозитории.
