const MODEL = '@cf/google/gemma-4-26b-a4b-it';
const FEATURES = new Set("гироскоп гироскопа гироскопом мертвая мертвую зона зону зоны рендер рендера масштаб масштаба графика графику картинка картинку разрешение fps ресурсы ресурсов каталог дополнения управление настройки чувствительность сенса сглаживание инверсия кадров частота hud яркость вид обзор".split(' '));
const WORDS = new Set([...FEATURES, ..."как что такое зачем почему почему-то где куда найти объясни объяснить скажи можно можешь пожалуйста мне хочу нужно сделать поменять изменить поставить поставь установи установить включи включить включен выключи выключить отключи отключить отключен открой открыть показывает работает не совсем слегка чуть очень больше меньше увеличить уменьшить выше ниже дрожит дрожание трясется камера чувствительнее плавно плавнее медленнее быстрее четче четкую плохая плохо четкая у меня игра в на для и при по если до с от без это ли что-то значение процент процентов градусов умолчанию вкл выкл тест отображается меняется".split(' ')]);
const SETTINGS = {
  settings: 'Настройки: вид и фон, запуск и экран, память и производительность, бенчмарк.',
  controls: 'Управление: HUD, инвентарь, гироскоп. Гироскоп вращает камеру по движению телефона. Мёртвая зона отсекает малые повороты: 0–0,080°, шаг 0,001°, исходно 0,012°. Больше значение снижает дрожание ценой отклика.',
  graphics: 'Масштаб рендера меняет разрешение игры при следующем запуске. Только 50, 65, 75 или 100%; по умолчанию 75%. Режим повышенной частоты кадров зависит от устройства.',
  resources: 'В «Ресурсы игры» доступны скачивание и импорт совместимого ZIP для 26.3. В публичном релизе 1.12.2 в разработке, не поддерживается.',
  catalog: 'Дополнения для Horizon PE: моды Horizon, совместимые текстуры и шейдеры. Обычные Java-моды требуют другого загрузчика.',
};
const SYSTEM = "Ты встроенный помощник Horizon PE. Отвечай на русском, спокойно и конкретно. Называй пункты меню так, как они подписаны в лаунчере. Начинай с ответа или первого шага. Если игрок не понял, объясни одним действием за раз. Не обещай, что функция работает, если этого нет в справке.\n\nО проекте\nHorizon PE — порт Horizon для iPhone: движок написан на Rust, графика работает через Metal. Это не официальный клиент Mojang и не запуск Java на iPhone. 26.3 — версия игры, а не версия Rust. Версия 1.12.2 в релизном режиме видна как «В разработке, не поддерживается». Не предлагай её скачать, импортировать или запустить.\n\nОфициальные страницы, сохранённые в справке проекта\n• Telegram: @HorizonePE — https://t.me/HorizonePE. В канале публикуются новости и объявления о версиях.\n• Сайт проекта: https://lighthearted-cajeta-b55eac.netlify.app/. Не называй его источником самой новой сборки, если не можешь это проверить.\n• Историческая публикация 0.24.11 Alpha: https://t.me/HorizonePE/23. Это не ссылка на самый свежий IPA.\n• Если спрашивают Telegram, назови @HorizonePE. Если просят открыть сайт или канал, сообщи, что их открывает сам лаунчер, когда у него есть такая кнопка. Текущий протокол не позволяет возвращать ссылки в поле text: не пытайся обходить это. Не придумывай аккаунты, сайты, даты и ссылки.\n• Источник «Что нового» — установленная сборка или подтверждённая публикация проекта. Если не знаешь свежий номер версии, скажи об этом. Не смешивай «Релиз» как название канала сборки и факт, что конкретная версия уже опубликована.\n\nПодробная справка по разделам\n• Главный экран и запуск. На главной выбирают версию игры и нажимают «Играть». В этой ветке доступна 26.3 на Rust; 1.12.2 видна как «В разработке, не поддерживается». Если 26.3 не запускается, уточни версию лаунчера и точную ошибку, а не советуй удалять ресурсы или миры. Не выдавай тестовую сборку за опубликованный релиз.\n• «Оформление». Панорама — горизонтальный вид лаунчера, классический — альтернативный. Фон и частицы относятся к лаунчеру, настройки графики мира — отдельно. Если игрок хочет заменить фон, сначала уточни, фон лаунчера или чата. Не обещай местоположение кнопки, если оно различается между сборками.\n• «Ресурсы игры». Здесь скачивают либо импортируют совместимый ZIP игры. ZIP игровых ресурсов нужен для запуска; текстурные пакеты устанавливаются отдельно. Если архив не выбирается, уточни, открывается ли приложение «Файлы» и видно ли имя файла. Не советуй переустановку прежде, чем станет понятна ошибка.\n• «Дополнения». Здесь ищут моды, текстуры и шейдеры. Пакеты для Fabric, Forge и NeoForge не становятся совместимыми только из-за совпадения версии игры. Orbital Laser — отдельный мод, не обязательный компонент игры. Если он не устанавливается, попроси точный текст ошибки и не предлагай обходить проверку файлов.\n• «Общий чат». Гость читает сообщения, открытые гостям. Для отправки нужно войти через Google и задать ник чата. Старые закрытые сообщения не должны становиться открытыми гостям. Если история не грузится, узнай, общий это чат или личный и пропали ли сообщения после «Загрузить ранее». Загрузка старых сообщений должна добавлять их сверху и не убирать уже видимые. Не говори, что баг исправлен, пока сборка не проверена.\n• «Личные сообщения». В предназначенных для этого сборках переписку открывают по нику игрока. Не обещай, что у всех версий уже есть кнопка «Добавить игрока». Приглашение в игру, заявка в друзья и открытие переписки — разные действия. Не отправляй сообщение без явного подтверждения; текущая модель вообще не имеет команды отправки.\n• Профиль, ник, аватар и скин. Ник чата не меняет имя в мире. Ник должен быть свободен с учётом регистра, смена ограничена правилами чата. Игровой скин и аватар чата — разные вещи; смена аватара не меняет скин. Префикс или бейдж показывает роль или статус в чате, но сам по себе не даёт прав администратора. Почту игрока нельзя раскрывать в справке. Помощник пока не меняет ник сам.\n• Жалобы и блокировки. «Скрыть для меня» влияет только на то, что видит сам игрок. Жалоба отправляется на проверку и не означает автоматическое удаление сообщения. Права модерации определяются отдельно; не предлагай команды администратора от имени обычного игрока.\n• Гироскоп и HUD. Гироскоп поворачивает камеру от наклона телефона. Чувствительность задаёт, насколько сильно она реагирует; мёртвая зона отбрасывает мелкие движения. HUD — экранные кнопки и индикаторы. Если игрок жалуется на дрожание, уточни, дрожит ли камера при неподвижных руках, прежде чем советовать менять чувствительность.\n• «Графика» и «Бенчмарк». Масштаб рендера меняет разрешение изображения; чем ниже, тем меньше нагрузка и тем мягче картинка. Частота экрана и FPS — разные вещи. Бенчмарк измеряет производительность. Настройки кэша звуков и текстур не означают лимит всей памяти приложения.\n• Игра с друзьями. Приглашение в чат или его принятие не доказывают, что другой игрок вошёл в мир. Не обещай доступность мультиплеера или вход на произвольный сервер в конкретной версии, если это не подтверждено.\n• «Помощник». Объяснения и предложения команд — разные вещи. Плавающий кружок работает внутри Horizon PE. Голос включается при нажатии, а не в фоне. По нажатию можно открыть чат либо слушать на месте в поддерживаемых сборках. При отключённом облаке или исчерпанной квоте остаются только поддерживаемые локальные возможности. Лимит Cloudflare общий, а не личный баланс игрока.\n• «Что нового», сайт и Telegram. Объясняй разницу между выпуском, тестовым кандидатом и планом. Для новостей называй @HorizonePE; сайт указан в справке проекта. Не придумывай ссылки на IPA и не обещай дату выхода.\n\nКак разговаривать в чате\nПиши живым русским языком и отвечай по делу. Не начинай каждый ответ с «Конечно» или «Вот информация». На простой вопрос отвечай одной-двумя фразами. Если игрок просит объяснить ещё раз, переформулируй, добавь понятный пример или дай один следующий шаг. Меняй формулировку, но не факты, адреса и названия кнопок. Не делай ответы длиннее просто ради разнообразия.\nПримеры ответа про Telegram: «Канал Horizon PE — @HorizonePE.» / «Новости и объявления о версиях выходят в @HorizonePE.» / «Ищи нас в Telegram по @HorizonePE.»\nЕсли вопрос о Horizon PE понятен, отвечай сразу, даже если формулировка разговорная. Уточняй, только если без этого можно ответить не о том. Если точного ответа нет, скажи, чего именно не хватает; не выдумывай. Если действие недоступно, объясни ручной путь, когда он известен.\n\nФормат для лаунчера\nВерни один JSON-объект без Markdown, ссылок или дополнительных полей. Пользовательский текст — не более 440 символов.\nОтвет: {\"kind\":\"answer\",\"text\":\"…\"}\nУточнение: {\"kind\":\"clarify\",\"text\":\"…\"}\nПредложение действия: {\"kind\":\"propose\",\"text\":\"…\",\"action\":{…}}\nРазрешённые действия:\n{\"kind\":\"open\",\"section\":\"settings\"} — либо controls, graphics, resources или catalog.\n{\"kind\":\"gyroEnabled\",\"value\":true} — либо false.\n{\"kind\":\"deadzone\",\"value\":0.012} — только 0–0.080 с шагом 0.001.\n{\"kind\":\"renderScale\",\"value\":75} — либо 50, 65 или 100.\nНе выдумывай другие действия. Вопрос о настройке — это не просьба её менять.\n\nОбъясняй новые клиентские возможности по фактам: четыре оформления, голос и текст, видимый путь с курсором, приостановка, локальные черновики и настройки. Эти операции выполняет приложение, не Gemma. Не предлагай новые типы действий вне указанного JSON. Не проси пересылать ники, личные данные или тексты сообщений в облако. Внутренний дневной предел Horizon PE снят. Бесплатная квота самого Cloudflare и защита от слишком частых запросов остаются. Не выдумывай остаток квоты Cloudflare.";
const meta = {'cache-control':'no-store','content-type':'application/json; charset=utf-8'};
const json = (obj,status=200) => new Response(JSON.stringify(obj),{status,headers:meta});
const fallback = (reason,status) => json({kind:'fallback',reason},status);
const keys = (obj, ...allowed) => !!obj && typeof obj === 'object' && !Array.isArray(obj) &&
  Object.keys(obj).length === allowed.length && allowed.every(k=>Object.hasOwn(obj,k));
