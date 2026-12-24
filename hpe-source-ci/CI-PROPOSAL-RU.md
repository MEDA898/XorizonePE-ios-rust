# Предлагаемый отдельный проверочный запуск (без IPA)
Исходный release-branch и workflow не меняются. Родитель f323d53dc855dab020ca5958169bba28a7afb246. В этом же публичном репозитории можно создать только после явного согласия отдельную ветку hpe-source-verification-02438 для workflow и исходников этой папки. Все восемь существующих workflow из exact f323d53 проверены: их push-ветки не совпадают. Новый workflow запускается одним push с точным путём и веткой; workflow_dispatch здесь сознательно не используется, поскольку файл отсутствует в default branch.

Один стандартный бесплатный Linux Ubuntu 24.04 runner публичного репозитория (4 vCPU, 16 GB RAM, 14 GB SSD, реальный свободный диск проверяется); ориентир 25–45 минут плюс очередь на основе предыдущих локальных замеров, не гарантия времени. Timeout всего задания 60 минут. Отдельная группа concurrency не отменяет другие задания. Не используется macOS, платная машина, iPhone, signing, сборка IPA, артефакты, release, внешние игровые серверы, аккаунты или токены пользователя. Никаких изменений базы данных.

Проверки: exact source commits и порядок 14 проверенных host patch слоёв; интеграция исходного PE лабораторного слоя (без отдельно скомпилированного Orbital и других iOS release-only шагов), официальные SDK 7ec3f5b и Rust1.99.1, Wasmtime50.0.4 Pulley64 без JIT, ранее проверенные fixture digest, bounded recipe call 100 ms, отдельная finite 30 s SDK test-copy measurement в изолированном headless процессе, genuine local Game and stock inventory fixture с настоящим программным EGL и пиксельным маркером, exact официальный JEI0.4.9 только диагностика при прошедшем экране. Kernel network namespace + только loopback + no-new-privs. Все runtime миры создаются заново, файлы удаляются вместе с runner, без копирования сейвов. Расширенный бюджет никогда не используется на экране и не является production функцией.

Существующие авторизованные пользователем старые 26.3 ресурсы скачиваются только ранее проверенными HTTP206 non-audio диапазонами: сначала фиксированные размер и каталог (415511444 bytes, 29520 записей, каталог 4014772 B), далее 23061 non-audio файла в 16 точных диапазонах, 24756850 bytes, каждый CRC и идентичность экспортера. Полный ZIP, музыка, звуки, произвольные архивы не скачиваются. Криптографический хеш всего ZIP не сохранён. SHA256 каталога 967077bd6c9654c7cecf31f3910eed23b89050850899140e784d80bc319de699 подтверждён первым разрешённым прогоном Actions №51536626326 и теперь проверяется как точный pin до чтения разрешённых диапазонов. Это не подпись полного ZIP. Если сервер или данные не совпадают, остановка без fallback full download. Не используются современные отсутствующие данные и не подделывается export5.

Public GitHub Actions logs видны другим пользователям. В них только фиксированные статусы, SHA, числовые метрики, имена разрешённых SDK методов и ограниченные номера Rust ошибок/пути файлов без личных абсолютных путей. Не публикуются сырой вывод гостя/игры, скриншоты, ресурсы, compiled .hmod, IPA, credentials, игровые binaries. Единственные публичные изменения после разрешения — исходники и файл workflow в временной ветке. Даже положительный screen fixture не доказывает JEI рабочим: workflow заканчивается явным JEI_NOT_READY, пока не реализована настоящая production совместимость. Никакого автоматического дальнейшего релиза.

Документы GitHub: https://docs.github.com/en/actions/concepts/billing-and-usage • https://docs.github.com/en/actions/reference/runners/github-hosted-runners • https://docs.github.com/en/actions/how-tos/manage-workflow-runs/manually-run-a-workflow • https://docs.github.com/en/actions/how-tos/monitor-workflows/use-workflow-run-logs

Статус подготовки: исходники восстановлены из durable verified baseline и последнего реконструированного checkpoint. Внешний GitHub Job и новые runtime тесты не запускались. Не выдавать этот bundle за успешную сборку, исследование требует запуска только с разрешения владельца.


## Текущее отдельное диагностическое изменение
После подтверждённого MANIFEST_EXPORTER в run51538266185 следующий workflow
на той же временной ветке временно выполняет только проверку manifest
(10 минут timeout), не вызывает полный ci-runner.sh и не собирает Rust/SDK/Game.
Exact central pin + одна запись manifest (≤64 KiB), CRC/size/schema/mc/data_version,
только безопасный canonical SHA256 экспортера или фиксированный код отсутствия/
типа, SHA самого manifest. Старый ожидаемый exporter pin не меняется. Никаких
ресурсных/программных артефактов и IPA.

## Возвращённая полная source-only проверка
Metadata-only run51539278001 достоверно установил exporter
145c943637ed177cc4ef8a85f2484da8afd164868e84a8463882feec1653a860
(совпадение с exact pinned engine source) и manifest SHA
368ae30ea139edb5018a38a878ef9e939db0a4a5ceca1c5a9d8621d6bc847dfd.
Full source lab восстановлен с 60-minute timeout. Пин центрального каталога
967077bd… и выбор 16 non-audio ranges сохранены; дополнительно exact 5778B
manifest SHA и exporter verified. Metadata-only helper сохранён как
reusable source, но full workflow его не запускает (нет лишнего запроса).
Прежде чем сообщать прогресс extractor, требуется фактический новый CI marker.

## Исправление проверочного происхождения собственных fixture
Run51539831497 успешно извлёк старые ресурсы, подтвердил SDK tool и exact std.
Отказ published-jei-pin вызван доказанным расхождением официального registry
mirror и старого ошибочного allowlist авторского репозитория. Точный
registry release URL/size/digest подтверждены; никакого альтернативного
источника, изменения опубликованного SHA или ослабления auth/revocation.
Собственные fixture строятся официальным pinned builder и проходят CLI
package check. Первое холодное создание и тёплая повторная упаковка дают
проверенные receipt из источника/lock/manifest/wasm/rlib/build identity,
сравниваются совпадающие внутренние members и вычисляется exact SHA
созданного пакета, который встраивается в lab-only compile-time constants.
Никакой подстановки опубликованных модов или произвольного runtime хеша.
Полная сборка IPA/релиз по-прежнему не выполняются, результат реального JEI
не подтверждён, пока actual local stock screen и настоящий JEI guest не
проверены.

## Узкий официальный registry-only preflight
После отказа BOUNDED_RESPONSE_REFUSED phase=registry_read в run51544068398
этот временный workflow только измеряет официальный index (16MiB encoded и
decoded cap ровно как SDK record::MAX_INDEX; 504 active TOML blobs суммарно
4,498,351 B), валидирует HTTP/status/encoding/length до чтения, bounded gzip
и JSON structure/revocation, далее фиксированный reviewed JEI asset.
Exact URL/size/пакет и inner WASM SHA не изменены. 10 минут timeout, ни
resource ZIP, toolchain/SDK/Game, stock screen/JEI execution, IPA или artifact.
Никакой повторной тяжёлой сборки до фактического preflight результата.
