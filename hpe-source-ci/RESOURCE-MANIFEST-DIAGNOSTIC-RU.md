# Одноточечная проверка исходного resource manifest
Run51538266185: все 16 HTTP206 диапазонов, CRC/границы/формат ZIP, 23061 файла и 159129287 raw bytes успешно проверены. Отказ MANIFEST_EXPORTER phase=metadata произошёл после проверки schema7, Minecraft26.3 и data_version5023. Никакого Game/JEI теста.

Проверены четыре ранее сохранённых source-архива (World, Recipe, Registry, Resource-blocker) по exact SHA. В старых отчётах есть 0091b8c4… как ожидаемый digest, но оригинального поля/лога его чтения не сохранено. Нельзя менять ожидаемый hash без фактически наблюдаемого поля.

Этот отдельный разрешённый workflow на той же временной ветке проверяет только каталог ZIP по подтверждённому SHA256 967077bd… и читает ровно одну nonaudio запись resources/horizon-resources.json (local record bounded by next offset, ≤64 KiB). CRC/размер/имя/структура ZIP64, schema7, Minecraft26.3, data_version5023 проверяются. Вывод ограничен manifest SHA256, размером, фиксированными названиями metadata полей и canonical 64-hex exporter hash / кодом отсутствия, типа или некорректного hex. Прежний pin не меняется и несоответствие остаётся отказом. Никакого полного набора 16 ranges, clone/SDK/Rust/Game build/JEI, публикации или IPA. Сохранены только новые исходники. 

## Подтверждённое поле и источник
Metadata-only run51539278001: один local record 2099 transferred / 5778 raw,
actual manifest SHA256 368ae30ea139edb5018a38a878ef9e939db0a4a5ceca1c5a9d8621d6bc847dfd.
Поле верхнего уровня exporter_sha256 содержит canonical lower 64-hex digest
145c943637ed177cc4ef8a85f2484da8afd164868e84a8463882feec1653a860.
Read-only GitHub connector подтвердил ТОТ ЖЕ SHA исходного
VanillaHeightmapOracle.java с точного meehandaniel4/horizon-iOS commit
69462f01ee04c2d1040eb553fdbfc70217f71ff3 (8717 bytes, blob 6aab393dbba46a9052199fd4bbbd0a914d0a7a0d).
Поэтому прежняя описательная строка 0091b8c4… являлась ошибочным pin текущего
архива. Исправление проверяет не только canonical exporter, но и exact
manifest size/SHA; modern SDK export5 не подделывается. Дальнейший full lab
по тому же центральному и CRC pin без дополнительного metadata-only запроса.