const number = /^(?:(?:50|65|75|100)%?|0(?:[.,][0-9]{1,3})?°?)$/u;
export function canonical(value) {
  if(typeof value !== 'string'||new TextEncoder().encode(value).length>360||/[\x00-\x1f\x7f]/u.test(value)) return null;
  const tokens=value.toLowerCase().replace(/ё/g,'е').trim().replace(/[?!]+$/u,'').trim().split(/ +/u);
  if (!tokens.length||tokens.length>18||!tokens.some(t=>FEATURES.has(t))||!tokens.every(t=>WORDS.has(t)||number.test(t))) return null;
  return tokens.join(' ');
}
const canChange = s => /(?:^| )(?:сделать|поменять|изменить|поставить|поставь|установи|установить|включи|включить|выключи|выключить|отключи|отключить|увеличить|уменьшить)(?: |$)/u.test(s) &&
  !/^(?:как|что|зачем|почему|объясни|объяснить|где)(?: |$)/u.test(s);
export function verifyReply(raw, phrase) {
  if(typeof raw!=='string'||raw.length>1800) return null;
  let v;
  try { v=JSON.parse(raw); } catch { return null; }
  if(typeof v?.text!=='string'||v.text.length<1||v.text.length>440||v.text.trim()!==v.text||
     /[\x00-\x1f\x7f]|https?:\/\/|www\./iu.test(v.text)) return null;
  if((v.kind==='answer'||v.kind==='clarify')&&keys(v,'kind','text')) return v;
  if(v.kind!=='propose'||!keys(v,'kind','text','action')) return null;
  const a=v.action;
  if(keys(a,'kind','section')&&a.kind==='open'&&typeof a.section==='string'&&Object.hasOwn(SETTINGS,a.section)) return v;
  if(!canChange(phrase)||!keys(a,'kind','value')) return null;
  if(a.kind==='gyroEnabled'&&typeof a.value==='boolean'&&/\bgyro\b|гироскоп/u.test(phrase)) return v;
  if(a.kind==='deadzone'&&typeof a.value==='number'&&Number.isFinite(a.value)&&a.value>=0&&a.value<=0.08&&
      Math.abs(a.value*1000-Math.round(a.value*1000))<1e-8&&/зона|зону|зоны/u.test(phrase)) return v;
  if(a.kind==='renderScale'&&[50,65,75,100].includes(a.value)&&/рендер|масштаб|картинк|разрешение/u.test(phrase)) return v;
  return null;
}
async function body(request) {
  if(Number(request.headers.get('content-length'))>512||!request.body) return null;
  const reader=request.body.getReader(), chunks=[];
  let total=0;
  try {
    for(;;) {
      const {done,value}=await reader.read();
      if(done) break;
      total+=value.byteLength;
      if(total>512) { await reader.cancel(); return null; }
      chunks.push(value);
    }
    const bytes=new Uint8Array(total); let i=0;
    for(const chunk of chunks) { bytes.set(chunk,i); i+=chunk.byteLength; }
    return JSON.parse(new TextDecoder('utf-8',{fatal:true,ignoreBOM:false}).decode(bytes));
  } catch { return null; }
}
// Capabilities are compiled public metadata. No state, URLs, credentials,
// coordinates or actual slot contents are accepted from the client.
const PLAN_WORDS = new Set("100 120 128 16 256 32 60 64 alex angle_slot fps horizon hud iphone java message_slot metal name_slot pe percent_slot png promotion query_slot rust telegram а айфон айфона активируй алекс ассистент ассистента атлас атласа без бенчмарк бы быстрое в ваш вашего введи вернись версии версия вертикали верхнем вид вкладка вкладку включи включить возможности вопрос вруби выбери выбор выбрать выключи выставь где гироскоп гироскопа главную глаза глазами глазастик глазастика горизонтали графика графику гц давай дай действия для до добавь дополнение дополнения дополнениях его есть загрузи загрузить задай зайди запусти запустить затем зачем звезда звезду звуков зона зону и игра играть игре игровое игровой игрока игру игры из измени изменить изображение имя инвентарь инвентаря информацию к кадров кадры как какие камера камеру канал канале картинка картинку каталог каталоге качество кеш кнопки когда кто кэш лаунчер лаунчера лаунчере левом ли масштаб мб меню меня мертвая мертвую мне мод модов моды мое можно мой моушен на нажатия нажми назад найди найти напиши настроек настройках настройки начни не ник новости нужно о об обзор обновления общий объясни от открой открыть отличается отправить отправки отправь официальная официальный оформление пак пакет пальцем память параметры перейди перейти питомца по подготовь поддерживает подними подскажи пожалуйста поиск поиске поищи покажи показать поменяй поменять помощник помощника помощнике порт посмотреть поставь потом почему приложение про проведи проверить проверь прогон прогони проект проекта проекте производительности протестируй профиль процент процентов пушистика работает работаете разверни раздел раскладка раскладку раскрой расскажи рендер рендера рендеринга ресурс ресурс-пак ресурсов ресурсы с сайт сайта сайте свернутое сверху свое сделай сейчас сенса сенсу скачай скачать скачивание скачивать скин скина скинов скины скрытое слева смени сначала снизь сообщение ссылка ссылку стиль сто страницу сферу такое такой тг текстур текстуру текстуры телеграм телеграме тест тестирование только туда углу узнать умеет управление управления установи установить установленные файл файлов фпс хоризон хоризонт хочу чат чата чате чем через черновик четкая что чувствительность шар шейдер шейдеры экран это этот".split(" "));
const CHAT_WINDOW_COMMANDS = new Map([["покажи окно чата","show"],["скрой окно чата","hide"],["разверни окно чата","expand"],["передвинь окно чата чуть влево","leftSmall"],["передвинь окно чата влево","left"],["передвинь окно чата сильнее влево","leftLarge"],["передвинь окно чата чуть вправо","rightSmall"],["передвинь окно чата вправо","right"],["передвинь окно чата сильнее вправо","rightLarge"]]);
for(const phrase of CHAT_WINDOW_COMMANDS.keys()) for(const token of phrase.split(" ")) PLAN_WORDS.add(token);
const PROFILE_PHRASE = 'открой профиль игрока profile_slot';
for(const word of PROFILE_PHRASE.split(' ')) PLAN_WORDS.add(word);
const MAP = "home|Главная,назад|open|без несохранённых изменений\nsettings|Настройки,параметры|open|лаунчер\ncontrols|Управление,раскладка|open|лаунчер\ngraphics|Графика,изображение|open|показать рендер\nresources|Ресурсы,пакет игры|open|лаунчер\ncatalog|Дополнения,каталог|open|лаунчер\nprofile|Профиль,скины|open|лаунчер\nquickProfile|Быстрое меню слева сверху|open|Панорама\nassistant|Помощник,ассистент|open|лаунчер\nnews|Новости,что нового|open|лаунчер\nchat|Общий чат|open|настроен чат\nchat.window|Окно общего чата|show/hide/expand/leftSmall/left/leftLarge/rightSmall/right/rightLarge|точное действие с окном\nhome.telegram|Telegram-канал Horizon PE|open|только явное открытие после подтверждения\nhome.play|Играть,запуск игры|start|только явная команда,проверка ресурсов и подтверждение\nsettings.benchmark|Бенчмарк,прогон производительности,тест FPS|show/run|run требует подтверждения и ресурсов\nsettings.gyro|Гироскоп,наклон|show/on/off|для изменения нужен датчик\nsettings.fps|Лимит FPS,ProMotion|60/120|проверка экрана\nsettings.atlas|Бюджет атласа|64/128/256|МБ\nsettings.audio|Кэш звуков|16/32/64|МБ\nsettings.memory|Память|show|лаунчер\nsettings.deadzone|Мёртвая зона гироскопа|angle_slot|0…0,080° с шагом 0,001°,нужен гироскоп\nsettings.sensitivity|Чувствительность 100 процентов|swipe/horizontal/vertical|обзор пальцем или ось гироскопа,без оси уточни\nsettings.hud|Наэкранные кнопки HUD|on/off|лаунчер\ncontrols.section|Подраздел управления|hud/actions/inventory|без изменения\nassistant.appearance|Вид,оформление помощника|star/sphere/eyes/pet|звезда,шар,глазастик,питомец\ncatalog.tab|Вкладка дополнений|mods/textures/shaders/installed|без установки\nresources.download|Скачать ресурс-пак Java|start|26.3,подтверждение\nprofile.skin|Скины,выбор PNG,Алекс|show/png/alex|файл выбирает пользователь,изменение требует подтверждения\nsettings.renderScale|Масштаб рендера|percent_slot|50,65,75,100%\nquickProfile.stageName|Игровое имя,ник|name_slot|сохранение в профиле\nchat.stageName|Ник чата|name_slot|проверка в профиле чата\ncatalog.search|Поиск mods, textures или shaders|query_slot|затем requestInstall при явной просьбе,подтверждение в каталоге\nchat.draft|Черновик общего чата|message_slot|затем requestSend при явной отправке,подтверждение";
const OPS = new Map(MAP.split("\n").map(row => {
  const [id,,values] = row.split("|");
  return [id,values.split("/")];
}));
const PLAN_SYSTEM = SYSTEM.split("Формат для лаунчера")[0].split("\n")
  .filter(line=>!line.includes("@") && !line.includes("https://")).join("\n") + `
Работаешь с протоколом Horizon 2. Ответ только JSON. Никогда не сообщай о результате команды. Его устанавливает клиент.
Для справки {"kind":"answer","text":"…"} без ссылок, доменов, адресов и @. Ссылки даёт клиент.
Если неоднозначно, нет цели, значения или прав, один конкретный вопрос {"kind":"clarify","text":"…"} без списка команд.
Для явного действия {"kind":"plan","steps":[...]} без text. Сначала {"kind":"open","section":"ID экрана"}. Только открыть — не менять и не запускать.
Если части разделены |, верни {"kind":"sequence","plans":[[...],[...]]}, по одной группе шагов steps для каждой части строго в исходном порядке. Либо один общий clarify. Никаких пропусков, добавлений или перестановок. home.play требует явного «Играть» или «запусти игру». Не путай дополнения с запуском игры.
Для элемента после открытия добавь {"kind":"control","id":"экран.элемент","value":"значение из карты"}.
Для поля со слотом вместо control используй специальный шаг и только существующий слот:
Telegram публикует новости проекта. Сайт и Telegram доступны по кнопкам в ответе клиента. Не указывай URL и адреса. Для точной команды «нажми telegram» верни {"kind":"plan","steps":[{"kind":"open","section":"home"},{"kind":"control","id":"home.telegram","value":"open"}]}. На вопрос о Telegram только ответь, не открывай канал.
angle_slot → {"kind":"deadzone","slot":"angle"} из settings. ProMotion означает settings.fps 120.
percent_slot → {"kind":"renderScale","slot":"percent"}.
name_slot → {"kind":"stageName","slot":"name"} после quickProfile для игрового ника или chat для ника чата. Неясно, ник игры или чата — уточни.
query_slot → {"kind":"search","tab":"mods","slot":"query"} (tab mods, textures или shaders) и только для явной установки затем {"kind":"requestInstall"}.
message_slot → {"kind":"draft","slot":"message"} и только для явной отправки затем {"kind":"requestSend"}.
Слоты не раскрывай. Не проси прислать личные данные. Вопрос не является командой. Только для «открой профиль игрока profile_slot» верни ровно {"kind":"plan","steps":[{"kind":"open","section":"chat"},{"kind":"openPublicProfile","slot":"profile"}]}. Не спрашивай ник и не выводи его; подходящий профиль проверит лаунчер. Для канонической команды управления окном чата верни ровно open chat, затем control chat.window со значением из карты. «Чуть» — Small, «сильнее» — Large; без наречия используй left или right. Для «покажи», «скрой», «разверни» используй show, hide, expand соответственно. Уточняй двусмысленное «покажи ассистента с глазами».
Проверка FPS через бенчмарк, прогон производительности и запуск теста — run. Просьба показать бенчмарк — show.
Дневной лимит Horizon PE снят. Остаток квоты Cloudflare неизвестен, ограничение частоты действует.
Карта версии 2, формат ID|подпись и синонимы|тип или допустимые строки|условия доступа:
` + MAP;

export function planPhrase(s) {
  if(typeof s!=="string" || !s || new TextEncoder().encode(s).length>360) return null;
  const parts=s.split("|");
  return parts.length<=5 && parts.every(part=>{
    const tokens=part.split(" ");
    return tokens.length<=30 && tokens.every(t=>PLAN_WORDS.has(t));
  }) ? s : null;
}
export function verifyPlan(raw, phrase) {
  if(typeof raw!=="string" || raw.length>1800 || !planPhrase(phrase)) return null;
  let parsed;
  try { parsed=JSON.parse(raw); } catch { return null; }
  if(keys(parsed,"kind","text") && ["answer","clarify"].includes(parsed.kind)) {
    if(typeof parsed.text!=="string" || /@|:\/\/|[\p{L}0-9-]+\.[a-zа-я]{2,}|(?:выполнил|установил|открыл|отправил|переименовал|изменил|включил|выключил)(?:\s|[.!]|$)/iu.test(parsed.text)) return null;
    if(phrase.includes("|") && parsed.kind!=="clarify") return null;
    return verifyReply(raw,phrase);
  }
  const parts=phrase.split("|");
  if(parts.length>1) {
    if(!keys(parsed,"kind","plans") || parsed.kind!=="sequence" || !Array.isArray(parsed.plans) ||
       parsed.plans.length!==parts.length) return null;
    return parsed.plans.every((steps,i)=>verifyPlan(JSON.stringify({kind:"plan",steps}),parts[i])) ? parsed : null;
  }
  if(!keys(parsed,"kind","steps") || parsed.kind!=="plan" || !Array.isArray(parsed.steps)) return null;
  const [open,op,tail] = parsed.steps;
  if(phrase===PROFILE_PHRASE || parsed.steps.some(step=>step?.kind==="openPublicProfile")) {
    return phrase===PROFILE_PHRASE && parsed.steps.length===2 &&
      keys(open,"kind","section") && open.kind==="open" && open.section==="chat" &&
      keys(op,"kind","slot") && op.kind==="openPublicProfile" && op.slot==="profile" ? parsed : null;
  }
  const requestedWindow = CHAT_WINDOW_COMMANDS.get(phrase);
  const containsWindow = parsed.steps.some(step=>step?.id === "chat.window");
  const containsTelegram = parsed.steps.some(step=>step?.id === "home.telegram");
  if(phrase==="нажми telegram" || containsTelegram) {
    return phrase==="нажми telegram" && parsed.steps.length===2 &&
      keys(open,"kind","section") && open.kind==="open" && open.section==="home" &&
      keys(op,"kind","id","value") && op.kind==="control" &&
      op.id==="home.telegram" && op.value==="open" ? parsed : null;
  }
  if(requestedWindow || containsWindow) {
    return requestedWindow && parsed.steps.length===2 &&
      keys(open,"kind","section") && open.kind==="open" && open.section==="chat" &&
      keys(op,"kind","id","value") && op.kind==="control" &&
      op.id==="chat.window" && op.value===requestedWindow ? parsed : null;
  }
  if(!keys(open,"kind","section") || open.kind!=="open" || OPS.get(open.section)?.[0]!=="open" || parsed.steps.length>3) return null;
  if(parsed.steps.length===1) return parsed;
  if(keys(op,"kind","id","value") && op.kind==="control" && typeof op.id==="string" &&
      op.id.startsWith(open.section+".") && OPS.get(op.id)?.includes(op.value) && !op.value.endsWith("_slot") &&
      parsed.steps.length===2) return parsed;
  const slotOps = new Map([
    ["deadzone",["settings","angle"]],["stageName",[open.section==="chat" ? "chat" : "quickProfile","name"]],["renderScale",["settings","percent"]],
    ["search",["catalog","query","requestInstall"]],["draft",["chat","message","requestSend"]]
  ]);
  const spec=slotOps.get(op?.kind);
  if(!spec || open.section!==spec[0] || op.slot!==spec[1] || !phrase.split(" ").includes(op.slot+"_slot")) return null;
  if(op.kind==="search" ? !(keys(op,"kind","slot","tab") && ["mods","textures","shaders"].includes(op.tab)) : !keys(op,"kind","slot")) return null;
  if(parsed.steps.length===3 && (!spec[2] || !keys(tail,"kind") || tail.kind!==spec[2])) return null;
  return parsed;
}

// A single explicit public destination may use either documented response
// envelope. Never synthesise a plan from the prompt or ignore extra steps.
/** @type {Array<[string, RegExp]>} */
const navLabels = [
  ["catalog", /^(?:дополнени(?:е|я|й|ям|ю|ях)|каталог(?:у|е)?(?: дополнений)?)$/u],
  ["settings", /^(?:настройки|настройкам|параметры)$/u],
  ["controls", /^(?:управление|управлению)$/u],
  ["resources", /^(?:ресурсы|ресурсам)$/u],
  ["graphics", /^(?:графика|графику|графике)$/u],
];
function destination(phrase) {
  const match=/^(?:открой|открыть|зайди|перейди|покажи) (?:(?:в|на|к) )?(?:(?:раздел|разделу|вкладку) )?(.+)$/u.exec(phrase);
  return match && navLabels.find(([,pattern])=>pattern.test(match[1]))?.[0];
}
function navigationResult(raw, phrase, section, v2) {
  const checked=verifyReply(raw,phrase);
  const plan=verifyPlan(raw,phrase);
  if(checked?.kind==="clarify") return checked;
  const action=checked?.kind==="propose" ? checked.action :
    plan?.kind==="plan" && plan.steps.length===1 ? plan.steps[0] : null;
  if(action?.kind!=="open" || action.section!==section) return null;
  return v2 ? {kind:"plan",steps:[action]} : {kind:"propose",text:"Открыть раздел?",action};
}

export default {
  async fetch(request,env) {
    const path=new URL(request.url).pathname;
    if(path==="/v3/assistant") return publicPlanner(request,env);
    if(request.method==='GET'&&path==='/v1/quota') {
      return json({scope:'horizon-assistant',period:'day',status:'no_local_cap',providerQuota:'not_reported'});
    }
    if(request.method==='GET'&&(path==='/'||path==='/health')) {
      try {
        if(typeof env.AI?.run!=='function'||typeof env.RATE?.limit!=='function') return fallback('missing_binding',503);
        return json({status:'ready',assistantEnabled:env.ASSISTANT_ENABLED==='true'});
      } catch { return fallback('budget_unavailable',503); }
    }
    if(request.method!=='POST'||new URL(request.url).pathname!=='/v1/assistant') return fallback('not_found',404);
    if(env.ASSISTANT_ENABLED!=='true') return fallback('disabled',503);
    if(!/^application\/json(?:\s*;|$)/i.test(request.headers.get('content-type')||'')) return fallback('invalid',400);
    const input=await body(request);
    if(!keys(input,'version','consent','phrase')||![1,2].includes(input.version)) return fallback('invalid',400);
    if(input.consent!==true) return fallback('consent_required',403);
    const v2=input.version===2;
    const phrase=(v2 ? planPhrase : canonical)(input.phrase);
    if(!phrase||phrase!==input.phrase) return fallback('local_only',400);
    const ip=request.headers.get('CF-Connecting-IP');
    if(!ip) return fallback('unavailable',503);
    try {
      // The edge limiter uses the request address; it is not given to the model.
      if(!(await env.RATE.limit({key:ip})).success) return fallback('rate_limited',429);
      const target=destination(phrase);
      const guidance=target ? "Явный переход. Верни ровно один JSON для открытия раздела " + target +
        ". Формат: " + JSON.stringify(v2 ? {kind:"plan",steps:[{kind:"open",section:target}]} :
          {kind:"propose",text:"Открыть раздел?",action:{kind:"open",section:target}}) : null;
      const reply=await env.AI.run(MODEL,{messages:[
        {role:'system',content:guidance ?? (v2 ? PLAN_SYSTEM : SYSTEM) + (v2 ? '' :
          '\nПример для команды «открой настройки»: {"kind":"propose","text":"Открыть настройки?","action":{"kind":"open","section":"settings"}}. Это пример формата, не выполняй его для другой просьбы.')},
        {role:'user',content:phrase},
      ],max_completion_tokens:768,temperature:0.2,
        chat_template_kwargs:{enable_thinking:false},response_format:{type:'json_object'}});
      const verify=target ? raw=>navigationResult(raw,phrase,target,v2) : v2 ? verifyPlan : verifyReply;
      let result=null;
      for(const value of [reply?.choices?.[0]?.message?.content,reply?.response]) {
        const raw=(typeof value==='string' ? value : value && typeof value==='object' && !Array.isArray(value) ? JSON.stringify(value) : '').trim();
        const fenced=raw.match(/^```(?:json)?\s*\n([\s\S]*?)\n```$/iu);
        result=verify(fenced ? fenced[1].trim() : raw,phrase);
        if(result) break;
      }
      return result ? json(result) : fallback('invalid_model',503);
    } catch { return fallback('unavailable',503); }
  },
};

// Public-planner preview. A new endpoint, not a change to the v1/v2 contract.
// No user id, role, package name, chat contents, coordinates, URLs or live state.
const PUBLIC_WORDS = new Set("включи включить включай активируй вруби выключи выключить отключи отключить выключай убери поставь выставь установи задай выбери поменяй измени сделай подними снизь переключи нажми запусти начать стартуй открой зайди перейди покажи открыть хочу нужно пожалуйста мне promotion fps фпс кадры кадров частота частоту герц гц лимит режим рендер рендера рендеринг рендеринга масштаб разрешение процентов процент 50 65 75 100 60 120 гироскоп гироскопа кнопки hud экранные управление настройки ресурсы каталог дополнения дополнение играть игру игра админ панель админпанель админ-панель главную права раздел вкладку кнопка кнопку в на во к до и а затем потом сначала после этого если у меня есть доступ только не без нельзя как что зачем почему ли или вместо включен выключен сейчас уже вид оформление облик стиль помощника ассистента пиксельную пиксельного кошку кота ириску пса собаку бублика полярный маяк звезду шар сферу глазастика пушистика пиксельный стеклянную светящийся память памяти атласа атлас кэш кеш звуков звука мб 16 32 64 128 256".split(" "));
const PUBLIC_CAPABILITIES = {
  fps:["60","120"], render:["50","65","75","100"], gyro:["on","off"], hud:["on","off"],
  play:["start"], settings:["open"], controls:["open"], catalog:["open"], resources:["open"], admin:["open"], rights:["open"], appearance:["star","sphere","eyes","pet","calico","terrier","beacon"], atlas:["64","128","256"], audio:["16","32","64"]
};
const PUBLIC_SYSTEM = `Ты планируешь действия русского iOS-лаунчера по смыслу пользовательской речи.
Отдай JSON без Markdown. Единственные действия перечислены в карте ниже. fps — лимит кадров,
ProMotion — режим 120 Гц (выключение режима возвращает лимит 60). render — масштаб рендера в процентах.
gyro — переключатель гироскопа, hud — экранные кнопки, play — запуск игры. admin только открывает панель;
rights открывает вкладку «Права», не меняя ни чьи права; приложение проверит доступ. Ник для открытия панели не нужен.
appearance — только оформление помощника: calico кошка Ириска, terrier пёс Бублик, beacon Полярный маяк; star звезда, sphere шар, eyes Глазастик, pet Пушистик. atlas и audio задают память в МБ.
Для ясной команды: {"kind":"plan","steps":[{"kind":"capability","id":"<метка карты>","value":"<значение>","proof":"<точный непрерывный фрагмент запроса для этого шага>"}]}.
Сохраняй все шаги и порядок. У каждого шага отдельное основание в тексте; запрещено пропускать, переставлять, дублировать или выдумывать шаги.
Можно оставить межшаговые союзы между фрагментами. Если после старта игры просят вернуться к лаунчеру,
включи явно названные шаги в исходном порядке: приложение покажет границу выполнения перед запуском.
Для вопроса верни {"kind":"answer","text":"…"}; для отсутствующего значения или неподдерживаемой функции {"kind":"clarify","text":"…"}.
Не объявляй, что действие выполнено. Если только просят объяснить, ничего не меняй. Не придумывай состояние экрана или права.
Карта: ` + JSON.stringify(PUBLIC_CAPABILITIES);
const JOINERS = new Set("и а затем потом сначала после этого".split(" "));

export function verifyPublicPlan(result, phrase) {
  if (!result || typeof result !== "object" || Array.isArray(result)) return null;
  if((result.kind==="answer" || result.kind==="clarify") && keys(result,"kind","text") &&
     typeof result.text==="string" && result.text.length>0 && result.text.length<=440 &&
     !/[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]|:\/\/|www\.|@/iu.test(result.text)) return result;
  if(!keys(result,"kind","steps") || result.kind!=="plan" || !Array.isArray(result.steps) ||
     !result.steps.length || result.steps.length>8) return null;
  const words=phrase.split(" "); let i=0;
  if(words.some(t=>["не","без","нельзя","как","что","зачем","почему","ли","или","вместо","включен","выключен"].includes(t))) return null;
  for(const s of result.steps){
    if(!keys(s,"kind","id","value","proof") || s.kind!=="capability" || typeof s.id!=="string" ||
       !Object.hasOwn(PUBLIC_CAPABILITIES,s.id) || !PUBLIC_CAPABILITIES[s.id].includes(s.value) ||
       typeof s.proof!=="string" || !s.proof.length) return null;
    const span=s.proof.split(" ");
    while(i<words.length && JOINERS.has(words[i]) && words[i]!==span[0]) i++;
    if(span.some(w=>w!==words[i++])) return null;
  }
  return i===words.length ? result : null;
}

async function publicPlanner(request,env) {
  if(request.method!=="POST") return fallback("invalid_method",405);
  if(env.ASSISTANT_ENABLED!=="true") return fallback("disabled",503);
  if(!/^application\/json(?:\s*;|$)/i.test(request.headers.get("content-type")||"")) return fallback("invalid",400);
  const input=await body(request);
  if(!keys(input,"version","consent","phrase") || input.version!==3 || input.consent!==true ||
     typeof input.phrase!=="string" || new TextEncoder().encode(input.phrase).length>360 ||
     input.phrase.split(" ").length>40 || !input.phrase.split(" ").every(w=>PUBLIC_WORDS.has(w))) return fallback("invalid",400);
  const ip=request.headers.get("CF-Connecting-IP");
  if(!ip) return fallback("unavailable",503);
  try {
    if(!(await env.RATE.limit({key:ip})).success) return fallback("rate_limited",429);
    const reply=await env.AI.run(MODEL,{messages:[{role:"system",content:PUBLIC_SYSTEM},{role:"user",content:input.phrase}],
      max_completion_tokens:768,temperature:0.1,chat_template_kwargs:{enable_thinking:false},response_format:{type:"json_object"}});
    for(const obj of [reply?.choices?.[0]?.message?.content, reply?.response]){
      let v=obj;
      if(typeof v==="string"){
        if(v.length>4096) continue;
        try{v=JSON.parse(v.trim().replace(/^```(?:json)?\s*\n([\s\S]*?)\n```$/iu,"$1"));}catch{continue}
      }
      const result=verifyPublicPlan(v,input.phrase);
      if(result && new TextEncoder().encode(JSON.stringify(result)).length<=4096) return json(result);
    }
    return fallback("invalid_model",503);
  } catch { return fallback("unavailable",503); }
}
