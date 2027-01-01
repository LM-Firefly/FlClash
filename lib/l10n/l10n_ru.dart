// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'l10n.dart';

// ignore_for_file: type=lint

/// The translations for Russian (`ru`).
class AppLocalizationsRu extends AppLocalizations {
  AppLocalizationsRu([String locale = 'ru']) : super(locale);

  @override
  String get rule => 'Правило';

  @override
  String get rules => 'Правила';

  @override
  String get global => 'Глобальный';

  @override
  String get direct => 'Прямой';

  @override
  String get dashboard => 'Панель';

  @override
  String get proxies => 'Прокси';

  @override
  String get profile => 'Профиль';

  @override
  String get profiles => 'Профили';

  @override
  String get tools => 'Инструменты';

  @override
  String get logs => 'Логи';

  @override
  String get resources => 'Ресурсы';

  @override
  String get usageDay => 'День';

  @override
  String get usageWeek => 'Неделя';

  @override
  String get usageMonth => 'Месяц';

  @override
  String get usageToday => 'Сегодня';

  @override
  String get usageYesterday => 'Вчера';

  @override
  String get usageThisWeek => 'Эта неделя';

  @override
  String get usageLastWeek => 'Прошлая неделя';

  @override
  String get usageThisMonth => 'Этот месяц';

  @override
  String get usageLastMonth => 'Прошлый месяц';

  @override
  String get usagePrevious => 'Назад';

  @override
  String get usageNext => 'Вперёд';

  @override
  String get usageProxy => 'Прокси';

  @override
  String get usageApps => 'Приложения';

  @override
  String get usageDomains => 'Домены';

  @override
  String get usageNodes => 'Узлы';

  @override
  String usageAllDay(Object period) {
    return '$period, весь день';
  }

  @override
  String usageProxyShare(Object percent) {
    return 'Через прокси: $percent%';
  }

  @override
  String usageLargestShown(Object count) {
    return 'Показаны только $count с наибольшим расходом';
  }

  @override
  String usageFirstShown(Object count) {
    return 'Показаны только первые $count';
  }

  @override
  String get usageRatio => 'Доля';

  @override
  String get usageAllApps => 'Все приложения';

  @override
  String get usageAllDomains => 'Все домены';

  @override
  String get usageAllNodes => 'Все узлы';

  @override
  String get usageAppDetail => 'О приложении';

  @override
  String get usageDomainDetail => 'О домене';

  @override
  String get usageNodeDetail => 'Об узле';

  @override
  String get usageHosts => 'Имена хостов';

  @override
  String usageShare(Object percent) {
    return '$percent% от общего';
  }

  @override
  String get usageOff => 'Статистика трафика выключена';

  @override
  String get usageOffNotice => 'Новый трафик не записывается';

  @override
  String get usageOffDesc =>
      'Включите, чтобы учитывать трафик по доменам, узлам и т. д. Данные хранятся только на этом устройстве.';

  @override
  String get usageNotRecording => 'Не записывается';

  @override
  String get usageNoTraffic => 'Трафика пока нет';

  @override
  String get usageTodayNarrow => 'Сег.';

  @override
  String get trafficUsage => 'Статистика трафика';

  @override
  String get usageRecentDesc => 'Трафик за последние 7 дней';

  @override
  String get networkSpeed => 'Скорость сети';

  @override
  String get outboundMode => 'Режим исходящего трафика';

  @override
  String get proxyGroupsAfterProfile => 'Добавьте профиль';

  @override
  String get proxyGroupsNotInDirect => 'Не для прямого режима';

  @override
  String get shownAfterStart => 'Появятся после запуска';

  @override
  String get readFailed => 'Ошибка чтения';

  @override
  String get serviceStatus => 'Состояние сервисов';

  @override
  String get serviceRestricted => 'Доступ ограничен';

  @override
  String get serviceAvailable => 'Доступен';

  @override
  String get serviceUnavailable => 'Недоступен';

  @override
  String get serviceFailed => 'Ошибка проверки';

  @override
  String get serviceDisallowedIsp => 'Недопустимый провайдер';

  @override
  String get serviceBlocked => 'Заблокировано';

  @override
  String get serviceUnsupportedRegion => 'Регион не поддерживается';

  @override
  String get serviceOriginalsOnly => 'Только оригиналы';

  @override
  String get serviceComingSoon => 'Скоро появится';

  @override
  String get servicePending => 'Не проверено';

  @override
  String get serviceManage => 'Управление сервисами';

  @override
  String get serviceCheckAll => 'Проверить все';

  @override
  String get upload => 'Отдача';

  @override
  String get download => 'Загрузка';

  @override
  String get usedTraffic => 'Использованный трафик';

  @override
  String get totalTraffic => 'Общий трафик';

  @override
  String get expireTime => 'Срок действия';

  @override
  String get settings => 'Настройки';

  @override
  String get language => 'Язык';

  @override
  String get defaultText => 'По умолчанию';

  @override
  String get more => 'Ещё';

  @override
  String get other => 'Другое';

  @override
  String get about => 'О программе';

  @override
  String get en => 'Английский';

  @override
  String get es => 'Испанский';

  @override
  String get fr => 'Французский';

  @override
  String get ja => 'Японский';

  @override
  String get ko => 'Корейский';

  @override
  String get ru => 'Русский';

  @override
  String get zhCN => 'Упрощённый китайский';

  @override
  String get theme => 'Тема';

  @override
  String get extend => 'Расширение';

  @override
  String get runtimeConfig => 'Конфигурация выполнения';

  @override
  String get allowLan => 'Разрешить LAN';

  @override
  String get tun => 'TUN';

  @override
  String get tailscale => 'Tailscale';

  @override
  String get minimizeOnExit => 'Сворачивать при выходе';

  @override
  String get autoLaunch => 'Автозапуск';

  @override
  String get silentLaunch => 'Тихий запуск';

  @override
  String get autoRun => 'Автовключение';

  @override
  String get autoRunDesc =>
      'Автовключение запускает прокси при открытии приложения.';

  @override
  String get logcat => 'Захват логов';

  @override
  String get autoCheckUpdate => 'Автопроверка обновлений';

  @override
  String get updateChannel => 'Канал обновлений';

  @override
  String get updateChannelStable => 'Стабильный';

  @override
  String get updateChannelPre => 'Предварительный';

  @override
  String get checkCertificate => 'Проверять TLS-сертификаты';

  @override
  String get checkCertificateDesc =>
      'Без проверки TLS-сертификатов подписки и резервные копии уязвимы для атаки «человек посередине».';

  @override
  String get accessControl => 'Контроль доступа';

  @override
  String get edit => 'Редактировать';

  @override
  String get confirm => 'Подтвердить';

  @override
  String get update => 'Обновить';

  @override
  String get updatingProfiles => 'Обновление профилей';

  @override
  String get add => 'Добавить';

  @override
  String get save => 'Сохранить';

  @override
  String get delete => 'Удалить';

  @override
  String get seconds => 'секунд';

  @override
  String get qrcode => 'QR-код';

  @override
  String get qrcodeDesc => 'Сканируйте QR-код, чтобы получить профиль';

  @override
  String get url => 'URL';

  @override
  String get link => 'Ссылка';

  @override
  String get file => 'Файл';

  @override
  String get name => 'Название';

  @override
  String get profileNameNullValidationDesc => 'Введите название профиля';

  @override
  String get rename => 'Переименовать';

  @override
  String get profileUrlNullValidationDesc => 'Введите URL профиля';

  @override
  String get profileUrlInvalidValidationDesc =>
      'Введите корректный URL профиля';

  @override
  String get autoUpdate => 'Автообновление';

  @override
  String get autoUpdateInterval => 'Интервал автообновления';

  @override
  String get profileAutoUpdateIntervalNullValidationDesc =>
      'Введите интервал автообновления';

  @override
  String get profileAutoUpdateIntervalInvalidValidationDesc =>
      'Введите корректный интервал';

  @override
  String get themeMode => 'Режим темы';

  @override
  String get themeColor => 'Цвет темы';

  @override
  String get preview => 'Предпросмотр';

  @override
  String get auto => 'Авто';

  @override
  String get light => 'Светлая';

  @override
  String get dark => 'Тёмная';

  @override
  String get importFromLink => 'Импорт по ссылке';

  @override
  String get localImportPermissionDenied =>
      'Для доступа к локальной сети нужно разрешение «Устройства поблизости». Включите его в настройках приложения.';

  @override
  String get sendFromPhone => 'Отправить с телефона';

  @override
  String get sendFromPhoneTip =>
      'Отсканируйте код камерой телефона и вставьте ссылку на открывшейся странице. Оба устройства должны быть в одной сети.';

  @override
  String get sendFromPhoneNoNetwork =>
      'Это устройство не подключено к локальной сети';

  @override
  String get sendFromPhonePageTitle => 'Отправить ссылку в FlClash';

  @override
  String get sendFromPhonePageHint => 'Ссылка на подписку или ссылка на прокси';

  @override
  String get send => 'Отправить';

  @override
  String get sendFromPhonePageSent =>
      'Отправлено. Подтвердите импорт на другом устройстве.';

  @override
  String get sendFromPhoneConfirmTitle => 'Импортировать ссылку с телефона?';

  @override
  String get shareQrcodeTip =>
      'Отсканируйте в FlClash на другом устройстве для импорта.';

  @override
  String get qrcodeTooLongTip =>
      'Ссылка слишком длинная для QR-кода. Используйте «Копировать ссылку».';

  @override
  String get submit => 'Отправить';

  @override
  String createProfileFromUrlTip(Object url) {
    return 'Создать профиль по ссылке $url?';
  }

  @override
  String addModuleFromUrlTip(Object url) {
    return 'Добавить модуль по ссылке $url?';
  }

  @override
  String get create => 'Создать';

  @override
  String get pleaseUploadValidQrcode => 'Загрузите корректный QR-код';

  @override
  String get blacklistMode => 'Режим чёрного списка';

  @override
  String get whitelistMode => 'Режим белого списка';

  @override
  String get selectAll => 'Выбрать всё';

  @override
  String get cancelSelectAll => 'Снять выделение';

  @override
  String get appAccessControl => 'Контроль доступа приложений';

  @override
  String get accessControlAllowDesc =>
      'Через VPN проходят только выбранные приложения';

  @override
  String get accessControlNotAllowDesc =>
      'Выбранные приложения исключаются из VPN';

  @override
  String get accessControlDisabledDesc =>
      'Контроль доступа приложений отключён';

  @override
  String accessControlSelectedCount(num count) {
    return 'Выбрано: $count';
  }

  @override
  String selectedCount(num count) {
    return 'Выбрано: $count';
  }

  @override
  String get port => 'Порт';

  @override
  String get logLevel => 'Уровень логов';

  @override
  String get show => 'Показать';

  @override
  String get exit => 'Выход';

  @override
  String get systemProxy => 'Системный прокси';

  @override
  String systemProxyFailed(Object reason) {
    return 'Не удалось настроить системный прокси: $reason';
  }

  @override
  String get systemProxyNeedsAdmin =>
      'Системный прокси не изменён: нужен пароль администратора. Отключите это в разделе «Системные настройки» > «Конфиденциальность и безопасность» > «Дополнительно».';

  @override
  String get developerNoSystemChanges => 'Не изменяет системные настройки';

  @override
  String developerAppTitle(Object appName) {
    return '$appName Developer';
  }

  @override
  String get project => 'Проект';

  @override
  String get core => 'Ядро';

  @override
  String get ui => 'UI';

  @override
  String get tabAnimation => 'Анимация вкладок';

  @override
  String get desc =>
      'Многоплатформенный прокси-клиент на основе ядра Concord: простой и удобный, с открытым исходным кодом и без рекламы.';

  @override
  String get startVpn => 'Запуск VPN…';

  @override
  String get stopVpn => 'Остановка VPN…';

  @override
  String get compatible => 'Режим совместимости';

  @override
  String get notSelectedTip => 'Текущую группу прокси нельзя выбрать';

  @override
  String get changeProxyFailedTip =>
      'Не удалось переключить прокси; восстановлен предыдущий выбор';

  @override
  String get databaseWriteFailedTip =>
      'Не удалось сохранить изменение; оно отменено';

  @override
  String filesNotPutBack(Object details) {
    return 'Не удалось вернуть на место некоторые файлы. Стрелка указывает, где сохранён исходный файл.\n\n$details';
  }

  @override
  String get tip => 'Подсказка';

  @override
  String get account => 'Аккаунт';

  @override
  String get backup => 'Резервное копирование';

  @override
  String get backupSuccess => 'Резервная копия создана';

  @override
  String get address => 'Адрес';

  @override
  String get addressTip => 'Введите корректный адрес WebDAV';

  @override
  String get password => 'Пароль';

  @override
  String get authentication => 'Аутентификация';

  @override
  String get authenticationSystemProxyDesc =>
      'Пока включена аутентификация, системный прокси не применяется.';

  @override
  String get checkUpdate => 'Проверить обновления';

  @override
  String get discoverNewVersion => 'Доступна новая версия';

  @override
  String get checkUpdateError => 'У вас уже последняя версия';

  @override
  String get goDownload => 'Скачать';

  @override
  String get unknown => 'Неизвестно';

  @override
  String get search => 'Поиск';

  @override
  String get allowBypass => 'Разрешить приложениям обходить VPN';

  @override
  String get externalController => 'Внешний контроллер';

  @override
  String get externalControllerDesc => 'Внешний контроллер слушает порт 9090.';

  @override
  String get externalControllerSecret => 'Секрет внешнего контроллера';

  @override
  String get externalControllerCors => 'Разрешить кросс-доменный доступ';

  @override
  String get externalControllerCorsDesc =>
      'Веб-панели смогут подключаться с других сайтов.';

  @override
  String get app => 'Приложение';

  @override
  String get general => 'Общие';

  @override
  String get startupAndBackground => 'Запуск и фоновая работа';

  @override
  String get logsAndDiagnostics => 'Логи и диагностика';

  @override
  String get userAgent => 'User-Agent';

  @override
  String get unifiedDelay => 'Единая задержка';

  @override
  String get tcpConcurrent => 'Параллельный TCP';

  @override
  String get requests => 'Запросы';

  @override
  String get captureOverview => 'Обзор захвата';

  @override
  String get captureRecording => 'Запись';

  @override
  String get captureNotReady => 'Не готово';

  @override
  String get captureNeedsCertificate => 'Доверьте сертификату для HTTPS';

  @override
  String get captureNeedsHost => 'Добавьте хост, чтобы начать запись';

  @override
  String get captureNoHost => 'Нет хостов';

  @override
  String get captureTurnOn => 'Включить захват HTTP';

  @override
  String get captureTurnOnTip =>
      'Расшифровка HTTPS тоже включится. FlClash сможет читать всё, что отправляется на расшифровываемые узлы, включая cookie и пароли.';

  @override
  String get captureTurnOff => 'Выключить захват HTTP';

  @override
  String captureTurnOffTip(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Будет удалено $count записанного HTTP-запроса.',
      many: 'Будут удалены $count записанных HTTP-запросов.',
      few: 'Будут удалены $count записанных HTTP-запроса.',
      one: 'Будет удалён $count записанный HTTP-запрос.',
    );
    return '$_temp0';
  }

  @override
  String get captureLive => 'Активные';

  @override
  String get captureFailures => 'Ошибки связи';

  @override
  String get captureRetained => 'В журнале';

  @override
  String get captureThroughput => 'Скорость';

  @override
  String get captureQuality => 'Маршруты и качество';

  @override
  String captureRecent(Object count) {
    return 'Подключений: $count';
  }

  @override
  String get captureHttpMean => 'HTTP в среднем';

  @override
  String get captureDnsMean => 'DNS в среднем';

  @override
  String get captureHitRate => 'Из кэша';

  @override
  String get captureSuccessRate => 'Успех';

  @override
  String get captureHosts => 'Топ хостов';

  @override
  String get captureCount => 'Число';

  @override
  String get captureByCount => 'По числу';

  @override
  String get captureByTraffic => 'По трафику';

  @override
  String get captureBlocked => 'Блок';

  @override
  String get captureMixed => 'Несколько';

  @override
  String captureSamples(Object count) {
    return 'Последние HTTP-запросы ($count)';
  }

  @override
  String get recentRequests => 'Последние запросы';

  @override
  String get alwaysFindProcess => 'Всегда искать процесс';

  @override
  String get init => 'Инициализация';

  @override
  String get infiniteTime => 'Бессрочно';

  @override
  String get connections => 'Соединения';

  @override
  String get liveConnections => 'Активные соединения';

  @override
  String get speed => 'Скорость';

  @override
  String get closeActiveConnections => 'Закрыть все активные соединения';

  @override
  String closeActiveConnectionsTip(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Закрыть $count активного соединения?',
      many: 'Закрыть $count активных соединений?',
      few: 'Закрыть $count активных соединения?',
      one: 'Закрыть $count активное соединение?',
    );
    return '$_temp0 Текущие загрузки и звонки могут прерваться.';
  }

  @override
  String get connectionsAll => 'Все';

  @override
  String get connectionsActive => 'Активные';

  @override
  String get connectionsFailed => 'Сбои';

  @override
  String get connectionsDecrypted => 'Расшифрованные';

  @override
  String get connectionsUndecrypted => 'Не расшифровано';

  @override
  String get connectionsDecryptionFailed => 'Сбой расшифровки';

  @override
  String get connectionNoRequest => 'Нет запросов';

  @override
  String get mitmNoRequestTip =>
      'Соединение было расшифровано, но завершилось до того, как приложение отправило запрос. Возможно, приложение открыло его заранее или не допускает расшифровку. Если приложение работает неправильно, попробуйте исключить этот хост.';

  @override
  String get undecryptedMemory =>
      'Не хватало памяти, поэтому соединение передано без расшифровки.';

  @override
  String get undecryptedSessions =>
      'Достигнут предел одновременно расшифровываемых соединений, поэтому это соединение передано без расшифровки.';

  @override
  String get undecryptedUntrusted =>
      'Не использовался сертификат, которому доверяет это устройство, поэтому соединение не расшифровано.';

  @override
  String get undecryptedSilent =>
      'Вовремя не поступило достаточно данных, поэтому соединение передано без расшифровки.';

  @override
  String get undecryptedNotHttp =>
      'Не удалось распознать HTTPS или HTTP, которые можно расшифровать, поэтому соединение передано без расшифровки.';

  @override
  String get undecryptedProtocol =>
      'Приложение запросило только протоколы, которые нельзя расшифровать, поэтому соединение передано без изменений.';

  @override
  String get undecryptedUnlisted =>
      'Имени сервера, отправленного приложением, нет в списке хостов, поэтому соединение не расшифровано.';

  @override
  String get undecryptedCut =>
      'Рукопожатие с сервером не завершилось, поэтому соединение передано без расшифровки.';

  @override
  String get undecryptedUnaccepted =>
      'Сертификат или TLS сервера не прошли проверку, поэтому соединение передано без расшифровки.';

  @override
  String get undecryptedUnfinished =>
      'Рукопожатие с приложением не завершилось. Возможно, приложение не принимает сертификат, разорвало соединение или не ответило вовремя. Если приложение работает неправильно, попробуйте исключить этот хост.';

  @override
  String get undecryptedUnsigned =>
      'Не удалось создать сертификат для этого хоста, поэтому соединение закрыто.';

  @override
  String get undecryptedOther => 'Соединение не расшифровано.';

  @override
  String get connectionRuleGlobal => 'Глобальный режим';

  @override
  String get connectionRuleNone => 'Без правила';

  @override
  String get failureRefused => 'Отклонено';

  @override
  String get failureUnreachable => 'Недоступно';

  @override
  String get failureDns => 'Ошибка DNS';

  @override
  String get dnsNoSuchDomain => 'Домен не существует';

  @override
  String get dnsServerFailure => 'Сбой вышестоящего сервера';

  @override
  String get dnsRefused => 'Вышестоящий сервер отклонил запрос';

  @override
  String get dnsTimedOut => 'Время запроса истекло';

  @override
  String get dnsBlockedByRule => 'Заблокировано правилом';

  @override
  String get failureHandshake => 'Ошибка рукопожатия';

  @override
  String get failureOther => 'Другая ошибка';

  @override
  String get connectionClosed => 'Закрыто';

  @override
  String get timeline => 'Хронология';

  @override
  String get connectionInfo => 'Сведения';

  @override
  String get decryption => 'Расшифровка';

  @override
  String connectionRuleIndex(Object number) {
    return '№ $number';
  }

  @override
  String get lookup => 'Проверка';

  @override
  String get lookupHint => 'Домен, IP или URL';

  @override
  String get lookupIdle => 'Проверьте домен или IP';

  @override
  String get lookupIdleTip =>
      'Узнайте, какое правило сработает, через какой прокси пойдёт соединение и какие адреса будут получены';

  @override
  String get lookupNoRecent => 'Нет подходящих недавних запросов';

  @override
  String get lookupNoRecentTip => 'Проверить всё равно можно';

  @override
  String get lookupPaste => 'Вставить и проверить';

  @override
  String get lookupInvalid => 'Не удаётся проверить';

  @override
  String get lookupInvalidTip => 'Введите домен, IP или URL';

  @override
  String get lookupStoppedTip => 'Проверка доступна после запуска';

  @override
  String get lookupPending => 'Проверка';

  @override
  String get lookupRuleFailed => 'Не удалось проверить правила';

  @override
  String get lookupNoRule => 'Ни одно правило не сработало';

  @override
  String get lookupRulePosition => 'Позиция';

  @override
  String get lookupJudgedBy => 'Адрес для проверки правил';

  @override
  String get lookupRejected => 'Отклонено';

  @override
  String lookupUnknown(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count правил могут сработать раньше',
      few: '$count правила могут сработать раньше',
      one: '$count правило может сработать раньше',
    );
    return '$_temp0';
  }

  @override
  String lookupUnknownNeeds(Object needs) {
    return 'Зависит от: $needs';
  }

  @override
  String get lookupUnknownRules => 'Правила, которые могут сработать раньше';

  @override
  String get lookupUnknownTip =>
      'Эти правила стоят раньше, но проверить их можно только на реальном соединении. Результат предполагает, что ни одно из них не сработало.';

  @override
  String get lookupNeedProcess => 'приложение';

  @override
  String get lookupNeedSource => 'устройство-источник';

  @override
  String get lookupNeedInbound => 'входящее подключение';

  @override
  String get lookupNeedHttp => 'содержимое запроса';

  @override
  String get lookupNeedScript => 'результат скрипта';

  @override
  String get lookupNeedSeparator => ', ';

  @override
  String get lookupNoAddress => 'Нет адресов';

  @override
  String get handshake => 'Рукопожатие';

  @override
  String get now => 'Сейчас';

  @override
  String get mitmCertificateRefused => 'Клиент отклонил сертификат';

  @override
  String get connectionEndLocal => 'Закрыто локально';

  @override
  String get connectionEndRemote => 'Закрыто удалённой стороной';

  @override
  String get connectionEndFinished => 'Завершено';

  @override
  String get connectionEndReset => 'Сброшено';

  @override
  String get connectionEndCore => 'Закрыто ядром';

  @override
  String get fakeIpMapping => 'Сопоставление fake-ip';

  @override
  String get dnsFromHosts => 'Из hosts';

  @override
  String get condition => 'Условие';

  @override
  String get addCondition => 'Добавить условие';

  @override
  String get conditionField => 'Поле';

  @override
  String get conditionContains => 'Содержит';

  @override
  String get conditionEquals => 'Равно';

  @override
  String get conditionTip =>
      'Поиск понимает ту же запись, например host:github.com -app:chrome.';

  @override
  String get conditionNotContains => 'Не содержит';

  @override
  String get conditionNotEquals => 'Не равно';

  @override
  String get editCondition => 'Изменить условие';

  @override
  String conditionValuesIn(String field) {
    return '$field в списке';
  }

  @override
  String conditionShows(String count) {
    return 'Останется соединений: $count';
  }

  @override
  String get conditionRows => 'В строке — любое, строки — все';

  @override
  String get clearAll => 'Очистить всё';

  @override
  String get conditionOr => 'или';

  @override
  String get relatedConnections => 'Связанные соединения';

  @override
  String get upstream => 'Вышестоящий сервер';

  @override
  String get dnsQueryFields => 'Запрос';

  @override
  String dnsQueryAskedBy(String initiator) {
    return 'Запросил: $initiator';
  }

  @override
  String dnsConditionValuesIn(String field) {
    return '$field в списке';
  }

  @override
  String dnsConditionShows(String count) {
    return 'Останется запросов: $count';
  }

  @override
  String get connectionPath => 'Маршрут';

  @override
  String get processPath => 'Путь процесса';

  @override
  String get proxyNode => 'Узел';

  @override
  String get closingTime => 'Время закрытия';

  @override
  String processUid(int uid) {
    return 'UID $uid';
  }

  @override
  String get onlyThisApp => 'Только это приложение';

  @override
  String get onlyThisDomain => 'Только этот домен';

  @override
  String get hideThisHost => 'Скрыть этот хост';

  @override
  String get copySummary => 'Копировать сводку';

  @override
  String get copyDomain => 'Копировать домен';

  @override
  String get copyAnswers => 'Копировать ответы';

  @override
  String get viewHttp => 'Показать HTTP';

  @override
  String get inbound => 'Входящие';

  @override
  String get intranetIP => 'Внутренний IP';

  @override
  String get view => 'Просмотр';

  @override
  String get cut => 'Вырезать';

  @override
  String get copy => 'Копировать';

  @override
  String get clipboardWriteFailed =>
      'Не удалось скопировать в буфер обмена. Возможно, выделение слишком велико';

  @override
  String get paste => 'Вставить';

  @override
  String get testUrl => 'URL для теста';

  @override
  String get delayTestTimeout => 'Тайм-аут теста задержки';

  @override
  String get sync => 'Синхронизация';

  @override
  String get exclude => 'Скрыть из недавних задач';

  @override
  String get compact => 'Компактный';

  @override
  String get tab => 'Вкладки';

  @override
  String get list => 'Список';

  @override
  String get delay => 'Задержка';

  @override
  String get style => 'Стиль';

  @override
  String get size => 'Размер';

  @override
  String get sort => 'Сортировка';

  @override
  String get columns => 'Столбцы';

  @override
  String get proxyGroup => 'Группа прокси';

  @override
  String get go => 'Перейти';

  @override
  String get externalLink => 'Внешняя ссылка';

  @override
  String get otherContributors => 'Другие участники';

  @override
  String get appIconDesign => 'Дизайн значка приложения';

  @override
  String get autoCloseConnections => 'Автозакрытие соединений';

  @override
  String get onlyStatisticsProxy => 'Учитывать только трафик прокси';

  @override
  String get showNotificationStopAction => 'Кнопка остановки в уведомлении';

  @override
  String get pureBlackMode => 'Чисто чёрный режим';

  @override
  String get sidebar => 'Боковая панель';

  @override
  String get backgroundBlur => 'Размытие фона';

  @override
  String get filledIcons => 'Заполненные значки';

  @override
  String get dividedList => 'С разделителями';

  @override
  String get spacedList => 'С отступами';

  @override
  String get liquidGlass => 'Жидкое стекло';

  @override
  String get keepAliveIntervalDesc => 'Интервал TCP keep-alive';

  @override
  String get entries => ' записей';

  @override
  String get local => 'Локально';

  @override
  String get remote => 'Удалённо';

  @override
  String get mode => 'Режим';

  @override
  String get time => 'Время';

  @override
  String get source => 'Источник';

  @override
  String get action => 'Действие';

  @override
  String get intelligentSelected => 'Умный выбор';

  @override
  String get clipboardImport => 'Импорт из буфера обмена';

  @override
  String get clipboardNoPackageNames =>
      'В буфере обмена нет допустимых имён пакетов';

  @override
  String get clipboardExport => 'Экспорт в буфер обмена';

  @override
  String get layout => 'Макет';

  @override
  String get tight => 'Плотный';

  @override
  String get standard => 'Стандартный';

  @override
  String get ultra => 'Максимум';

  @override
  String get loose => 'Свободный';

  @override
  String get profilesSort => 'Сортировка профилей';

  @override
  String get start => 'Старт';

  @override
  String get runTime => 'Время работы';

  @override
  String get stop => 'Стоп';

  @override
  String get key => 'Ключ';

  @override
  String get value => 'Значение';

  @override
  String get options => 'Опции';

  @override
  String get enabled => 'Включено';

  @override
  String get disabled => 'Выключено';

  @override
  String get loopback => 'Снятие ограничения loopback для UWP';

  @override
  String get providers => 'Внешние ресурсы';

  @override
  String get proxyProviders => 'Провайдеры прокси';

  @override
  String get ruleProviders => 'Провайдеры правил';

  @override
  String get providerUrlTip => 'Поддерживаются только удалённые ресурсы';

  @override
  String get ruleSetEmptyTip => 'В наборе правил нет пригодных записей';

  @override
  String get downloadWithoutConfigTip =>
      'Текущий профиль не применён, поэтому загрузка пока невозможна. Сначала исправьте его или смените профиль';

  @override
  String get ruleSetInvalidTip => 'Этот файл не читается как набор правил';

  @override
  String get subscriptionInfo => 'Информация о подписке';

  @override
  String get server => 'Сервер';

  @override
  String get ntpInterval => 'Интервал синхронизации (минуты)';

  @override
  String get dialerProxy => 'Прокси для подключения';

  @override
  String get writeToSystem => 'Записывать в систему';

  @override
  String get writeToSystemDesc =>
      '«Записывать в систему» не действует на Android.';

  @override
  String get sniffer => 'Сниффер';

  @override
  String get overrideDestination => 'Подменять адрес назначения';

  @override
  String get forceDnsMapping => 'Принудительно для DNS-сопоставлений';

  @override
  String get parsePureIp => 'Разбирать чистые IP';

  @override
  String get forceDomain => 'Принудительные домены';

  @override
  String get forceDomainDesc =>
      'Из соединений, у которых уже есть домен, анализируются только соединения с принудительными доменами.';

  @override
  String get skipDomain => 'Пропускаемые домены';

  @override
  String get skipSrcAddress => 'Пропускаемые адреса источника';

  @override
  String get skipDstAddress => 'Пропускаемые адреса назначения';

  @override
  String get sniffProtocols => 'Протоколы';

  @override
  String get ports => 'Порты';

  @override
  String get overrideEntries => 'Переопределяемые параметры';

  @override
  String get addOverrideEntry => 'Добавить параметр';

  @override
  String get dnsOverrideDesc =>
      'Добавленные параметры заменяют DNS профилей из URL и файлов.';

  @override
  String get settingEntries => 'параметры';

  @override
  String get addSettingEntry => 'Добавить параметр';

  @override
  String get profileSettingsDesc =>
      'Не добавленные параметры используют значения по умолчанию.';

  @override
  String get healthCheck => 'Проверка состояния';

  @override
  String get discardChanges => 'Отменить изменения?';

  @override
  String get quickEdit => 'Быстрое редактирование';

  @override
  String get status => 'Статус';

  @override
  String get statusDesc =>
      'Пока выключено, действуют встроенные настройки DNS, а настройки ниже не применяются.';

  @override
  String get respectRules => 'Соблюдать правила';

  @override
  String get respectRulesDesc =>
      'Для «Соблюдать правила» нужен Proxy Server Nameserver.';

  @override
  String get dnsMode => 'Режим DNS';

  @override
  String get fakeipRange => 'Диапазон Fake-IP';

  @override
  String get fakeipFilter => 'Фильтр Fake-IP';

  @override
  String get useHosts => 'Использовать hosts';

  @override
  String get useSystemHosts => 'Использовать системный hosts';

  @override
  String get fallbackFilter => 'Фильтр fallback';

  @override
  String get domain => 'Домен';

  @override
  String get listenRoutingMark => 'Метка маршрутизации';

  @override
  String get listenRoutingMarkDesc =>
      'Метка маршрутизации действует только в Linux.';

  @override
  String get ipv6Timeout => 'Тайм-аут IPv6 (мс)';

  @override
  String get cacheAlgorithm => 'Алгоритм кэша';

  @override
  String get cacheMaxSize => 'Размер кэша';

  @override
  String get fakeipRange6 => 'Диапазон Fake-IP (IPv6)';

  @override
  String get fakeipFilterMode => 'Режим фильтра Fake-IP';

  @override
  String get fakeipTtl => 'TTL Fake-IP';

  @override
  String get reset => 'Сброс';

  @override
  String get actionView => 'Показать/Скрыть';

  @override
  String get actionStart => 'Старт/Стоп';

  @override
  String get actionMode => 'Переключить режим';

  @override
  String get actionProxy => 'Системный прокси';

  @override
  String get actionTun => 'TUN';

  @override
  String get actionRuleMode => 'Режим правил';

  @override
  String get actionGlobalMode => 'Глобальный режим';

  @override
  String get actionDirectMode => 'Прямой режим';

  @override
  String get actionDelayTest => 'Проверить все задержки';

  @override
  String get actionUpdateProfiles => 'Обновить профили';

  @override
  String get disclaimer => 'Отказ от ответственности';

  @override
  String get disclaimerDesc =>
      'Перед использованием FlClash («Программа») внимательно прочитайте это заявление и убедитесь, что понимаете его. Нажимая «Согласен», вы подтверждаете, что прочитали и поняли изложенное ниже. Если не хотите продолжать, нажмите «Выход».';

  @override
  String get disclaimerSoftwareTitle => 'Характер программы';

  @override
  String get disclaimerSoftwareContent =>
      'Программа — это клиент сетевого прокси с открытым исходным кодом на основе ядра Concord. Она предоставляет только локальные инструменты: управление конфигурациями, маршрутизацию по правилам и пересылку трафика.';

  @override
  String get disclaimerNoServiceStatement =>
      'Сама Программа не предоставляет прокси-серверы, узлы, подписки или услуги доступа к сети и не состоит в партнёрских, агентских или гарантийных отношениях с поставщиками таких услуг.';

  @override
  String get disclaimerUsageTitle => 'Об использовании';

  @override
  String get disclaimerUsageContent =>
      'Любая коммерческая деятельность с использованием Программы, включая платное распространение, продажу в комплекте или использование в составе коммерческого сервиса, не связана с разработчиками Программы, которые её не одобряют, не поддерживают и не гарантируют.\n\nВы сами отвечаете за соблюдение законов страны или региона, где находитесь, и несёте последствия любого незаконного использования Программы.';

  @override
  String get disclaimerResponsibilityTitle => 'Ваша ответственность';

  @override
  String get disclaimerResponsibilityContent =>
      'Вы самостоятельно убеждаетесь, что использование Программы законно в вашей стране или регионе, и единолично несёте юридическую ответственность за все действия с ней и их последствия.\n\nПодписки, узлы и конфигурации, которые вы импортируете, выбираете вы сами. Законность их источника, безопасность содержимого и надёжность сервиса — вопрос между вами и их поставщиками.';

  @override
  String get disclaimerThirdPartyTitle => 'Сторонний контент';

  @override
  String get disclaimerThirdPartyContent =>
      'Ссылки на подписки, файлы конфигурации, наборы правил, скрипты, внешние ресурсы и внешние ссылки предоставляются третьими лицами. Разработчики не могут проверять и не проверяют их законность, точность, безопасность и доступность и не дают на них никаких гарантий.\n\nУтечка данных, финансовые потери, блокировка аккаунта или иной ущерб, вызванные сторонним контентом, урегулируются между вами и третьим лицом; разработчики не несут за это никакой ответственности.';

  @override
  String get disclaimerWarrantyTitle => 'Отсутствие гарантий';

  @override
  String get disclaimerWarrantyContent =>
      'Программа предоставляется «как есть» и «по мере доступности», без каких-либо явных или подразумеваемых гарантий, включая, помимо прочего, гарантии товарной пригодности, пригодности для определённой цели, ненарушения прав, бесперебойной работы, отсутствия ошибок и уязвимостей.\n\nРазработчики не гарантируют, что Программа будет соответствовать вашим потребностям или работать без сбоев и ошибок.';

  @override
  String get disclaimerLiabilityTitle => 'Ограничение ответственности';

  @override
  String get disclaimerLiabilityContent =>
      'В максимальной степени, допустимой применимым законодательством, ни разработчики, ни участники проекта не несут ответственности за любой прямой, косвенный, случайный, особый, штрафной или последующий ущерб, возникший в результате использования или невозможности использования Программы, включая, помимо прочего, потерю данных, повреждение устройства, сбои сети, прерывание деятельности, упущенную выгоду или связанные с этим правовые споры, даже если они были предупреждены о возможности такого ущерба.';

  @override
  String get disclaimerPrivacyTitle => 'Сбор данных и конфиденциальность';

  @override
  String get disclaimerPrivacyContent =>
      'Программа не собирает и не отправляет адреса ваших подписок, сведения об узлах, содержимое конфигураций, посещённые сайты, записи о подключениях, содержимое трафика и журналы. Эти данные хранятся только на вашем устройстве, и у разработчиков нет к ним доступа.\n\nПрограмма обращается к сети только при использовании соответствующих функций, например загружает указанный вами адрес подписки при обновлении профиля или обращается к GitHub при проверке обновлений.\n\nПрограмма не содержит никаких сервисов статистики или отчётов о сбоях ни на одной платформе.';

  @override
  String get disclaimerLicenseTitle => 'Лицензия с открытым исходным кодом';

  @override
  String get disclaimerLicenseContent =>
      'Программа распространяется с открытым исходным кодом по лицензии GPL-3.0. По этой лицензии вы можете запускать, изучать, изменять и распространять её; распространяя Программу или её изменённую версию, вы должны также предоставить исходный код по GPL-3.0 и сохранить исходные уведомления об авторских правах.\n\nСторонние компоненты Программы, включая ядро Concord, распространяются по своим лицензиям. Исходные авторы не отвечают за проблемы версий, изменённых или распространяемых другими.';

  @override
  String get disclaimerChangesTitle => 'Изменения заявления';

  @override
  String get disclaimerChangesContent =>
      'Это заявление может меняться в следующих версиях; к каждой версии относится заявление, поставляемое с ней.';

  @override
  String get disclaimerAcceptTitle => 'Связь с открытой лицензией';

  @override
  String get disclaimerAcceptContent =>
      'Это заявление описывает характер, риски и ответственность при использовании Программы. Оно не является дополнительным условием к GPL-3.0 и не ограничивает никаких прав, которые даёт вам эта лицензия, включая право запускать, копировать, изменять и распространять Программу. При расхождении действует GPL-3.0.';

  @override
  String get disclaimerRestateTitle => 'Повторите заявление';

  @override
  String get disclaimerRestateTip =>
      'Чтобы подтвердить, что вы ознакомились с ним, полностью введите следующее заявление в поле ниже:';

  @override
  String get disclaimerRestateHint => 'Введите заявление выше';

  @override
  String get disclaimerRestateMismatch => 'Не совпадает с текстом заявления';

  @override
  String get disclaimerAcknowledgeTitle => 'Подтвердите заявление';

  @override
  String get disclaimerAcknowledgeTip =>
      'Чтобы подтвердить, что вы ознакомились с ним, прочитайте следующее заявление и отметьте пункт ниже:';

  @override
  String get disclaimerAcknowledgeLabel =>
      'Я прочитал(а) и понимаю это заявление';

  @override
  String get agree => 'Согласен';

  @override
  String get hotkeyManagement => 'Горячие клавиши';

  @override
  String get hotkeyDesc =>
      'Нажмите на действие, чтобы записать сочетание клавиш. Оно работает, даже когда окно скрыто.';

  @override
  String get hotkeyNotSet => 'Не задано';

  @override
  String get pressKeyboard => 'Нажмите сочетание клавиш';

  @override
  String hotkeyNeedsModifier(Object modifiers) {
    return 'Добавьте хотя бы одну из клавиш: $modifiers';
  }

  @override
  String hotkeyConflictWith(Object action) {
    return 'Уже используется для «$action». При сохранении будет перенесено сюда.';
  }

  @override
  String get hotkeyUnavailable =>
      'Не зарегистрировано: сочетание может быть занято другим приложением';

  @override
  String get remove => 'Убрать';

  @override
  String get noNetwork => 'Нет сети';

  @override
  String get exportLogs => 'Экспорт логов';

  @override
  String get exportSuccess => 'Экспорт выполнен';

  @override
  String get iconStyle => 'Стиль значков';

  @override
  String get iconStyleFilled => 'С подложкой';

  @override
  String get iconStylePlain => 'Без подложки';

  @override
  String get iconStyleHidden => 'Скрыто';

  @override
  String get filter => 'Фильтр';

  @override
  String get hideTimeoutProxies => 'Скрывать прокси с таймаутом';

  @override
  String get network => 'Сеть';

  @override
  String get bypassDomain => 'Исключённые домены';

  @override
  String get pacMode => 'Режим PAC';

  @override
  String get pacScript => 'Скрипт PAC';

  @override
  String get bypassDomainDesc =>
      'Исключённые домены действуют только при включённом системном прокси.';

  @override
  String get bypassLocalWindowsOnly => 'Только Windows: имена хостов без точки';

  @override
  String get resetTip => 'Вы уверены, что хотите выполнить сброс?';

  @override
  String get icon => 'Значок';

  @override
  String get noData => 'Нет данных';

  @override
  String get fontFamily => 'Шрифт';

  @override
  String get installedFonts => 'Установленные шрифты';

  @override
  String get toggle => 'Переключить';

  @override
  String get system => 'Система';

  @override
  String get routeAddress => 'Адреса маршрутов';

  @override
  String get interfaceNameMode => 'Исходящий интерфейс';

  @override
  String get interfaceNameModeClear => 'Очистить';

  @override
  String get interfaceNameModeFollow => 'Как в конфигурации';

  @override
  String get interfaceNameModeCustom => 'Вручную';

  @override
  String get interfaceName => 'Имя интерфейса';

  @override
  String get copyEnvVar => 'Копировать переменные окружения';

  @override
  String get memoryCardSettings => 'Настройки карточки памяти';

  @override
  String get memoryDistribution => 'Распределение';

  @override
  String get memoryTrend => 'Динамика';

  @override
  String secondsAgoShort(Object count) {
    return '$count с назад';
  }

  @override
  String get memoryInfo => 'Память';

  @override
  String get total => 'Всего';

  @override
  String get releaseMemory => 'Освободить память';

  @override
  String get memoryCoreNotRunning => 'Ядро не запущено';

  @override
  String get memoryStale =>
      'Не удалось обновить данные. Показаны предыдущие значения.';

  @override
  String get memoryBody => 'Пул тел MITM';

  @override
  String get memoryCapture => 'Записи захвата';

  @override
  String get memoryQuickJs => 'Квота QuickJS';

  @override
  String get memoryJq => 'Деревья разбора jq';

  @override
  String get memoryUdpFlows => 'Потоки UDP';

  @override
  String get memoryDns => 'Основной кеш DNS';

  @override
  String get memoryRules => 'Основная таблица правил';

  @override
  String get memoryProgramEstimated => 'Программа правил с таблицей';

  @override
  String get memoryProviderCount => 'Число наборов правил';

  @override
  String get memoryProviderEstimated => 'Наборы правил (оценка)';

  @override
  String get memoryCachedLeafCount => 'Конечные сертификаты в кеше';

  @override
  String get memoryCachedLeafDer => 'Сертификаты (DER)';

  @override
  String get memoryRecordEstimated => 'Записи соединений (оценка)';

  @override
  String get memoryUdpStateEstimated => 'Состояние UDP (оценка)';

  @override
  String get memoryCacheEntries => 'Записи кеша DNS';

  @override
  String get memoryCacheStorageEstimated => 'Кеш DNS (оценка)';

  @override
  String get memoryFakeIpV4 => 'Fake-IP (IPv4)';

  @override
  String get memoryFakeIpV6 => 'Fake-IP (IPv6)';

  @override
  String get memoryFakeIpStorageEstimated => 'Хранилище Fake-IP (оценка)';

  @override
  String get memoryIpSource => 'Размер источника GeoIP';

  @override
  String get memoryAsnSource => 'Размер источника ASN';

  @override
  String get memorySiteEstimated => 'GeoSite (оценка)';

  @override
  String get memorySiteCount => 'Наборы GeoSite';

  @override
  String get memoryRssAnon => 'Анонимная RSS';

  @override
  String get memoryRssFile => 'Файловая RSS';

  @override
  String get memoryRssShmem => 'RSS общей памяти';

  @override
  String get memoryPhysicalFootprint => 'Физическая память';

  @override
  String get memoryPrivateCommit => 'Частная выделенная память';

  @override
  String get memoryNativeHeapInUse => 'Занято в нативной куче';

  @override
  String get memoryNativeHeapReserved => 'Резерв нативной кучи';

  @override
  String get memoryProcess => 'Память процесса';

  @override
  String get memoryBuffers => 'Свободные общие буферы';

  @override
  String get memoryJsSlots => 'Слоты QuickJS';

  @override
  String get memoryJqSlots => 'Слоты jq';

  @override
  String get memoryNat => 'Слоты NAT';

  @override
  String get memoryRuleCount => 'Основные правила';

  @override
  String get memoryDiagnostics => 'Диагностика';

  @override
  String get memoryScriptNetwork => 'Скрипты и сеть';

  @override
  String get memoryEstimateDesc =>
      'Оценка; может отличаться от данных системы.';

  @override
  String get memoryReleased => 'Запрошено освобождение памяти';

  @override
  String memoryReleasedSize(Object size) {
    return 'Использование памяти снизилось на $size';
  }

  @override
  String get releaseMemoryFailed => 'Не удалось освободить память';

  @override
  String get dialog => 'Диалог';

  @override
  String get cancel => 'Отмена';

  @override
  String get fileIsUpdate => 'Файл изменён. Сохранить изменения?';

  @override
  String get profileHasUpdate => 'Профиль изменён. Отключить автообновление?';

  @override
  String get hasCacheChange => 'Кэшировать изменения?';

  @override
  String get copySuccess => 'Скопировано';

  @override
  String get copyLink => 'Копировать ссылку';

  @override
  String get exportFile => 'Экспорт файла';

  @override
  String get settingsDamaged =>
      'Настройки повреждены. Сброс удалит их все; профили, правила и скрипты сохранятся. Без сброса приложение закроется.';

  @override
  String get settingsDamagedWithProfiles =>
      'Настройки повреждены. Сброс удалит их все вместе с профилями. Без сброса приложение закроется.';

  @override
  String get settingsNotSaved => 'Настройки не сохранены';

  @override
  String get detectionTip => 'Использует сторонний API; только для справки';

  @override
  String get listen => 'Прослушивание';

  @override
  String get undo => 'Отменить';

  @override
  String get redo => 'Повторить';

  @override
  String get lineWrap => 'Перенос строк';

  @override
  String get none => 'Нет';

  @override
  String get addRule => 'Добавить правило';

  @override
  String get content => 'Содержимое';

  @override
  String get ruleTarget => 'Цель правила';

  @override
  String get exitDefault => 'По умолчанию';

  @override
  String get customExit => 'Свой выход';

  @override
  String get existingExits => 'Существующие выходы';

  @override
  String get inputExitName => 'Введите название выхода';

  @override
  String get scriptFailed => 'Не удалось выполнить скрипт';

  @override
  String get noResolve => 'Не разрешать IP';

  @override
  String get saveChanges => 'Сохранить изменения?';

  @override
  String get applyNow => 'Применить';

  @override
  String get applied => 'Применено';

  @override
  String get cannotImport => 'Невозможно импортировать';

  @override
  String get cannotSave => 'Не удалось сохранить';

  @override
  String get navigationBarStyle => 'Нижняя панель';

  @override
  String get floating => 'Плавающая';

  @override
  String get docked => 'Закреплённая';

  @override
  String get slide => 'Сдвиг';

  @override
  String get fade => 'Растворение';

  @override
  String get pureBlack => 'Чисто чёрный';

  @override
  String get customColor => 'Свой цвет';

  @override
  String get colorStyle => 'Стиль палитры';

  @override
  String get grid => 'Сетка';

  @override
  String get spectrum => 'Спектр';

  @override
  String get sliders => 'Ползунки';

  @override
  String get hue => 'Оттенок';

  @override
  String get saturation => 'Насыщенность';

  @override
  String get brightness => 'Яркость';

  @override
  String get hex => 'Hex';

  @override
  String get monochromeScheme => 'Монохром';

  @override
  String get vividStyle => 'Яркий';

  @override
  String get tintedStyle => 'Тонированный';

  @override
  String get softStyle => 'Мягкий';

  @override
  String get developerMode => 'Режим разработчика';

  @override
  String get developerModeEnableTip => 'Режим разработчика включён.';

  @override
  String get messageTest => 'Тест сообщения';

  @override
  String get messageTestTip => 'Это сообщение.';

  @override
  String get crashTest => 'Тест сбоя';

  @override
  String get crashDetected => 'Обнаружен сбой';

  @override
  String crashDetectedTip(Object name) {
    return 'Приложение два раза подряд не смогло завершить запуск, поэтому профиль $name снят с выбора. Вы можете выбрать его снова.';
  }

  @override
  String get launchInterrupted => 'Запуск не завершён';

  @override
  String get launchInterruptedTip =>
      'В прошлый раз приложение неожиданно завершилось во время запуска, поэтому автоматическая настройка пропущена. Её можно запустить вручную.';

  @override
  String get clearData => 'Очистить данные';

  @override
  String get textScale => 'Масштаб текста';

  @override
  String get textScalePreview => 'Так будет выглядеть текст в приложении';

  @override
  String get followSystem => 'Как в системе';

  @override
  String get internet => 'Интернет';

  @override
  String get systemApp => 'Системные приложения';

  @override
  String get noNetworkApp => 'Приложения без сети';

  @override
  String get logsTest => 'Тест логов';

  @override
  String emptyTip(Object label) {
    return 'Поле «$label» не может быть пустым';
  }

  @override
  String urlTip(Object label) {
    return 'Значение «$label» должно быть URL';
  }

  @override
  String get invalidLinkTip =>
      'Это не ссылка на подписку и не ссылка на прокси';

  @override
  String numberTip(Object label) {
    return 'Значение «$label» должно быть числом';
  }

  @override
  String numberRangeTip(Object label, Object min, Object max) {
    return 'Значение «$label» должно быть от $min до $max';
  }

  @override
  String get interval => 'Интервал';

  @override
  String existsTip(Object label) {
    return '«$label» уже существует';
  }

  @override
  String maxLengthTip(Object label, Object max) {
    return '«$label» — не более $max символов';
  }

  @override
  String get singleImport => 'По одному';

  @override
  String get batchImport => 'Массовый импорт';

  @override
  String get batchUrlInputTip => 'По одному URL на строку';

  @override
  String get batchLinkInputTip => 'По одной ссылке на строку';

  @override
  String batchPreviewTip(Object count, Object skipped) {
    return 'Будет добавлено: $count, пропущено (уже есть): $skipped';
  }

  @override
  String lineIssueTip(Object line, Object message) {
    return 'Строка $line: $message';
  }

  @override
  String singleValueTip(Object label) {
    return '«$label» — только одно значение';
  }

  @override
  String deleteTip(Object label) {
    return 'Вы уверены, что хотите удалить «$label»?';
  }

  @override
  String deleteMultipTip(Object label) {
    return 'Вы уверены, что хотите удалить выбранные элементы ($label)?';
  }

  @override
  String nullTip(Object label) {
    return 'Пока нет: $label';
  }

  @override
  String get script => 'Скрипт';

  @override
  String get color => 'Цвет';

  @override
  String get unnamed => 'Без названия';

  @override
  String get pleaseEnterScriptName => 'Введите название скрипта';

  @override
  String get mixedPort => 'Смешанный порт';

  @override
  String get socksPort => 'Порт SOCKS';

  @override
  String get redirPort => 'Порт Redir';

  @override
  String get tproxyPort => 'Порт TProxy';

  @override
  String portTip(Object label) {
    return 'Значение «$label» должно быть от 1024 до 49151';
  }

  @override
  String get portConflictTip => 'Введите другой порт';

  @override
  String get import => 'Импорт';

  @override
  String get importFile => 'Импорт из файла';

  @override
  String get importUrl => 'Импорт по URL';

  @override
  String get startFromScratch => 'С нуля';

  @override
  String details(Object label) {
    return 'Сведения: $label';
  }

  @override
  String get creationTime => 'Время создания';

  @override
  String get process => 'Процесс';

  @override
  String get host => 'Хост';

  @override
  String get destination => 'Назначение';

  @override
  String get destinationGeoIP => 'GeoIP назначения';

  @override
  String get destinationIPASN => 'ASN IP назначения';

  @override
  String get specialProxy => 'Специальный прокси';

  @override
  String get specialRules => 'Специальные правила';

  @override
  String get remoteDestination => 'Удалённое назначение';

  @override
  String get networkType => 'Тип сети';

  @override
  String get proxyChains => 'Цепочка прокси';

  @override
  String get log => 'Лог';

  @override
  String get connection => 'Соединение';

  @override
  String get request => 'Запрос';

  @override
  String get connected => 'Подключено';

  @override
  String get disconnected => 'Отключено';

  @override
  String get connecting => 'Подключение…';

  @override
  String get dnsHijacking => 'Перехват DNS';

  @override
  String get appendSystemDns => 'Добавлять системный DNS';

  @override
  String get editRule => 'Редактировать правило';

  @override
  String get addedRules => 'Добавленные правила';

  @override
  String get addedRulesAfterScript => 'Перед правилами профиля';

  @override
  String get globalRules => 'Глобальные правила';

  @override
  String get quickActions => 'Быстрые действия';

  @override
  String get rulePresetBlockQuic => 'Блокировать QUIC';

  @override
  String get rulePresetBlockStun => 'Блокировать STUN';

  @override
  String get rulePresetBlockDot => 'Блокировать DNS over TLS';

  @override
  String get rulePresetBlockLoopback => 'Защита от петли прокси';

  @override
  String get rulePresetSystemServicesDirect => 'Apple и Microsoft напрямую';

  @override
  String get rulePresetBittorrentDirect => 'BitTorrent напрямую';

  @override
  String get rulePresetLanDirect => 'Локальная сеть напрямую';

  @override
  String get extendScript => 'Скрипт расширения';

  @override
  String get confirmForceCrashCore =>
      'Вы уверены, что хотите принудительно завершить ядро со сбоем?';

  @override
  String get confirmClearAllData =>
      'Вы уверены, что хотите удалить все данные?';

  @override
  String get loading => 'Загрузка…';

  @override
  String yearsAgo(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count года назад',
      many: '$count лет назад',
      few: '$count года назад',
      one: '$count год назад',
    );
    return '$_temp0';
  }

  @override
  String monthsAgo(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count месяца назад',
      many: '$count месяцев назад',
      few: '$count месяца назад',
      one: '$count месяц назад',
    );
    return '$_temp0';
  }

  @override
  String weeksAgo(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count недели назад',
      many: '$count недель назад',
      few: '$count недели назад',
      one: '$count неделю назад',
    );
    return '$_temp0';
  }

  @override
  String daysAgo(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count дня назад',
      many: '$count дней назад',
      few: '$count дня назад',
      one: '$count день назад',
    );
    return '$_temp0';
  }

  @override
  String hoursAgo(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count часа назад',
      many: '$count часов назад',
      few: '$count часа назад',
      one: '$count час назад',
    );
    return '$_temp0';
  }

  @override
  String minutesAgo(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count минуты назад',
      many: '$count минут назад',
      few: '$count минуты назад',
      one: '$count минуту назад',
    );
    return '$_temp0';
  }

  @override
  String get justNow => 'Только что';

  @override
  String yearsAgoShort(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count г. назад',
      many: '$count л. назад',
      few: '$count г. назад',
      one: '$count г. назад',
    );
    return '$_temp0';
  }

  @override
  String monthsAgoShort(num count) {
    return '$count мес. назад';
  }

  @override
  String daysAgoShort(num count) {
    return '$count дн. назад';
  }

  @override
  String hoursAgoShort(num count) {
    return '$count ч назад';
  }

  @override
  String minutesAgoShort(num count) {
    return '$count мин назад';
  }

  @override
  String get noLongerRemind => 'Больше не напоминать';

  @override
  String get turnOn => 'Включить';

  @override
  String get turnOff => 'Выключить';

  @override
  String get vpnConfigChangeDetected =>
      'Настройки VPN изменены. Нажмите, чтобы перезапустить';

  @override
  String get restart => 'Перезапустить';

  @override
  String get speedStatistics => 'Статистика скорости';

  @override
  String get resetPageChangesTip =>
      'На этой странице есть изменения. Вы уверены, что хотите выполнить сброс?';

  @override
  String get customProfile => 'Пользовательский';

  @override
  String get unknownNetworkError => 'Неизвестная сетевая ошибка';

  @override
  String get backupFromNewerVersion =>
      'Резервная копия создана более новой версией приложения. Обновите приложение перед восстановлением';

  @override
  String get backupUnreadable =>
      'Часть резервной копии не читается, поэтому восстановить её нельзя';

  @override
  String get networkTimeoutError =>
      'Время ожидания запроса истекло. Проверьте сеть или прокси и повторите попытку';

  @override
  String get networkHostLookupError =>
      'Не удалось определить адрес сервера. Проверьте правильность URL и работу DNS';

  @override
  String get monochromeIcon => 'Монохромный значок';

  @override
  String get networkConnectionError =>
      'Не удалось подключиться к серверу. Проверьте подключение к сети или настройки прокси';

  @override
  String get networkTlsError =>
      'Не удалось установить защищённое соединение. Сертификат сервера может быть недействителен, или соединение перехватывается';

  @override
  String get networkTlsUnsupportedError =>
      'Шифрование сервера слишком старое для защищённого соединения';

  @override
  String networkAccessDeniedError(Object code) {
    return 'Сервер запретил доступ (HTTP $code). Возможно, ссылка устарела или учётные данные неверны';
  }

  @override
  String networkNotFoundError(Object code) {
    return 'По этому адресу ничего не найдено (HTTP $code). Проверьте правильность URL';
  }

  @override
  String get networkRateLimitedError =>
      'Слишком много запросов (HTTP 429). Подождите немного и повторите попытку';

  @override
  String networkServerError(Object code) {
    return 'На сервере произошла ошибка (HTTP $code). Повторите попытку позже';
  }

  @override
  String networkBadResponseError(Object code) {
    return 'Сервер отклонил запрос (HTTP $code)';
  }

  @override
  String networkRequestFailed(Object detail) {
    return 'Сетевой запрос не выполнен: $detail';
  }

  @override
  String get invalidBackupFile => 'Недопустимый файл резервной копии';

  @override
  String get backupFileUnreadable => 'Не удалось прочитать этот файл';

  @override
  String backupTooManyFiles(Object count) {
    return 'Резервная копия превышает лимит в $count файлов';
  }

  @override
  String backupTooLarge(Object size) {
    return 'Размер распакованной резервной копии превышает лимит $size МБ';
  }

  @override
  String get pruneCache => 'Очистить кэш';

  @override
  String get backupAndRestore => 'Резервное копирование и восстановление';

  @override
  String get restore => 'Восстановить';

  @override
  String get restoreSuccess => 'Восстановление выполнено';

  @override
  String get backupToFile => 'Сохранить копию в файл';

  @override
  String get restoreFromFile => 'Восстановить из файла';

  @override
  String lastBackupTime(Object time) {
    return 'Последняя копия: $time';
  }

  @override
  String get backUpNow => 'Создать копию';

  @override
  String get packingBackup => 'Упаковка';

  @override
  String get uploadingBackup => 'Загрузка на сервер';

  @override
  String get backupDone => 'Копия создана';

  @override
  String get backupFailed => 'Не удалось создать копию';

  @override
  String get cannotConnect => 'Нет соединения';

  @override
  String get backupsFromLastTime => 'Список показан по прошлому подключению';

  @override
  String get noAccount => 'Аккаунт не добавлен';

  @override
  String get noWebDavAccount => 'Аккаунта WebDAV пока нет';

  @override
  String get noBackups => 'Копий пока нет';

  @override
  String get noBackupsDesc => 'Копия содержит профили и настройки приложения';

  @override
  String get addAccount => 'Добавить аккаунт';

  @override
  String get editAccount => 'Изменить аккаунт';

  @override
  String get removeAccount => 'Удалить аккаунт';

  @override
  String get removeAccountTip => 'Копии на сервере сохранятся.';

  @override
  String get selectBackups => 'Выбрать';

  @override
  String selectedBackups(num count) {
    return 'Выбрано: $count';
  }

  @override
  String get refreshBackups => 'Обновить';

  @override
  String get refreshingBackups => 'Обновление';

  @override
  String get thisMonth => 'Этот месяц';

  @override
  String get restoreBackup => 'Восстановление из копии';

  @override
  String get restoreContent => 'Что восстановить';

  @override
  String get restoreAll => 'Все данные';

  @override
  String get restoreAllDesc => 'Профили и настройки приложения';

  @override
  String get restoreOnlyProfiles => 'Только профили';

  @override
  String get restoreOnlyProfilesDesc => 'Настройки приложения не изменятся';

  @override
  String get restoreReplacesDesc =>
      'Профили, прокси, правила, скрипты и модули на этом устройстве будут заменены данными из копии. Чего в ней нет, будет удалено';

  @override
  String get restoreChangedNothing => 'Текущие данные не изменились';

  @override
  String deleteBackups(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Удалить $count копии?',
      many: 'Удалить $count копий?',
      few: 'Удалить $count копии?',
      one: 'Удалить $count копию?',
    );
    return '$_temp0';
  }

  @override
  String get deleteBackupsTip => 'Удаление с сервера необратимо.';

  @override
  String backupsLeft(num count, Object reason) {
    return 'Не удалено копий: $count. $reason';
  }

  @override
  String get webDavWrongLogin => 'Неверный аккаунт или пароль';

  @override
  String get webDavWrongAddress =>
      'По этому адресу ничего нет. Проверьте адрес';

  @override
  String get webDavFull => 'На сервере закончилось место';

  @override
  String get webDavUnsupported =>
      'Сервер не поддерживает WebDAV по этому адресу';

  @override
  String get webDavNameTaken =>
      'Другое устройство создало копию в тот же момент. Повторите попытку';

  @override
  String get backupBusy =>
      'Другое резервное копирование или восстановление ещё не завершено. Повторите попытку позже';

  @override
  String get addProfile => 'Добавить профиль';

  @override
  String get delayTest => 'Тест задержки';

  @override
  String get testingDelay => 'Проверка задержки';

  @override
  String get proxyGroupEmpty => 'Группа прокси пуста';

  @override
  String get confirmExitWindow =>
      'Вы уверены, что хотите закрыть текущее окно?';

  @override
  String get optional => 'Необязательно';

  @override
  String get maxFailedTimes => 'Макс. число неудач';

  @override
  String get testInterval => 'Интервал тестирования';

  @override
  String get excludeFilter => 'Фильтр исключения';

  @override
  String get expectedStatus => 'Ожидаемый статус';

  @override
  String get strategy => 'Стратегия';

  @override
  String get tolerance => 'Допуск';

  @override
  String get inputProxyGroupName => 'Введите название группы прокси';

  @override
  String get helperCorruptTip =>
      'Служба Helper недоступна, поэтому TUN-режим включить нельзя. Переустановите FlClash.';

  @override
  String get tunAuthorizationFailed =>
      'Не удалось авторизовать TUN, в этом запуске он не используется.';

  @override
  String get portableCopying =>
      'Данные установленного FlClash копируются в папку portable. Это может занять несколько минут.';

  @override
  String get portableInUse =>
      'Уже запущен другой FlClash. Закройте его и запустите этот снова.';

  @override
  String get portableNotCopied =>
      'Не удалось скопировать прежние данные FlClash в папку portable. При следующем запуске будет новая попытка.';

  @override
  String get portableNotWritable =>
      'Не удаётся записать данные в папку portable рядом с программой. Переместите FlClash в папку, доступную для записи, и запустите снова.';

  @override
  String get portableTunUnavailable =>
      'TUN недоступен: папка portable не принадлежит вашей учётной записи Windows. Переместите FlClash на локальный диск или запустите от имени администратора.';

  @override
  String get sudoPasswordTitle => 'Введите пароль для sudo';

  @override
  String coreBlockedByPolicyTip(Object code) {
    return 'Windows отказалась запускать FlClashCore.exe (ошибка $code). Разрешите FlClash в Smart App Control, AppLocker или похожей политике и повторите попытку.';
  }

  @override
  String get coreBlockedBySmartAppControlTip =>
      'Smart App Control в Windows заблокировал неподписанный FlClashCore.exe. Откройте Безопасность Windows → Управление приложениями и браузером → Параметры Smart App Control, выберите «Выкл.» и снова запустите FlClash. Повторно включить Smart App Control без переустановки Windows нельзя.';

  @override
  String get hideFromList => 'Скрыть из списка';

  @override
  String get testWhenUsed => 'Тестировать при использовании';

  @override
  String get disableUDP => 'Отключить UDP';

  @override
  String confirmDeleteProxyGroup(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Удалить выбранные группы прокси? Изменится и всё, что их использует.',
      one: 'Удалить эту группу прокси? Изменится и всё, что её использует.',
    );
    return '$_temp0';
  }

  @override
  String get ruleEmpty => 'Правило пусто';

  @override
  String get inputRuleContent => 'Введите содержимое правила';

  @override
  String get ruleSet => 'Набор правил';

  @override
  String get selectRuleSet => 'Выберите набор правил';

  @override
  String get splitStrategy => 'Стратегия распределения';

  @override
  String get selectSplitStrategy => 'Выберите стратегию распределения';

  @override
  String get noResolveHostname => 'Не разрешать имя хоста';

  @override
  String get matchSourceIp => 'Сопоставлять IP источника';

  @override
  String get basicInfo => 'Основная информация';

  @override
  String get additionalParameters => 'Дополнительные параметры';

  @override
  String get proxyType => 'Тип прокси';

  @override
  String get basicStrategy => 'Базовые политики';

  @override
  String get editProxy => 'Редактировать прокси';

  @override
  String get addNodes => 'Добавить узлы';

  @override
  String get addProxyGroup => 'Добавить группу прокси';

  @override
  String get editProxyGroup => 'Редактировать группу прокси';

  @override
  String get iconUrl => 'URL значка';

  @override
  String get custom => 'Вручную';

  @override
  String get ruleActionDomainDesc => 'Сопоставить полный домен';

  @override
  String get ruleActionDomainSuffixDesc => 'Сопоставить суффикс домена';

  @override
  String get ruleActionDomainKeywordDesc =>
      'Сопоставить ключевое слово в домене';

  @override
  String get ruleActionDomainRegexDesc =>
      'Сопоставить по регулярному выражению домена';

  @override
  String get ruleActionDomainWildcardDesc =>
      'Сопоставление по маске; поддерживаются только * и ?';

  @override
  String get ruleActionGeositeDesc => 'Сопоставить домены из Geosite';

  @override
  String get ruleActionIpCidrDesc => 'Сопоставить диапазон IP-адресов';

  @override
  String get ruleActionIpSuffixDesc => 'Сопоставить диапазон суффиксов IP';

  @override
  String get ruleActionIpAsnDesc => 'Сопоставить ASN, которой принадлежит IP';

  @override
  String get ruleActionGeoipDesc => 'Сопоставить код страны IP-адреса';

  @override
  String get ruleActionSrcGeoipDesc => 'Сопоставить код страны IP источника';

  @override
  String get ruleActionSrcIpAsnDesc => 'Сопоставить ASN IP источника';

  @override
  String get ruleActionSrcIpCidrDesc =>
      'Сопоставить диапазон IP-адресов источника';

  @override
  String get ruleActionSrcIpSuffixDesc =>
      'Сопоставить диапазон суффиксов IP источника';

  @override
  String get ruleActionDstPortDesc => 'Сопоставить диапазон портов назначения';

  @override
  String get ruleActionSrcPortDesc => 'Сопоставить диапазон портов источника';

  @override
  String get ruleActionInPortDesc => 'Сопоставить входящий порт';

  @override
  String get ruleActionInTypeDesc => 'Сопоставить тип входящего подключения';

  @override
  String get ruleActionInUserDesc =>
      'Сопоставить имя пользователя входящего подключения; несколько имён разделяются /';

  @override
  String get ruleActionInNameDesc => 'Сопоставить имя входящего подключения';

  @override
  String get ruleActionRematchNameDesc =>
      'Сопоставить имя повторного сопоставления; несколько имён разделяются /';

  @override
  String get ruleActionProcessPathDesc =>
      'Сопоставить по полному пути процесса';

  @override
  String get ruleActionProcessPathRegexDesc =>
      'Сопоставить по регулярному выражению пути процесса';

  @override
  String get ruleActionProcessPathWildcardDesc =>
      'Сопоставить по маске пути процесса; поддерживаются только * и ?';

  @override
  String get ruleActionProcessNameDesc =>
      'Сопоставить по имени процесса; на Android соответствует имени пакета';

  @override
  String get ruleActionProcessNameRegexDesc =>
      'Сопоставить по регулярному выражению имени процесса; на Android соответствует имени пакета';

  @override
  String get ruleActionProcessNameWildcardDesc =>
      'Сопоставить по маске имени процесса; поддерживаются только * и ?';

  @override
  String get ruleActionUidDesc => 'Сопоставить Linux USER ID';

  @override
  String get ruleActionNetworkDesc => 'Сопоставить TCP или UDP';

  @override
  String get ruleActionDscpDesc =>
      'Сопоставить метку DSCP (только для входящих tproxy UDP)';

  @override
  String get ruleActionUrlRegexDesc =>
      'Сопоставить URL запроса; для HTTPS — только при расшифровке';

  @override
  String get ruleActionUserAgentDesc =>
      'Сопоставить User-Agent запроса по маске с * и ?; для HTTPS — только при расшифровке';

  @override
  String get ruleActionScriptDesc => 'Решает скрипт правил с этим именем';

  @override
  String get ruleActionRuleSetDesc => 'Ссылка на набор правил';

  @override
  String get ruleActionAndDesc => 'Логическое правило AND';

  @override
  String get ruleActionOrDesc => 'Логическое правило OR';

  @override
  String get ruleActionNotDesc => 'Логическое правило NOT';

  @override
  String get ruleActionSubRuleDesc =>
      'Переход к подправилу; обратите внимание на скобки';

  @override
  String get ruleActionMatchDesc => 'Сопоставляет все запросы';

  @override
  String get contentNotEmpty => 'Содержимое не может быть пустым';

  @override
  String get splitStrategyNotEmpty =>
      'Стратегия распределения не может быть пустой';

  @override
  String get timeout => 'Тайм-аут';

  @override
  String get delayFailed => 'Сбой';

  @override
  String invalidSubRule(Object subRule) {
    return '$subRule — недопустимый SUB_RULE';
  }

  @override
  String invalidPolicy(Object target) {
    return '$target — недопустимая политика';
  }

  @override
  String invalidProxyProvider(Object providerName) {
    return '$providerName — недопустимый провайдер прокси';
  }

  @override
  String invalidRuleSet(Object ruleSet) {
    return '$ruleSet — недопустимый набор правил';
  }

  @override
  String get invalidNetworkContent => 'Поддерживаются только tcp и udp';

  @override
  String get invalidRangeContent =>
      'Введите числа или диапазоны, например 80 или 8000-9000, через /';

  @override
  String get invalidDscpContent => 'Метка DSCP не может превышать 63';

  @override
  String get invalidUnquotedContent =>
      'Содержимое с запятой нужно заключить в двойные кавычки';

  @override
  String vpnAddress(Object family) {
    return 'CIDR $family';
  }

  @override
  String invalidVpnAddress(Object family) {
    return 'Введите корректный адрес $family и префикс.';
  }

  @override
  String get vpnAddressHint =>
      'Выбирайте адреса за пределами диапазона fake-ip.';

  @override
  String get vpnAddressSpace4 => 'Нужны два узла для IP и DNS (+1).';

  @override
  String get vpnAddressSpace6 => 'DNS (+1) вне подсети.';

  @override
  String get invalidCidrContent =>
      'Введите диапазон IP в формате CIDR, например 192.168.0.0/16';

  @override
  String get invalidPortRangeContent =>
      'Введите порт или диапазон, например 443 или 8000-9000';

  @override
  String get invalidHostContent => 'Введите домен или IP-адрес';

  @override
  String get invalidListenContent =>
      'Введите адрес и порт, например 0.0.0.0:1053';

  @override
  String invalidProxy(Object proxyName) {
    return '$proxyName — недопустимый прокси';
  }

  @override
  String get locationPermissionRequired => 'Требуется разрешение на геолокацию';

  @override
  String locationPermissionGuide(Object appName) {
    return '1. Откройте Системные настройки > Конфиденциальность и безопасность\n2. Выберите Службы геолокации\n3. Найдите и отметьте $appName в списке';
  }

  @override
  String get ignoreBatteryOptimization => 'Игнорировать оптимизацию батареи';

  @override
  String get onDemand => 'По условию';

  @override
  String get onDemandDesc =>
      'Работает или приостанавливается в зависимости от сети.';

  @override
  String get onDemandRun => 'Работать';

  @override
  String get onDemandPause => 'Приостановить';

  @override
  String get otherWifi => 'Другие сети Wi-Fi';

  @override
  String get allWifi => 'Все сети Wi-Fi';

  @override
  String get addWifi => 'Добавить Wi-Fi';

  @override
  String get wifiName => 'Имя Wi-Fi';

  @override
  String get cellularNetwork => 'Мобильная сеть';

  @override
  String get wiredNetwork => 'Проводная сеть';

  @override
  String get wifiNameUnknown => 'Не удаётся узнать имя Wi-Fi';

  @override
  String get wifiNameUnknownDesc =>
      'Добавленные сети Wi-Fi начнут действовать после доступа к геолокации.';

  @override
  String get wifiNameUnknownAlwaysDesc =>
      'Добавленные сети Wi-Fi начнут действовать, когда для геолокации выбрано «Разрешить всегда».';

  @override
  String pausedOn(Object network) {
    return 'Приостановлено в сети $network';
  }

  @override
  String get resumesOnLeave => 'Запустится, когда вы покинете сеть';

  @override
  String get keepRunning => 'Продолжить работу';

  @override
  String get resumeHere => 'Продолжить работу здесь';

  @override
  String get resumedOnce => 'В этот раз работает';

  @override
  String get resumedUntilLeave => 'По условию снова после ухода';

  @override
  String get locationPermissionDeniedMessage =>
      'Чтобы узнать имя сети Wi-Fi, нужно разрешение на геолокацию. Включите его в системных настройках.';

  @override
  String get suspended => 'Приостановлено';

  @override
  String get resourceUpdateInterval => 'Интервал автообновления';

  @override
  String get resourceUpdateIntervalTip =>
      'Интервал автообновления должен быть больше 0';

  @override
  String get hours => 'часов';

  @override
  String get minutes => 'минут';

  @override
  String get geoResources => 'Geo';

  @override
  String geoSkipped(Object name) {
    return '$name: уже последняя версия';
  }

  @override
  String secondsCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count секунды',
      many: '$count секунд',
      few: '$count секунды',
      one: '$count секунда',
    );
    return '$_temp0';
  }

  @override
  String proxiesCount(num count, Object label) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$label прокси',
    );
    return '$_temp0';
  }

  @override
  String rulesCount(num count, Object label) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$label правила',
      many: '$label правил',
      few: '$label правила',
      one: '$label правило',
    );
    return '$_temp0';
  }

  @override
  String proxyGroupsCount(num count, Object label) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$label группы прокси',
      many: '$label групп прокси',
      few: '$label группы прокси',
      one: '$label группа прокси',
    );
    return '$_temp0';
  }

  @override
  String get changelogBreaking => 'Важные изменения';

  @override
  String get changelogFeatures => 'Новые функции';

  @override
  String get changelogFixes => 'Исправления';

  @override
  String get changelogPerformance => 'Производительность';

  @override
  String get changelogReverts => 'Откаты';

  @override
  String get close => 'Закрыть';

  @override
  String get back => 'Назад';

  @override
  String get minimize => 'Свернуть';

  @override
  String get maximize => 'Развернуть';

  @override
  String get unmaximize => 'Свернуть в окно';

  @override
  String get pinWindow => 'Закрепить поверх всех окон';

  @override
  String get unpinWindow => 'Открепить окно';

  @override
  String get exitFullScreen => 'Выйти из полноэкранного режима';

  @override
  String get torch => 'Фонарик';

  @override
  String get pickFromAlbum => 'Выбрать из галереи';

  @override
  String get scrollToSelected => 'Прокрутить к выбранному';

  @override
  String viewAllInApp(Object count) {
    return 'Показать все в приложении (всего $count)';
  }

  @override
  String get showMore => 'Развернуть';

  @override
  String get showLess => 'Свернуть';

  @override
  String get previousMatch => 'Предыдущее совпадение';

  @override
  String get nextMatch => 'Следующее совпадение';

  @override
  String get clearSearch => 'Очистить поиск';

  @override
  String get noSearchResults => 'Ничего не найдено';

  @override
  String get noActiveConnections => 'Нет активных соединений';

  @override
  String get noFailedConnections => 'Нет соединений со сбоем';

  @override
  String get noFailedDnsQueries => 'Нет DNS-запросов со сбоем';

  @override
  String get noCachedDnsQueries => 'Нет DNS-запросов, отвеченных из кэша';

  @override
  String get noFailedHttpRequests => 'Нет HTTP-запросов со сбоем';

  @override
  String get noRewrittenHttpRequests => 'Нет изменённых HTTP-запросов';

  @override
  String get showPassword => 'Показать пароль';

  @override
  String get hidePassword => 'Скрыть пароль';

  @override
  String get authorize => 'Разрешить';

  @override
  String get installedAppsPermissionRequired =>
      'Требуется разрешение на список приложений';

  @override
  String get installedAppsPermissionDeniedMessage =>
      'Разрешение на список приложений отклонено. Включите его в системных настройках.';

  @override
  String get outboundIp => 'Исходящий IP';

  @override
  String get ipAddress => 'IP-адрес';

  @override
  String get ipQualityGood => 'Хороший';

  @override
  String get ipQualityNormal => 'Обычный';

  @override
  String get ipQualityRisky => 'Рискованный';

  @override
  String get ipType => 'Тип';

  @override
  String get ipTypeResidential => 'Домашний';

  @override
  String get ipTypeMobile => 'Мобильная сеть';

  @override
  String get ipTypeBusiness => 'Бизнес';

  @override
  String get ipTypeHosting => 'Дата-центр';

  @override
  String get ipFlagProxy => 'Прокси';

  @override
  String get ipFlagVpn => 'VPN';

  @override
  String get ipFlagTor => 'Tor';

  @override
  String get ipFlagAbuser => 'Злоупотребления';

  @override
  String get ipOrganization => 'Организация';

  @override
  String get ipAsn => 'ASN';

  @override
  String get ipQualitySources => 'Источники';

  @override
  String get ipQualityFailed => 'Не удалось определить тип IP';

  @override
  String get ipQualityRetry => 'Проверить снова';

  @override
  String get ipSourceNoType => 'Тип не определён';

  @override
  String get ipSourceRateLimited => 'Лимит запросов';

  @override
  String get ipSourceIpMismatch => 'Другой исходящий IP';

  @override
  String get ipScore => 'Чистота';

  @override
  String get ipScoreBreakdown => 'Расчёт оценки';

  @override
  String get ipScoreClear => 'Нет записей';

  @override
  String ipScoreHits(Object hits, Object total) {
    return 'Источники: $hits/$total';
  }

  @override
  String get ipScoreUnavailable => 'Нет оценки';

  @override
  String get ipScoreNoDeductions => 'Без вычетов';

  @override
  String get hideIp => 'Скрыть IP';

  @override
  String get editorUnavailable => 'Редактор недоступен';

  @override
  String get replace => 'Заменить';

  @override
  String get replaceAll => 'Заменить все';

  @override
  String get cameraPermissionRequired => 'Требуется доступ к камере';

  @override
  String get cameraPermissionDesc =>
      'Разрешите доступ к камере в системных настройках или выберите изображение из галереи.';

  @override
  String get cameraUnavailable => 'Камера недоступна';

  @override
  String get retry => 'Повторить';

  @override
  String get invalidProfileQrcode =>
      'Этот QR-код не содержит ссылку на профиль';

  @override
  String get dnsQueries => 'DNS-запросы';

  @override
  String get recordType => 'Тип записи';

  @override
  String get answers => 'Ответы';

  @override
  String get responseCode => 'Код ответа';

  @override
  String get error => 'Ошибка';

  @override
  String get initiator => 'Инициатор';

  @override
  String get cache => 'Кэш';

  @override
  String get yes => 'Да';

  @override
  String get no => 'Нет';

  @override
  String get nonTextProviderFile =>
      'Этот внешний ресурс не является текстовым файлом';

  @override
  String get addCustomProxy => 'Добавить прокси';

  @override
  String get definitionNotMap =>
      'Конфигурация должна быть YAML-словарём с полями name и type';

  @override
  String get ruleTextInvalid =>
      'Правило должно начинаться с поддерживаемого типа, например DOMAIN,example.com,DIRECT';

  @override
  String ruleOptionUnsupported(Object option) {
    return 'Параметр $option не поддерживается';
  }

  @override
  String get ruleListInvalid =>
      'Правила должны быть YAML-списком, по одному правилу в элементе, например - DOMAIN,example.com,DIRECT';

  @override
  String get shareLinksInvalid => 'Не удалось прочитать прокси из ссылок';

  @override
  String shareLinkUnreadable(Object link) {
    return 'Не удалось прочитать прокси из $link';
  }

  @override
  String proxiesProfileLabel(Object name, Object count) {
    return '$name и другие ($count прокси)';
  }

  @override
  String get singleShareLinkOnly =>
      'Здесь укажите одну ссылку, несколько можно задать в быстром редактировании списка';

  @override
  String get username => 'Имя пользователя';

  @override
  String get emptyFallback => 'Резерв для пустой группы';

  @override
  String get defaultSelected => 'Выбор по умолчанию';

  @override
  String get hashByInUser => 'Хешировать по пользователю входящего подключения';

  @override
  String get appProxiesEmpty => 'Нет локальных прокси';

  @override
  String get nodes => 'Узлы';

  @override
  String get localProxies => 'Локальные прокси';

  @override
  String get customIssueEmptyName => 'Имя не задано';

  @override
  String customIssueReservedName(Object name) {
    return '$name — встроенное имя политики, его нельзя использовать';
  }

  @override
  String customIssueDuplicateName(Object name) {
    return 'Имя $name уже занято другим прокси или группой прокси';
  }

  @override
  String customIssueCoreRejected(Object message) {
    return 'Ядро не может разобрать этот прокси: $message';
  }

  @override
  String customIssueMissingProxies(Object names) {
    return 'Эти прокси или политики не существуют: $names';
  }

  @override
  String customIssueMissingProviders(Object names) {
    return 'Эти провайдеры прокси не существуют: $names';
  }

  @override
  String get customIssueNoProxySource =>
      'Не выбраны ни прокси, ни провайдеры прокси';

  @override
  String customIssueGroupLoop(Object path) {
    return 'Группы прокси ссылаются друг на друга по кругу: $path';
  }

  @override
  String customIssueInvalidEmptyFallback(Object name) {
    return 'Резервом для пустой группы может быть только прокси, а $name не существует или является группой прокси';
  }

  @override
  String customIssueInvalidFilter(Object name, Object message) {
    return '$name: недопустимое регулярное выражение: $message';
  }

  @override
  String customIssueMissingDialer(Object name) {
    return 'Прокси для подключения $name не существует';
  }

  @override
  String customIssueDialerLoop(Object proxy, Object target) {
    return '$proxy подключается через $target, а $target снова ведёт к $proxy, поэтому подключение зацикливается';
  }

  @override
  String dialerProxyLoopStopped(Object name) {
    return 'Подключение через $name ведёт обратно к прокси, который его использует, поэтому соединение остановлено';
  }

  @override
  String get memoryLowDisconnected =>
      'Открытые соединения закрыты из-за нехватки памяти. Повторите прерванные действия.';

  @override
  String scriptNotification(Object script, Object text) {
    return 'Скрипт $script\n$text';
  }

  @override
  String customIssuesSummary(Object count) {
    return 'Проблем: $count, применение профиля может завершиться ошибкой';
  }

  @override
  String get providerInUse =>
      'Его используют другие профили; после удаления они будут работать неправильно. Удалить?';

  @override
  String proxiesRemovedTip(Object removed) {
    return 'Будут удалены $removed, включая переименованные. В профилях, где они используются, не будет хватать прокси. Применить?';
  }

  @override
  String get fontSize => 'Размер';

  @override
  String get large => 'Крупный';

  @override
  String get extraLarge => 'Очень крупный';

  @override
  String get switchProfile => 'Сменить профиль';

  @override
  String get lastUpdated => 'Последнее обновление';

  @override
  String get filters => 'Фильтры';

  @override
  String get label => 'Метка';

  @override
  String get regex => 'Регулярное выражение';

  @override
  String get matchCase => 'Учитывать регистр';

  @override
  String get iconSets => 'Наборы значков';

  @override
  String get invalidIconSet => 'Это не набор значков';

  @override
  String get recommendedIcons => 'Рекомендуемые';

  @override
  String get localImage => 'Локальное изображение';

  @override
  String get iconSetsEmptyTip =>
      'Наборов значков пока нет. Добавьте их в разделе «Ресурсы пользовательских профилей → Наборы значков»';

  @override
  String get outbound => 'Исходящие';

  @override
  String get strictRoute => 'Строгая маршрутизация';

  @override
  String get congestionController => 'Управление перегрузкой TCP';

  @override
  String get routeExcludeAddress => 'Исключённые адреса маршрутов';

  @override
  String get keepAliveIdle => 'Простой TCP keep-alive';

  @override
  String get disableKeepAlive => 'Отключить TCP keep-alive';

  @override
  String get routingMark => 'Метка маршрутизации';

  @override
  String get strictRouteDesc =>
      'При выключенном IPv6 строгая маршрутизация блокирует IPv6-соединения этого устройства.';

  @override
  String get initFailed => 'Не удалось запустить';

  @override
  String get initFailedTip =>
      'При запуске FlClash произошла ошибка. Если она повторяется, очистка данных обычно позволяет снова запустить приложение.';

  @override
  String get noSharedDirectory =>
      'В подписи приложения нет доступной группы App Group, поэтому оно не может запуститься. Подпишите приложение и его расширения заново с профилями, включающими App Groups и Network Extensions.';

  @override
  String get errorDetails => 'Подробности ошибки';

  @override
  String get stackTrace => 'Трассировка стека';

  @override
  String get clearDataAndExitTip =>
      'Все профили, настройки и локальные данные будут удалены, после чего приложение закроется.';

  @override
  String clearDataFailed(Object detail) {
    return 'Не удалось очистить данные: $detail';
  }

  @override
  String resetSettingsFailed(Object detail) {
    return 'Не удалось сбросить настройки: $detail';
  }

  @override
  String settingsNotCleared(Object error) {
    return 'Очистка данных была прервана: $error\n\nЗакройте другие программы, которые могут использовать эти настройки, и снова запустите FlClash. Если это не поможет, перезагрузите компьютер.';
  }

  @override
  String get bypassPrivateRoute => 'Обходить частные адреса';

  @override
  String get disableIcmpForwarding => 'Отключить пересылку ICMP';

  @override
  String get disableIcmpForwardingDesc =>
      'При отключённой пересылке ICMP ping больше не показывает реальную задержку.';

  @override
  String get excludeInterface => 'Исключённые интерфейсы';

  @override
  String get includeInterface => 'Включённые интерфейсы';

  @override
  String get includeInterfaceDesc =>
      'После этого исключённые интерфейсы больше не действуют.';

  @override
  String get includeUid => 'Включённые ID пользователей';

  @override
  String get excludeUid => 'Исключённые ID пользователей';

  @override
  String get excludeSrcPort => 'Исключённые исходные порты';

  @override
  String get excludeDstPort => 'Исключённые порты назначения';

  @override
  String get udpTimeout => 'Тайм-аут UDP';

  @override
  String get udpTimeoutDesc => 'Тайм-аут UDP задаётся в секундах.';

  @override
  String get dnsHijackDesc =>
      'Без этого параметра TUN перехватывает все DNS-запросы на порт 53 (any:53).';

  @override
  String get tunOverrideDesc =>
      'Добавленные параметры переопределяют все профили; собственные параметры пользовательского профиля важнее.';

  @override
  String get generalOverrideDesc =>
      'Добавленные параметры заменяют настройки всех профилей.';

  @override
  String get generalOverrideTitle => 'Переопределение';

  @override
  String get profileTunSettingsDesc =>
      'Важнее переопределений TUN в настройках сети.';

  @override
  String settingsCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count настройки',
      many: '$count настроек',
      few: '$count настройки',
      one: '$count настройка',
    );
    return '$_temp0';
  }

  @override
  String sectionsInEffect(Object count) {
    return 'Действуют: $count';
  }

  @override
  String itemsCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count элемента',
      many: '$count элементов',
      few: '$count элемента',
      one: '$count элемент',
    );
    return '$_temp0';
  }

  @override
  String get caCertificate => 'Сертификат ЦС';

  @override
  String get valueSet => 'Задано';

  @override
  String get clearText => 'Очистить';

  @override
  String get clientCertificate => 'Сертификат клиента';

  @override
  String get clientPrivateKey => 'Закрытый ключ клиента';

  @override
  String get additionalPrefix => 'Префикс имени';

  @override
  String get additionalSuffix => 'Суффикс имени';

  @override
  String get skipCertVerify => 'Пропускать проверку сертификата';

  @override
  String get ipVersion => 'Версия IP';

  @override
  String get addFilters => 'Добавить фильтры';

  @override
  String failedItem(Object label, Object message) {
    return '$label: $message';
  }

  @override
  String failedCount(num count) {
    return 'Ошибок: $count. Нажмите, чтобы посмотреть';
  }

  @override
  String get importConfigInvalid =>
      'Этот файл не является конфигурацией, которую можно импортировать';

  @override
  String get importConfigReplaceTip =>
      'Импорт заменит текущие группы прокси, правила и настройки этого профиля';

  @override
  String get networkName => 'Имя сети';

  @override
  String get networkSecret => 'Секрет сети';

  @override
  String get peers => 'Пиры';

  @override
  String get virtualIpv4 => 'Виртуальный IPv4';

  @override
  String get hostname => 'Имя хоста';

  @override
  String get exitNodes => 'Выходные узлы';

  @override
  String get cipher => 'Шифр';

  @override
  String get protocol => 'Протокол';

  @override
  String get protocolParam => 'Параметр протокола';

  @override
  String get obfs => 'Обфускация';

  @override
  String get obfsParam => 'Параметр обфускации';

  @override
  String get obfsPassword => 'Пароль обфускации';

  @override
  String get obfsMode => 'Режим обфускации';

  @override
  String get obfsHost => 'Хост обфускации';

  @override
  String get plugin => 'Плагин';

  @override
  String get pluginMode => 'Режим плагина';

  @override
  String get pluginHost => 'Хост плагина';

  @override
  String get pluginPath => 'Путь плагина';

  @override
  String get pluginUsername => 'Имя пользователя плагина';

  @override
  String get pluginPassword => 'Пароль плагина';

  @override
  String get privateKey => 'Закрытый ключ';

  @override
  String get publicKey => 'Открытый ключ';

  @override
  String get privateKeyPassphrase => 'Пароль закрытого ключа';

  @override
  String get preSharedKey => 'Общий ключ';

  @override
  String get transport => 'Транспорт';

  @override
  String get uploadBandwidth => 'Скорость отдачи';

  @override
  String get downloadBandwidth => 'Скорость загрузки';

  @override
  String get protocolVersion => 'Версия протокола';

  @override
  String get portHopping => 'Перескок портов';

  @override
  String get hopInterval => 'Интервал перескока';

  @override
  String get congestionControl => 'Управление перегрузкой';

  @override
  String get udpRelayMode => 'Режим ретрансляции UDP';

  @override
  String get certFingerprint => 'Отпечаток сертификата';

  @override
  String get certVerifyName => 'Проверяемое имя сертификата';

  @override
  String get disableSni => 'Отключить SNI';

  @override
  String get serverIp => 'IP сервера';

  @override
  String get token => 'Токен';

  @override
  String get heartbeatInterval => 'Интервал пульса (мс)';

  @override
  String get requestTimeout => 'Тайм-аут запроса (мс)';

  @override
  String get handshakeTimeout => 'Тайм-аут рукопожатия (с)';

  @override
  String get keepAliveInterval => 'Интервал keep-alive (мс)';

  @override
  String get persistentKeepalive => 'Постоянный keepalive (с)';

  @override
  String get packetEncoding => 'Кодирование пакетов';

  @override
  String get maxUdpPacketSize => 'Макс. размер UDP-пакета ретрансляции';

  @override
  String get encryption => 'Шифрование';

  @override
  String get portRange => 'Диапазон портов';

  @override
  String get multiplexing => 'Мультиплексирование';

  @override
  String get hostKey => 'Ключи хоста';

  @override
  String get hostKeyAlgorithms => 'Алгоритмы ключей хоста';

  @override
  String get serverIpRefreshInterval => 'Интервал обновления IP сервера (с)';

  @override
  String get pingInterval => 'Интервал ping (с)';

  @override
  String get pingRestartTimeout => 'Тайм-аут перезапуска по ping (с)';

  @override
  String get transitionWindow => 'Окно смены ключей (с)';

  @override
  String get idleSessionCheckInterval =>
      'Интервал проверки простаивающих сессий (с)';

  @override
  String get idleSessionTimeout => 'Тайм-аут простаивающей сессии (с)';

  @override
  String get minIdleSessions => 'Мин. число простаивающих сессий';

  @override
  String get maxConnections => 'Макс. число соединений';

  @override
  String get minStreams => 'Мин. число потоков';

  @override
  String get maxStreams => 'Макс. число потоков';

  @override
  String get maxOpenStreams => 'Макс. число открытых потоков';

  @override
  String get insecureConcurrency => 'Небезопасный параллелизм';

  @override
  String get maxBytesPerPost => 'Макс. байт на один POST';

  @override
  String get minPostInterval => 'Мин. интервал между POST (мс)';

  @override
  String get maxDatagramFrameSize => 'Макс. размер кадра датаграммы';

  @override
  String get streamReceiveWindow => 'Окно приёма потока';

  @override
  String get connectionReceiveWindow => 'Окно приёма соединения';

  @override
  String get initialStreamReceiveWindow => 'Начальное окно приёма потока';

  @override
  String get maxStreamReceiveWindow => 'Макс. окно приёма потока';

  @override
  String get initialConnectionReceiveWindow =>
      'Начальное окно приёма соединения';

  @override
  String get maxConnectionReceiveWindow => 'Макс. окно приёма соединения';

  @override
  String get disableMtuDiscovery => 'Отключить определение MTU';

  @override
  String get connectionReuse => 'Повторное использование соединений';

  @override
  String get disableReuse => 'Не использовать соединения повторно';

  @override
  String get clientMetadata => 'Метаданные клиента';

  @override
  String get minPacketSize => 'Мин. размер пакета';

  @override
  String get maxPacketSize => 'Макс. размер пакета';

  @override
  String get handshakeMode => 'Режим рукопожатия';

  @override
  String get trafficPattern => 'Шаблон трафика';

  @override
  String get padding => 'Заполнение';

  @override
  String get tcpOnly => 'Только TCP';

  @override
  String get quicVersions => 'Версии QUIC';

  @override
  String get forwarding => 'Переадресация';

  @override
  String get rematchName => 'Имя повторного сопоставления';

  @override
  String get subRule => 'Подправило';

  @override
  String get keyDirection => 'Направление ключа';

  @override
  String get dataCiphers => 'Шифры данных';

  @override
  String get fallbackDataCipher => 'Резервный шифр данных';

  @override
  String get peerInfo => 'Сведения об узле';

  @override
  String get userKey => 'Ключ пользователя';

  @override
  String get remoteDnsResolve => 'Удалённое разрешение DNS';

  @override
  String get clientFingerprint => 'Отпечаток клиента';

  @override
  String get requestHeaders => 'Заголовки запроса';

  @override
  String transportHeaders(Object transport) {
    return 'Заголовки $transport';
  }

  @override
  String get required => 'Обязательно';

  @override
  String get ageSecretKey => 'Секретный ключ age';

  @override
  String get ageEncryptedProfile => 'Зашифрованный профиль';

  @override
  String get ageSecretKeyRequiredTip =>
      'Профиль зашифрован с помощью age, для расшифровки нужен секретный ключ age';

  @override
  String get ageSecretKeyInvalid => 'Неверный формат ключа';

  @override
  String get ageUndecryptable =>
      'Не удалось расшифровать этим ключом. Проверьте ключ или файл';

  @override
  String get currentOutboundDesc => 'Содержит кнопку запуска, удалить нельзя';

  @override
  String get running => 'Работает';

  @override
  String get root => 'Root';

  @override
  String get notRunning => 'Не запущено';

  @override
  String trafficPeak(Object value) {
    return 'Пик $value';
  }

  @override
  String trafficTotal(Object value) {
    return 'Всего $value';
  }

  @override
  String get ipQuality => 'Качество';

  @override
  String get ipTypeResidentialShort => 'Дом';

  @override
  String get ipTypeMobileShort => 'Моб.';

  @override
  String get ipTypeBusinessShort => 'Офис';

  @override
  String get ipTypeHostingShort => 'ЦОД';

  @override
  String get ipQualityGoodShort => 'Хорошо';

  @override
  String get ipQualityNormalShort => 'Норма';

  @override
  String get ipQualityRiskyShort => 'Риск';

  @override
  String get ipTypeUnknown => 'Тип неизвестен';

  @override
  String get tapIconToRetry => 'Нажмите на значок, чтобы повторить';

  @override
  String get networkTakeover => 'Перехват трафика';

  @override
  String portValue(Object port) {
    return 'Порт $port';
  }

  @override
  String serviceAbnormalCount(num count) {
    return 'Проблем: $count';
  }

  @override
  String get serviceAllAvailable => 'Все доступны';

  @override
  String get serviceShownOnDashboard => 'Показан на панели';

  @override
  String groupTimeoutCount(Object count) {
    return 'Тайм-аут: $count';
  }

  @override
  String get groupCountUnit => 'групп';

  @override
  String groupCount(num count) {
    return 'Групп: $count';
  }

  @override
  String get configInvalid => 'Ошибка конфигурации';

  @override
  String get providerNotDownloaded => 'Не загружено';

  @override
  String get providerAwaitsStart => 'Обновится после запуска';

  @override
  String get proxyGroupsShort => 'Группы';

  @override
  String profileExpiresIn(Object date, num days) {
    return 'Истекает $date, осталось дней: $days';
  }

  @override
  String profileDaysLeft(num days) {
    return 'Осталось дней: $days';
  }

  @override
  String get target => 'Цель';

  @override
  String get outboundExit => 'Выход';

  @override
  String get duration => 'Длительность';

  @override
  String get traffic => 'Трафик';

  @override
  String get initiatorShort => 'Источник';

  @override
  String get result => 'Результат';

  @override
  String get elapsed => 'Время';

  @override
  String get connectionStats => 'Статистика подключений';

  @override
  String get connectionStatsDesc => 'Подключения, запросы и DNS-запросы';

  @override
  String get memoryInfoDesc => 'Память приложения и ядра';

  @override
  String get dashboardSwitchDesc => 'Переключатель';

  @override
  String get done => 'Готово';

  @override
  String get dashboardAddableSection => 'Можно добавить';

  @override
  String get statusCardSettings => 'Настройки карточки статуса';

  @override
  String get statusExitAddress => 'Проверка выходного IP';

  @override
  String get statusExitAddressDesc =>
      'Если выключено, карточка показывает время работы, профиль и режим исходящего трафика';

  @override
  String get statusStyleClassic => 'Классический';

  @override
  String get statusStyleBloom => 'Цветение';

  @override
  String dashboardReplaceCard(Object name) {
    return 'Заменить «$name»';
  }

  @override
  String customImportSkipped(num count, Object items) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Пропущено $count элемента:',
      many: 'Пропущено $count элементов:',
      few: 'Пропущены $count элемента:',
      one: 'Пропущен $count элемент:',
    );
    return '$_temp0\n$items';
  }

  @override
  String get autoInclude => 'Автоматическое включение';

  @override
  String get allProfileProxies => 'Все прокси этого профиля';

  @override
  String get allAddedProxyProviders => 'Все добавленные наборы прокси';

  @override
  String get clearDnsCache => 'Очистить кэш DNS';

  @override
  String get dnsCacheCleared => 'Кэш DNS очищен';

  @override
  String get clearDnsCacheFailed => 'Не удалось очистить кэш DNS';

  @override
  String get select => 'Выбрать';

  @override
  String get preferred => 'Предпочтительный';

  @override
  String get addToLocalProxies => 'Добавить в локальные прокси';

  @override
  String addedToLocalProxies(Object name) {
    return '«$name» добавлен в локальные прокси';
  }

  @override
  String alreadyInLocalProxies(Object name) {
    return '«$name» уже есть в локальных прокси';
  }

  @override
  String get mitm => 'MITM';

  @override
  String get httpsDecryption => 'Расшифровка HTTPS';

  @override
  String get httpCapture => 'Захват HTTP';

  @override
  String get httpCaptureNoHosts =>
      'Ничего не записывается, пока в «Имя хоста» не добавлены хосты.';

  @override
  String get httpCaptureLimit => 'Максимум записей';

  @override
  String get httpRequests => 'HTTP-запросы';

  @override
  String httpRequestCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count HTTP-запроса',
      many: '$count HTTP-запросов',
      few: '$count HTTP-запроса',
      one: '$count HTTP-запрос',
    );
    return '$_temp0';
  }

  @override
  String latestHttpRequest(String request) {
    return 'Последний: $request';
  }

  @override
  String get httpRequestsMissing =>
      'Запросы, отправленные до включения захвата или уже удалённые, не показаны.';

  @override
  String get noHttpRequests => 'Запросов пока нет';

  @override
  String get httpRequestCleared => 'Запись этого запроса удалена';

  @override
  String get httpCaptureOff => 'Захват выключен';

  @override
  String get inProgress => 'Выполняется';

  @override
  String get method => 'Метод';

  @override
  String get originalUrl => 'Исходный URL';

  @override
  String get httpTiming => 'Время';

  @override
  String get httpWaiting => 'Ожидание ответа';

  @override
  String get httpReceiving => 'Получение';

  @override
  String get requestBody => 'Тело запроса';

  @override
  String get response => 'Ответ';

  @override
  String get responseBody => 'Тело ответа';

  @override
  String get responseHeaders => 'Заголовки ответа';

  @override
  String get matchedRules => 'Сработавшие правила';

  @override
  String get overview => 'Обзор';

  @override
  String get viewAll => 'Показать всё';

  @override
  String get copyAsBase64 => 'Копировать как Base64';

  @override
  String get copyAsCurl => 'Копировать как cURL';

  @override
  String get closeConnection => 'Закрыть соединение';

  @override
  String get copyHost => 'Копировать хост';

  @override
  String get copyDestination => 'Копировать адрес назначения';

  @override
  String get copyRequest => 'Копировать запрос';

  @override
  String get copyResponse => 'Копировать ответ';

  @override
  String get copyResponseBody => 'Копировать тело ответа';

  @override
  String get httpBodyProtobufGuess =>
      'Прочитано без схемы: типы полей предполагаемые.';

  @override
  String get exportHar => 'Экспорт HAR';

  @override
  String get mitmAddRejectRule => 'Добавить правило блокировки';

  @override
  String get mitmAddMapLocalRule => 'Добавить правило локальной подмены';

  @override
  String get httpExportPrivateTitle => 'Содержит личные данные';

  @override
  String get httpExportPrivate =>
      'Запрос может содержать cookie, токены, пароли и данные форм. Проверьте, что и кому вы передаёте.';

  @override
  String get mitmRuleCopiedForStash =>
      'Этот модуль — переопределение Stash, поэтому правило скопировано, добавьте его вручную.';

  @override
  String get binaryData => 'Двоичные данные';

  @override
  String get httpBodyNotKept => 'Не записано: не хватало памяти.';

  @override
  String get httpBodyTruncated => 'Записано только начало тела.';

  @override
  String httpBodyUndecoded(Object encoding) {
    return 'Не удалось декодировать $encoding, показаны данные в том виде, в каком они были переданы.';
  }

  @override
  String get mitmEnableTip =>
      'FlClash сможет читать всё, что отправляется на расшифровываемые узлы, включая cookie и пароли.';

  @override
  String get generateCertificate => 'Создать сертификат';

  @override
  String get regenerateCertificate => 'Пересоздать сертификат';

  @override
  String get regenerateCertificateTip =>
      'Новый сертификат заменит текущий. На все другие устройства, доверяющие текущему, нужно установить новый.';

  @override
  String get exportCertificate => 'Экспортировать сертификат';

  @override
  String get installCertificate => 'Установить в систему';

  @override
  String get installCertificateSuccess => 'Сертификат установлен';

  @override
  String validUntil(Object date) {
    return 'Действителен до $date';
  }

  @override
  String get mitmCertificateExportTip =>
      'Экспортируйте его и добавьте в доверенные на устройствах, трафик которых нужно расшифровывать.';

  @override
  String get mitmTrustReady => 'Доверенный';

  @override
  String get mitmTrustUntrusted => 'Доверие неполное';

  @override
  String get mitmTrustNotInstalled => 'Не установлен';

  @override
  String get mitmCertificateUntrusted => 'Сертификат не доверен';

  @override
  String get mitmTrustChecking => 'Проверка…';

  @override
  String get mitmCertificateAndroidReadyTip =>
      'Расшифровываются только приложения, доверяющие пользовательским сертификатам, в основном браузеры.';

  @override
  String get mitmAndroidRootDesc =>
      'Без root расшифровываются только приложения, доверяющие пользовательским сертификатам.';

  @override
  String get mitmCertificateLinuxTip =>
      'В браузеры из Flatpak экспортированный сертификат нужно импортировать вручную.';

  @override
  String mitmCertutilMissing(Object command) {
    return 'Chrome и Firefox используют собственные хранилища сертификатов, для которых нужен certutil: $command';
  }

  @override
  String mitmMissingStores(Object stores) {
    return 'Ещё не добавлен в: $stores';
  }

  @override
  String get httpRequestsReadFailed => 'Не удалось прочитать запросы';

  @override
  String get requestBodyReadFailed => 'Не удалось прочитать тело запроса';

  @override
  String get responseBodyReadFailed => 'Не удалось прочитать тело ответа';

  @override
  String mitmGrpcOverLimit(Object size) {
    return 'После распаковки больше $size МБ; показаны сжатые данные';
  }

  @override
  String mitmUntrustedStores(Object stores) {
    return 'Установлен, но не доверен в: $stores';
  }

  @override
  String get mitmSystemStoreFailed =>
      'Не удалось добавить сертификат в доверенные корневые сертификаты системы';

  @override
  String get mitmRootUntilReboot =>
      'После перезагрузки устройства установите сертификат снова.';

  @override
  String get mitmRootPendingReboot =>
      'Сертификат начнёт действовать после перезагрузки устройства.';

  @override
  String get mitmInstallSystemCaTip =>
      'Сертификат будет добавлен в доверенные сертификаты системы как root-модуль «FlClash MITM CA». Любой, у кого есть его закрытый ключ, сможет расшифровать HTTPS-трафик устройства.';

  @override
  String get mitmInstallUserCaTip =>
      'Без root сертификат можно установить только как пользовательский. Расшифровываются только приложения, доверяющие пользовательским сертификатам, в основном браузеры; остальные не смогут подключиться к указанным узлам.';

  @override
  String mitmCertificateSavedTip(Object fileName) {
    return 'Файл $fileName сохранён в «Загрузки». Установите его в настройках: Безопасность › Шифрование и учётные данные › Установка сертификата › Сертификат ЦС.';
  }

  @override
  String get openSettings => 'Открыть настройки';

  @override
  String mitmRemoveOldCertificateTip(Object name) {
    return 'Удалите старый сертификат $name в настройках: Безопасность › Шифрование и учётные данные › Надёжные учётные данные › Пользователь, затем установите новый.';
  }

  @override
  String mitmOldCertificateLeftTip(Object name) {
    return 'Не удалось удалить старый сертификат $name. Удалите его из доверенных корневых сертификатов вручную.';
  }

  @override
  String mitmOldSystemCertificateLeftTip(Object name) {
    return 'Старый сертификат $name всё ещё среди доверенных системных сертификатов. Разрешите FlClash доступ root в менеджере root и создайте сертификат заново или удалите там модуль «FlClash MITM CA» и перезагрузите устройство.';
  }

  @override
  String get removeCertificate => 'Удалить сертификат';

  @override
  String get removeCertificateSuccess => 'Сертификат удалён';

  @override
  String get mitmSystemStoreRemoveFailed =>
      'Не удалось удалить сертификат из доверенных корневых сертификатов системы';

  @override
  String get mitmRemoveInSettings => 'Удалите в настройках';

  @override
  String mitmRemoveUserCertificateTip(Object name) {
    return 'Удалите $name в настройках: Безопасность › Шифрование и учётные данные › Надёжные учётные данные › Пользователь.';
  }

  @override
  String get mitmCannotRemove => 'Не удалось удалить';

  @override
  String get mitmRemoveSystemCertificateTip =>
      'Разрешите FlClash доступ root в менеджере root и повторите попытку или удалите там модуль «FlClash MITM CA» и перезагрузите устройство.';

  @override
  String get mitmDecryptHost => 'Расшифровывать этот хост';

  @override
  String mitmDecryptHostTip(Object host) {
    return 'Добавить $host в список имён хостов? FlClash сможет читать всё, что на него отправляется, включая cookie и пароли.';
  }

  @override
  String get mitmClientRefusedCertificate =>
      'Приложение отклонило сертификат. Возможно, он не установлен или приложение принимает только собственный. Установите сертификат или исключите этот хост.';

  @override
  String get mitmExcludeHost => 'Исключить из расшифровки';

  @override
  String mitmExcludeHostTip(Object host) {
    return 'Больше не расшифровывать $host?';
  }

  @override
  String get urlRewrite => 'Перезапись URL';

  @override
  String get headerRewrite => 'Перезапись заголовков';

  @override
  String get bodyRewrite => 'Перезапись тела';

  @override
  String get mapLocal => 'Локальная подмена';

  @override
  String get requestBodyMock => 'Подмена тела запроса';

  @override
  String get clientSourceAddress => 'Адреса клиентов';

  @override
  String get skipVerifyHostname => 'Хосты без проверки сертификата';

  @override
  String get mitmModules => 'Модули';

  @override
  String get mitmModule => 'Модуль';

  @override
  String get mitmModuleInvalid =>
      'Это не модуль Surge, не плагин Loon, не фрагмент Quantumult X и не переопределение Stash';

  @override
  String get arguments => 'Аргументы';

  @override
  String get mitmRoutingRules => 'Правила маршрутизации';

  @override
  String get mitmIgnoredLines => 'Пропущенные строки';

  @override
  String get mitmModuleRulesDesc => 'Проверяются раньше правил профиля.';

  @override
  String get mitmRequestRulesDesc =>
      'Правила URL-REGEX и USER-AGENT работают как перезаписи URL, для HTTPS — только для хостов из списка.';

  @override
  String mitmActionModule(Object module) {
    return 'Из $module';
  }

  @override
  String mitmModuleSystemTip(Object system) {
    return 'Написан для $system; некоторые строки могут не подходить к приложениям на этом устройстве.';
  }

  @override
  String mitmModuleRequirementTip(Object requirement) {
    return 'Модуль требует $requirement, а это устройство не удовлетворяет условию; он может работать не так, как задумано.';
  }

  @override
  String mitmModuleRequirementUnknownTip(Object requirement) {
    return 'Модуль требует $requirement. Определить, удовлетворяет ли устройство этому условию, невозможно, поэтому модуль не действует.';
  }

  @override
  String currentProfileOnly(Object name) {
    return 'Действует только для текущего профиля «$name»';
  }

  @override
  String get mitmModuleRiskTitle => 'Включить этот модуль?';

  @override
  String get mitmNetworkRisk =>
      'Пока модуль включён, он переопределяет эти сетевые настройки.';

  @override
  String mitmSkipVerifyRisk(Object hosts) {
    return 'После включения сертификаты серверов этих хостов больше не проверяются, и сервер, выдающий себя за них, останется незамеченным: $hosts';
  }

  @override
  String mitmClientSourceRisk(Object addresses) {
    return 'Расшифровывается трафик только этих клиентов: $addresses. При включённом TUN приложения этого устройства подключаются с адреса TUN и могут не попасть в список.';
  }

  @override
  String get mitmClientSourceTunTip =>
      'При включённом TUN добавьте его адрес, чтобы расшифровывать приложения этого устройства.';

  @override
  String get mitmNetworkChanges => 'Сетевые настройки';

  @override
  String mitmChangeReplace(Object values) {
    return 'Заменяется на $values';
  }

  @override
  String mitmChangeInsert(Object values) {
    return 'Добавляет $values в начало';
  }

  @override
  String mitmChangeAppend(Object values) {
    return 'Добавляет $values';
  }

  @override
  String get mitmChangeOverridesYours => 'Перекрывает вашу настройку';

  @override
  String mitmChangeReplacedBy(Object module) {
    return 'Перекрыто модулем $module';
  }

  @override
  String mitmSkipSection(Object section) {
    return 'Раздел [$section] не поддерживается';
  }

  @override
  String get mitmSkipSetting => 'Этот параметр не поддерживается';

  @override
  String get mitmSkipScriptType => 'Этот тип скриптов не поддерживается';

  @override
  String get mitmSkipRule => 'Этот тип правила не поддерживается';

  @override
  String get mitmSkipFinalRule =>
      'Правила модуля идут первыми, поэтому финальное правило скрыло бы все последующие';

  @override
  String get mitmSkipDeviceRule =>
      'Этому правилу нужны сведения об устройстве или сети, которые FlClash не может получить';

  @override
  String get mitmSkipRequirement =>
      'Устройство не удовлетворяет условию этой строки';

  @override
  String get mitmSkipManagedCa =>
      'Сертификатом ЦС управляет FlClash; модуль не может его изменить';

  @override
  String get mitmSkipProxies =>
      'Модуль не может изменять прокси и группы прокси';

  @override
  String get mitmSkipAppOnly =>
      'Это функция исходного приложения, которой нет в FlClash';

  @override
  String get mitmSkipReflect =>
      'FlClash не может отправить пакеты обратно отправителю';

  @override
  String get mitmSkipSkipVerifyAll =>
      'Проверку сертификатов нельзя отключить для всех хостов';

  @override
  String get mitmSkipRelativeData =>
      'Файл из этой строки не прикреплён; укажите URL или прикрепите его';

  @override
  String get mitmSkipUnreadable => 'Эту строку не удалось прочитать';

  @override
  String get mitmSkipNoSection => 'Эта строка не входит ни в один раздел';

  @override
  String get mitmSkipRequirementUnreadable =>
      'Невозможно определить, выполнено ли условие этой строки';

  @override
  String get mitmSkipPolicy => 'Политика этого правила ни на что не указывает';

  @override
  String get mitmSkipNestedRuleSet =>
      'Набор правил не может включать другой набор';

  @override
  String get mitmSkipCondition => 'Это условие нельзя проверить';

  @override
  String get mitmSkipRuntimeValue =>
      'Этой строке нужно значение, которое есть только у текущего запроса';

  @override
  String get mitmResources => 'Удалённые файлы';

  @override
  String get mitmResourceOk => 'Загружено';

  @override
  String get mitmResourceFetching => 'Загрузка';

  @override
  String get mitmResourceMissing => 'Ещё не загружено';

  @override
  String get mitmFetchDns => 'Ошибка загрузки: не удалось разрешить имя хоста';

  @override
  String get mitmFetchTls =>
      'Ошибка загрузки: не удалось установить защищённое соединение';

  @override
  String get mitmFetchTimeout =>
      'Ошибка загрузки: сервер отвечал слишком долго';

  @override
  String get mitmFetchConnection => 'Ошибка загрузки: соединение прервано';

  @override
  String get mitmFetchOther => 'Ошибка загрузки';

  @override
  String get mitmResourcesFetch => 'Загрузить снова';

  @override
  String mitmFetchHttp(int status) {
    return 'Ошибка загрузки: сервер ответил $status';
  }

  @override
  String get mitmAddLocalFile => 'Добавить локальный файл';

  @override
  String get mitmNewModule => 'Новый модуль';

  @override
  String get mitmEditModuleUrl => 'Изменить URL';

  @override
  String get mitmModuleUrl => 'URL подписки';

  @override
  String updatedAgo(Object time) {
    return 'Обновлено $time';
  }

  @override
  String get mitmModuleUpdating => 'Обновление…';

  @override
  String invalidCount(num count) {
    return 'Недействительно: $count';
  }

  @override
  String get mitmAllFiles => 'Все файлы';

  @override
  String get mitmAllScripts => 'Все скрипты';

  @override
  String get mitmAttachments => 'Вложения';

  @override
  String get mitmAttachmentsDesc =>
      'Строки ссылаются на вложения по имени файла, например script-path=a.js.';

  @override
  String mitmFileTooLarge(Object size) {
    return 'Файл больше $size МБ';
  }

  @override
  String get mitmSkipDisabled => 'Отключено аргументом';

  @override
  String get mitmSkipEvent => 'Это событие не поддерживается';

  @override
  String get mitmRunScript => 'Запустить сейчас';

  @override
  String get mitmScriptCron => 'По расписанию';

  @override
  String get mitmScriptEvent => 'Событие';

  @override
  String get mitmScriptGeneric => 'Общий';

  @override
  String get mitmScriptDns => 'DNS';

  @override
  String get mitmExcluded => 'Исключено';

  @override
  String get mitmScriptNoOutput => 'Скрипт завершился без вывода';

  @override
  String get mitmScriptRiskTitle => 'Запускать скрипты этого модуля?';

  @override
  String get mitmModulesTurnedOff => 'Модули отключены';

  @override
  String mitmModuleTurnedOffDesc(Object name) {
    return 'Обновление $name принесло скрипты или сетевые изменения, на которые вы не соглашались';
  }

  @override
  String mitmModulesTurnedOffDesc(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Обновления $count модулей принесли скрипты или сетевые изменения, на которые вы не соглашались',
    );
    return '$_temp0';
  }

  @override
  String get mitmScriptRisk =>
      'Его скрипты читают и меняют трафик подходящих хостов, включая файлы cookie и токены, и могут сами отправлять запросы. Включайте, только если доверяете источнику. После включения его обновления применяются без повторного запроса.';

  @override
  String get mitmModuleUnreadableRisk =>
      'Не удалось прочитать файл модуля, поэтому неизвестно, что он меняет. Включайте, только если доверяете источнику.';

  @override
  String get mitmModuleHostsUnread => 'Не удалось прочитать хосты этого модуля';

  @override
  String mitmModuleReadFailed(Object error) {
    return 'Не удалось прочитать: $error';
  }

  @override
  String get mitmModuleFileMissing => 'Файл модуля не найден';

  @override
  String get skipServerCertVerify => 'Пропускать проверку сертификата сервера';

  @override
  String get blockQuic => 'Блокировать QUIC';

  @override
  String get http2 => 'HTTP/2';

  @override
  String get decryptUntrusted => 'Расшифровывать без локального доверия';

  @override
  String invalidOfCount(Object invalid, Object total) {
    return 'Недействительно: $invalid из $total';
  }

  @override
  String get downloadingUpdate => 'Загрузка обновления';

  @override
  String get updateFailed => 'Не удалось обновить';

  @override
  String get configNotApplied => 'Не удалось применить конфигурацию';

  @override
  String get stopFailed => 'Не удалось остановить';

  @override
  String get actionFailed => 'Не удалось выполнить действие';

  @override
  String get updateDownloadTest => 'Тест загрузки обновления';

  @override
  String get updateDownloadStarted =>
      'Загрузка обновления началась. Следите за ходом на главной странице.';

  @override
  String get updateReady => 'Обновление готово';

  @override
  String get updateReadyTip =>
      'Обновление загружено. Нажмите, чтобы установить.';

  @override
  String get stopUpdateDownloadTip => 'Остановить загрузку обновления?';

  @override
  String get forceRestartCoreAsk => 'Принудительно перезапустить ядро?';

  @override
  String get stopUpdateDownloadDesc => 'Уже загруженная часть будет удалена';

  @override
  String get stopDownload => 'Стоп';

  @override
  String get updateInstallFailed =>
      'Не удалось установить обновление. Его можно скачать на странице релиза.';

  @override
  String get updateInstallPermissionRequired => 'Требуется разрешение';

  @override
  String get updateInstallPermissionDesc =>
      'Включите «Установка неизвестных приложений» для FlClash в настройках системы, затем вернитесь и установите обновление.';

  @override
  String get updateNotVerified =>
      'Не удалось проверить загруженное обновление.';

  @override
  String get updateRestartTip =>
      'FlClash закроется для установки обновления и снова откроется после завершения.';

  @override
  String get updateDownloadFailed => 'Не удалось загрузить обновление.';

  @override
  String get updateFileMissing =>
      'В релизе нет файла обновления. Скачайте его вручную со страницы релиза.';

  @override
  String get defaultNameserverDesc =>
      'Разрешает имена других DNS-серверов. Только IP-адреса.';

  @override
  String get nameserverDesc =>
      'DNS-серверы по умолчанию, например 223.5.5.5, tls://1.1.1.1 или https://dns.google/dns-query.';

  @override
  String get fallbackDesc =>
      'Используются вместо Nameserver, когда фильтр fallback считает его ответ подменённым.';

  @override
  String get proxyServerNameserverDesc =>
      'Используется только для разрешения имён прокси-серверов.';

  @override
  String get proxyServerNameserverPolicyDesc =>
      'Совпавшие имена прокси-серверов используют указанный здесь DNS-сервер вместо Proxy Server Nameserver.';

  @override
  String get directNameserverDesc => 'Разрешает домены прямых соединений.';

  @override
  String get nameserverPolicyDesc =>
      'Совпавшие домены используют указанный здесь DNS-сервер вместо Nameserver и Fallback.';

  @override
  String get fakeipFilterDesc =>
      'Эти домены получают реальные IP вместо Fake-IP. В режиме whitelist Fake-IP получают только они.';

  @override
  String get fallbackFilterGeositeDesc =>
      'Домены из этих категорий GeoSite сразу разрешаются через Fallback.';

  @override
  String get fallbackFilterIpcidrDesc =>
      'Если Nameserver возвращает IP из этих диапазонов, используется ответ Fallback.';

  @override
  String get fallbackFilterDomainDesc =>
      'Эти домены сразу разрешаются через Fallback.';

  @override
  String get liveStatus => 'Текущее состояние';

  @override
  String get coreStopped => 'Ядро остановлено';

  @override
  String get coreStoppedDesc => 'Приложение потеряло связь с ядром';

  @override
  String coreStoppedWithReason(Object reason) {
    return 'Приложение потеряло связь с ядром: $reason';
  }

  @override
  String get coreOutdatedTip =>
      'Версия ядра не совпадает с версией приложения. Перезапустите ядро.';

  @override
  String get hostStopped =>
      'Фоновый процесс FlClash остановлен. Перезапустите FlClash, чтобы продолжить';

  @override
  String get coreUnavailableTip =>
      'Ядро не запущено. Повторите попытку после его запуска.';

  @override
  String storageFailed(Object error) {
    return 'Не удалось прочитать или сохранить данные приложения: $error';
  }

  @override
  String mixedPortReset(Object value, Object port) {
    return 'Смешанный порт не может быть $value, он возвращён к $port';
  }

  @override
  String get restartCore => 'Перезапустить ядро';

  @override
  String get installUpdate => 'Установить обновление';

  @override
  String liveStatusPosition(Object index, Object count) {
    return '$index из $count';
  }

  @override
  String get coreStarting => 'Запуск ядра';

  @override
  String get coreStartingDesc => 'Подключение к ядру';

  @override
  String get coreRunning => 'Ядро работает';

  @override
  String get coreRunningDesc => 'Приложение подключено к ядру';

  @override
  String get forceRestartCore => 'Принудительный перезапуск';

  @override
  String get configWarnings => 'Предупреждения конфигурации';

  @override
  String configWarningsCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count предупреждений при загрузке конфигурации',
      few: '$count предупреждения при загрузке конфигурации',
      one: '$count предупреждение при загрузке конфигурации',
    );
    return '$_temp0';
  }

  @override
  String configWarningNodes(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count узлов',
      few: '$count узла',
      one: '$count узел',
    );
    return '$_temp0';
  }

  @override
  String configWarningPlaces(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count мест',
      few: '$count места',
      one: '$count место',
    );
    return '$_temp0';
  }

  @override
  String get httpPort => 'HTTP-порт';

  @override
  String get dnsServer => 'DNS-сервер';

  @override
  String get skippedRules => 'Пропущенные правила';

  @override
  String get skippedRulesDesc =>
      'В текущей конфигурации нет таких наборов правил или подправил, поэтому эти добавленные вами правила не действуют, а запрещающие ничего не блокируют: трафик проверяется по следующим правилам. Они вернутся, как только конфигурация снова будет их содержать.';

  @override
  String lacksRuleSet(Object name) {
    return 'Нет набора правил $name';
  }

  @override
  String lacksSubRule(Object name) {
    return 'Нет подправила $name';
  }

  @override
  String get unloadedRuleSets => 'Провайдеры правил не загружены';

  @override
  String unloadedRuleSetsDesc(Object names) {
    return 'Правила, использующие $names, не действуют.';
  }

  @override
  String get serviceFaults => 'Службы не запущены';

  @override
  String serviceFaultsCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count служб не запустилось',
      few: '$count службы не запустились',
      one: '$count служба не запустилась',
    );
    return '$_temp0';
  }

  @override
  String get faultAddressInUse => 'Адрес уже используется.';

  @override
  String get faultAddressNotAvailable => 'Этого адреса нет на устройстве.';

  @override
  String get faultPermissionDenied => 'Нет разрешения.';

  @override
  String get tunStartFailed =>
      'Не удалось запустить TUN, в этом запуске попыток больше не будет.';

  @override
  String get tunnelPermissionNotGranted =>
      'Разрешение на VPN не выдано, поэтому VPN не запущен.';

  @override
  String get vpnPermissionNotGranted =>
      'Разрешение на VPN не выдано. Этому мешает и постоянная VPN, заданная для другого приложения.';

  @override
  String get vpnServiceStartFailed => 'Не удалось запустить службу VPN.';

  @override
  String get requestPath => 'Путь';

  @override
  String get statusCode => 'Код ответа';

  @override
  String get contentKind => 'Тип';

  @override
  String get httpRewritten => 'Изменённые';

  @override
  String get httpAnswerReject => 'Отклонён';

  @override
  String get httpAnswerRedirect => 'Перенаправлен';

  @override
  String get httpAnswerScript => 'Ответ скрипта';

  @override
  String get httpBodyText => 'Текст';

  @override
  String get httpBodyImage => 'Изображение';

  @override
  String get regexReplace => 'Замена по регулярному выражению';

  @override
  String get owningConnection => 'Соединение';

  @override
  String httpConditionShows(String count) {
    return 'Останется запросов: $count';
  }

  @override
  String httpConditionValuesIn(String field) {
    return '$field в списке';
  }

  @override
  String get portableMode => 'Портативный режим';

  @override
  String get portableModeDesc =>
      'Данные приложения хранятся в папке data/clash рядом с приложением, чтобы перенос установки сохранял профили. Переключение перезапускает приложение.';

  @override
  String get portableModeEnableConfirm =>
      'Включить портативный режим? Данные будут храниться в папке data/clash рядом с приложением. Если там ещё нет данных, они один раз копируются из системного каталога. Приложение перезапустится.';

  @override
  String get portableModeDisableConfirm =>
      'Выключить портативный режим? После перезапуска приложение снова будет использовать системный каталог данных. Папка data/clash останется на месте.';

  @override
  String get portableModeFailed =>
      'Не удалось переключить портативный режим. Возможно, папка приложения недоступна для записи.';

  @override
  String get enableTailscale => 'Включить Tailscale';

  @override
  String get tailnetProxy => 'Вышестоящий прокси';

  @override
  String get tailnetProxyNoProfile => 'Выберите профиль для настройки прокси.';

  @override
  String get tailnetSettings => 'Настройки Tailscale';

  @override
  String get tailnetViewStatus => 'Показать состояние Tailscale';

  @override
  String get tailnetThisDevice => 'Это устройство';

  @override
  String get tailnetWaiting => 'Ожидание запуска службы';

  @override
  String get tailnetLoginFailed => 'Не удалось войти';

  @override
  String get tailnetNewLink => 'Получить новую ссылку';

  @override
  String get tailnetStartHint =>
      'Подключится автоматически после запуска FlClash.';

  @override
  String get tailnetSuspendedDesc =>
      'Подключится автоматически, когда FlClash выйдет из режима приостановки.';

  @override
  String get tailnetFailureHint =>
      'Проверьте подключение к сети и адрес сервера управления.';

  @override
  String get tailnetWatchFailed => 'Не удалось получить состояние сети';

  @override
  String get tailnetEmpty => 'Других устройств нет';

  @override
  String get tailnetPeerGone => 'Устройство больше недоступно.';

  @override
  String get tailnetCurrentExit => 'Текущий выход';

  @override
  String get tailnetExitOption => 'Доступен для выхода';

  @override
  String tailnetRouteCount(Object count) {
    return 'Маршруты подсетей ($count)';
  }

  @override
  String get tailnetNoExit => 'Не использовать';

  @override
  String get tailnetUnavailable => 'Недоступен';

  @override
  String get tailnetNoCandidates => 'Нет доступных устройств';

  @override
  String tailnetSwitching(Object name) {
    return 'Переключение на $name…';
  }

  @override
  String tailnetSavedExit(Object name) {
    return 'Сохранённый выход — $name';
  }

  @override
  String get tailnetCheckExit =>
      'Проверьте текущий выходной узел и повторите попытку.';

  @override
  String get tailnetRouting => 'Маршрутизация';

  @override
  String get tailnetInboundPorts => 'Входящие порты';

  @override
  String get tailnetInboundPortsNote =>
      'Устройства вашего tailnet могут подключаться к этим портам данного устройства по его адресу Tailscale.';

  @override
  String get tailnetInboundPortInvalid =>
      'Введите порты от 1 до 65535 через запятую.';

  @override
  String get tailnetInboundTcpReserved => 'TCP-порт 1 занят Tailscale.';

  @override
  String get tailnetOfficial => 'Tailscale';

  @override
  String get tailnetBrowser => 'Вход через браузер';

  @override
  String get tailnetChange => 'Изменить настройки Tailscale?';

  @override
  String get tailnetTurnOff => 'Выключить Tailscale?';

  @override
  String get tailnetReconnect => 'Изменить и переподключиться';

  @override
  String get tailnetReconnectTip =>
      'Tailscale отключится и подключится заново.';

  @override
  String get tailnetMayInterrupt =>
      'Текущее подключение Tailscale может прерваться.';

  @override
  String get tailnetJoinAgain =>
      'Может потребоваться повторный вход или одобрение.';

  @override
  String get tailnetStopTip => 'Активное подключение Tailscale завершится.';

  @override
  String get tailnetSignInAgain => 'Может потребоваться повторный вход.';

  @override
  String get tailnetSend => 'Отправлено';

  @override
  String get tailnetReceive => 'Получено';

  @override
  String get tailnetOff => 'Выключено';

  @override
  String get tailnetIdle => 'Подключится после запуска';

  @override
  String get needsSignIn => 'Нужен вход';

  @override
  String get needsApproval => 'Ожидает одобрения';

  @override
  String get tailnetFailed => 'Ошибка';

  @override
  String get meshTunOffNote =>
      'Без TUN эта сеть доступна только приложениям, использующим прокси.';

  @override
  String get signIn => 'Войти';

  @override
  String get exitNode => 'Выходной узел';

  @override
  String get acceptSubnetRoutes => 'Принимать маршруты подсетей';

  @override
  String get meshDevices => 'Устройства';

  @override
  String onlineOfTotal(Object online, Object total) {
    return '$online/$total в сети';
  }

  @override
  String get meshExitNodeNote =>
      'Выходной узел используется только для трафика, который правила или группы направляют в TAILSCALE.';

  @override
  String get meshNoExitNodeNote =>
      'TAILSCALE можно выбрать в правилах и группах, только когда выбран выходной узел.';

  @override
  String get deviceName => 'Имя устройства';

  @override
  String get controlServer => 'Сервер управления';

  @override
  String get authKey => 'Ключ авторизации';

  @override
  String optionalUsesNamed(Object name) {
    return 'Необязательно: иначе $name';
  }

  @override
  String get optionalUsesOfficialControl => 'Необязательно: иначе Tailscale';

  @override
  String get ephemeralDevice => 'Временное устройство';

  @override
  String get signOut => 'Выйти';

  @override
  String get signOutTailscaleTip =>
      'Устройство покинет tailnet до следующего входа.';

  @override
  String get signOutTailscaleKeyKept => 'Ключ авторизации сохранится.';

  @override
  String onlineDevices(Object count) {
    return 'В сети $count';
  }

  @override
  String offlineDevices(Object count) {
    return 'Не в сети $count';
  }

  @override
  String lastSeenAt(Object time) {
    return 'Был в сети $time';
  }

  @override
  String get subnetRoutes => 'Маршруты подсетей';

  @override
  String get keyExpiry => 'Срок действия ключа';

  @override
  String get ping => 'Ping';

  @override
  String pingRelayed(Object via) {
    return 'Через ретранслятор $via';
  }

  @override
  String get tailnetConnectedTitle => 'Tailscale подключён';

  @override
  String get tailnetConnectingTitle => 'Подключение к Tailscale';

  @override
  String get tailnetSignInTitle => 'Нужен вход в Tailscale';

  @override
  String get tailnetSignInDesc =>
      'Подключение начнётся после входа в браузере.';

  @override
  String get tailnetSignInPending => 'Получение ссылки для входа…';

  @override
  String get tailnetSignInWithKey => 'Войти с ключом';

  @override
  String get tailnetApprovalTitle => 'Ожидается одобрение администратора';

  @override
  String get tailnetApprovalDesc =>
      'Вход выполнен. Подключение после одобрения устройства.';

  @override
  String get tailnetFailedTitle => 'Не удалось подключить Tailscale';

  @override
  String get notSignedIn => 'Вход не выполнен';

  @override
  String thisDeviceAddress(Object address) {
    return 'Это устройство $address';
  }

  @override
  String exitNodeNamed(Object name) {
    return 'Выходной узел: $name';
  }

  @override
  String get trustSubscription => 'Доверять этой подписке';

  @override
  String get trustSubscriptionDesc =>
      'У доверенной подписки сохраняются входящие подключения, которые могут быть открыты в локальной сети без аутентификации.';

  @override
  String ignoredInbounds(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Пропущено $count входящих подключений из этой подписки. Её можно сделать доверенной в настройках подписки.',
      few:
          'Пропущено $count входящих подключения из этой подписки. Её можно сделать доверенной в настройках подписки.',
      one:
          'Пропущено $count входящее подключение из этой подписки. Её можно сделать доверенной в настройках подписки.',
    );
    return '$_temp0';
  }

  @override
  String get profileResources => 'Ресурсы профилей';

  @override
  String get resourcesBasic => 'Основные';

  @override
  String get resourcesAdvanced => 'Расширенные';

  @override
  String get coreGroup => 'Ядро';

  @override
  String get mitmTrustUnknown => 'Статус неизвестен';

  @override
  String get certificate => 'Сертификат';

  @override
  String get mitmNoCertificateTip =>
      'Для расшифровки HTTPS нужен корневой сертификат, который FlClash создаёт на этом устройстве.';

  @override
  String get mitmRunStaleTip =>
      'VPN, возможно, всё ещё использует старый сертификат. Перезапустите VPN.';

  @override
  String get mitmIosInstallSteps =>
      'Откроется страница Safari с запросом на загрузку профиля. Разрешите загрузку и закройте страницу.';

  @override
  String mitmIosRemainingSteps(Object name) {
    return '1. На первом экране «Настроек» нажмите «Профиль загружен» и установите $name в течение 8 минут.\n2. В «Настройки › Основные › Об этом устройстве › Доверие сертификатам» включите полное доверие для $name.\n\nЕсли включена «Защита украденного устройства», устанавливайте в знакомом месте.';
  }

  @override
  String get mitmIosSettingsBackNote =>
      'Если «Настройки» открылись на странице этого приложения, вернитесь на первый экран.';

  @override
  String mitmIosRemoveSteps(Object name) {
    return 'Если вы устанавливали $name, откройте его в разделе «Настройки › Основные › VPN и управление устройством» и удалите.';
  }

  @override
  String get mitmIosDownloadFailed =>
      'Страница Safari не загрузила сертификат. Повторите попытку или экспортируйте сертификат и откройте файл в приложении «Файлы».';

  @override
  String mitmOhosInstallSteps(Object fileName) {
    return '1. Сохраните $fileName там, где его легко найти.\n2. Откроется системная страница сертификатов. Нажмите «Сертификат ЦС» и подтвердите; если система попросит файл, укажите этот.';
  }

  @override
  String mitmOhosRemoveSteps(Object name) {
    return 'Откройте системную страницу сертификатов и удалите там $name.';
  }

  @override
  String mitmOhosPageFailed(Object fileName) {
    return 'Системная страница сертификатов не открылась. Найдите «сертификат» в настройках и установите $fileName там.';
  }

  @override
  String mitmOhosRemovePageFailed(Object name) {
    return 'Системная страница сертификатов не открылась. Найдите «сертификат» в настройках и удалите там $name.';
  }

  @override
  String get generate => 'Создать';

  @override
  String get mitmTrustNotGenerated => 'Не создан';

  @override
  String get notificationLiveUpdate => 'Уведомление в реальном времени';

  @override
  String tunnelAddressRefused(Object address) {
    return 'VPN-адрес «$address» из настроек нельзя использовать. Укажите корректный адрес и префикс.';
  }

  @override
  String tunnelRoutesExceeded(int limit, int count) {
    return 'Система принимает не более $limit маршрутов VPN, а настройкам требуется $count';
  }

  @override
  String get vpnStopTimedOut =>
      'VPN не остановился вовремя и всё ещё работает.';

  @override
  String get coreTitle => 'Ядро';

  @override
  String get inEffect => 'Действует';

  @override
  String get notInEffect => 'Не действует';

  @override
  String get turningOn => 'Включается';

  @override
  String get starting => 'Запускается';

  @override
  String get stopped => 'Остановлено';

  @override
  String get systemProxyDown => 'Прокси не действует';

  @override
  String get tunDown => 'TUN не запущен';

  @override
  String get systemProxyOnDesc =>
      'Приложения, использующие системный прокси, работают через FlClash';

  @override
  String get systemProxyOffDesc =>
      'После включения приложения с системным прокси пойдут через FlClash';

  @override
  String get systemProxyPendingDesc => 'Изменяются сетевые настройки системы';

  @override
  String get systemProxyAdminDesc =>
      'Этот Mac требует пароль администратора для изменения сетевых настроек';

  @override
  String get tunOnDesc =>
      'Трафик всех приложений компьютера идёт через FlClash';

  @override
  String get tunOffDesc =>
      'После включения трафик всех приложений пойдёт через FlClash';

  @override
  String get tunPendingDesc => 'Ожидается разрешение системы';

  @override
  String get tunRefusedDesc =>
      'В разрешении отказано, в этом запуске TUN не используется';

  @override
  String get tunHelperMissingDesc =>
      'Служба Helper недоступна. Переустановите FlClash.';

  @override
  String get tunNotOwnDataDesc =>
      'Папка portable не принадлежит текущей учётной записи Windows';

  @override
  String get authorizeAgain => 'Разрешить снова';

  @override
  String get onAfterStartDesc => 'Включено, подействует после запуска';

  @override
  String get onWhilePausedDesc => 'Включено, в этой сети приостановлено';

  @override
  String get onWithoutConfigDesc =>
      'Включено, подействует с рабочей конфигурацией';

  @override
  String coreMemoryUsed(Object size) {
    return 'Занято памяти: $size';
  }

  @override
  String get corePausedDesc =>
      'Для этой сети задана пауза. Запустится, когда вы её покинете';

  @override
  String get coreWithoutConfigDesc =>
      'Конфигурацию нельзя использовать, все соединения отклоняются';

  @override
  String get currentWifi => 'Текущая сеть Wi-Fi';

  @override
  String get currentNetwork => 'Текущая сеть';

  @override
  String get appsThrough => 'Приложения';

  @override
  String forceRestartDrops(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Будет разорвано $count соединения',
      many: 'Будет разорвано $count соединений',
      few: 'Будут разорваны $count соединения',
      one: 'Будет разорвано $count соединение',
    );
    return '$_temp0';
  }

  @override
  String get asnNotDownloaded =>
      'Не загружено. Загрузится само, когда правило использует ASN';

  @override
  String get geoFileMissing =>
      'Файл отсутствует. Загрузится сам, когда понадобится';

  @override
  String get updateFailedTap => 'Ошибка обновления. Нажмите, чтобы посмотреть';

  @override
  String get addProxyProvider => 'Добавить набор прокси';

  @override
  String get editProxyProvider => 'Изменить набор прокси';

  @override
  String get selectProfile => 'Выберите профиль';

  @override
  String get unused => 'Не используется';

  @override
  String get unaddedProfiles => 'Недобавленные профили';

  @override
  String get noProfileToAddTip =>
      'Сначала добавьте профиль на странице профилей';

  @override
  String confirmDeleteProxyProvider(Object name) {
    return 'Удалить «$name»? Изменится и всё, что его использует.';
  }

  @override
  String get providerSourceMissing => 'Исходный профиль не найден';

  @override
  String get mcpAllowLan => 'Разрешить доступ из LAN';

  @override
  String get mcpAllowTailscale => 'Разрешить доступ из Tailscale';

  @override
  String get mcpLocalNote =>
      'Подключаться могут только приложения на этом устройстве.';

  @override
  String get mcpLanNote =>
      'Соединение не шифруется, поэтому включайте только в доверенных сетях.';

  @override
  String get mcpNote =>
      'Даже когда выключено, ассистент может просматривать записи о соединениях, запускать и останавливать FlClash, переключать узлы, профили и режим.';

  @override
  String get mcpNoteTunnel =>
      'Даже когда выключено, ассистент может просматривать записи о соединениях, останавливать FlClash, переключать узлы, профили и режим.';

  @override
  String get trustedSource => 'Доверенный источник';

  @override
  String get trustedSourceDesc =>
      'Может изменять профили, видеть ключи и захваченный HTTP-трафик';

  @override
  String get privacy => 'Конфиденциальность';

  @override
  String get hide => 'Скрыть';

  @override
  String get copyToken => 'Скопировать токен';

  @override
  String get mcpNeedsVpn => 'Работает, только пока включён VPN.';

  @override
  String get mcpLanRefused =>
      'Для доступа из LAN нужно разрешение «Устройства поблизости». Включите его в настройках приложения.';

  @override
  String get mcpNoLanAddress =>
      'Нет адреса в LAN, поэтому другие устройства не смогут подключиться. Подключитесь к Wi-Fi.';

  @override
  String get mcpTailscaleOff =>
      'Tailscale выключен, поэтому другие устройства не смогут подключиться через него.';

  @override
  String get mcpTailscaleNeedsLogin =>
      'В Tailscale нужно войти, поэтому другие устройства не смогут подключиться через него.';

  @override
  String get mcpTailscaleNeedsApproval =>
      'Это устройство ожидает одобрения администратора Tailscale, поэтому другие устройства не смогут подключиться через него.';

  @override
  String get mcpTailscaleFailed =>
      'Ошибка Tailscale, поэтому другие устройства не смогут подключиться через него.';

  @override
  String get mcpConnect => 'Подключить клиент';

  @override
  String get mcpLan => 'LAN';

  @override
  String get mcpComputer => 'Система компьютера';

  @override
  String get mcpOpenUp =>
      'Подключаться могут только приложения на этом устройстве. Для доступа с компьютера сначала включите «Разрешить доступ из LAN» или «Разрешить доступ из Tailscale».';

  @override
  String get mcpSaveToken => '1. Сохраните токен';

  @override
  String get mcpSaveTokenNote =>
      'Выполните в терминале и вставьте токен, когда появится Token. Файл, в котором он сохраняется, сможете читать только вы. Повторите после пересоздания токена.';

  @override
  String get mcpSaveTokenNotePowerShell =>
      'Выполните в PowerShell и вставьте токен, когда появится Token. Повторите после пересоздания токена.';

  @override
  String mcpAddTo(Object client) {
    return '2. Добавьте в $client';
  }

  @override
  String mcpAddToNote(Object client) {
    return 'Выполните в новом окне терминала и впредь запускайте $client из такого окна.';
  }

  @override
  String mcpAddToNotePowerShell(Object client) {
    return 'Выполните в новом окне PowerShell и впредь запускайте $client из такого окна.';
  }

  @override
  String get mcpByHand => 'Ввести вручную';

  @override
  String get mcpConfigFile => 'Записать в файл конфигурации';

  @override
  String get mcpConfigFileNote =>
      'Сначала сохраните токен, как в шаге 1 для Claude Code или Codex. Как записывать переменную, зависит от клиента, см. его документацию.';

  @override
  String get mcpKeepsOn =>
      'Работает и после закрытия окна, останавливается при выходе из FlClash.';

  @override
  String get mcpNoLanAddressHere =>
      'Нет адреса в LAN, поэтому другие устройства не смогут подключиться. Проверьте подключение к сети.';

  @override
  String get mcpCalls => 'Обращения';

  @override
  String get mcpCallsTotal => 'Всего обращений';

  @override
  String mcpSucceeded(Object percent) {
    return 'Успешно $percent%';
  }

  @override
  String mcpCallsToday(Object calls) {
    return '$calls';
  }

  @override
  String mcpCallsTodayFailed(Object calls, Object failures) {
    return '$calls, ошибок: $failures';
  }

  @override
  String get mcpNoCallsToday => 'Нет обращений';

  @override
  String get mcpClients => 'Клиенты';

  @override
  String get mcpClient => 'Клиент';

  @override
  String mcpAddresses(Object count) {
    return 'Адресов: $count';
  }

  @override
  String get mcpTopTools => 'Частые инструменты';

  @override
  String get mcpTools => 'Инструменты';

  @override
  String mcpFailed(Object count) {
    return 'Ошибок: $count';
  }

  @override
  String get mcpFailures => 'Причины ошибок';

  @override
  String get mcpAverageTime => 'В среднем';

  @override
  String get mcpLongestTime => 'Дольше всего';

  @override
  String get mcpNotTrusted => 'Источник не доверенный';

  @override
  String get mcpWrongArguments => 'Неверные параметры';

  @override
  String get mcpNotAccepted => 'Проверка не пройдена';

  @override
  String get mcpChangedMeanwhile => 'Содержимое уже изменено';

  @override
  String get mcpWrongToken => 'Неверный токен';

  @override
  String get mcpWrongTokenNote =>
      'Запросы с неверным токеном отклоняются и не входят в число обращений.';

  @override
  String get regenerateToken => 'Пересоздать токен';

  @override
  String get regenerateTokenTip =>
      'Текущий токен сразу перестанет действовать. Всем ассистентам, которые его используют, понадобится новый.';

  @override
  String portTaken(Object port) {
    return 'Порт $port уже занят. Выберите другой.';
  }

  @override
  String portNotOpened(Object port) {
    return 'Не удалось открыть порт $port. Выберите другой.';
  }

  @override
  String get mcpPermissionDenied =>
      'Без разрешения «Устройства поблизости» другие устройства не смогут подключиться.';

  @override
  String get profileProxiesSharedTip =>
      'Удаление убирает прокси только из этого профиля.';

  @override
  String get installed => 'Установлено';

  @override
  String get notInstalled => 'Не установлено';

  @override
  String get install => 'Установить';

  @override
  String cliNameTaken(Object path) {
    return '$path принадлежит другой программе, поэтому установить flc нельзя.';
  }

  @override
  String cliInstallTip(Object path) {
    return 'Будет установлено в $path. После этого flc можно использовать в терминале.';
  }

  @override
  String cliRemoveTip(Object path) {
    return 'Установлено в $path. Убрать?';
  }

  @override
  String cliPackaged(Object path) {
    return 'Установлено в $path вместе с FlClash.';
  }

  @override
  String get cliReopenTerminal =>
      'Откройте новый терминал, чтобы пользоваться.';

  @override
  String get cliAddToPath =>
      'Если терминал не находит flc, добавьте эту строку в настройки оболочки';

  @override
  String get addDnsServer => 'Добавить сервер';

  @override
  String get editDnsServer => 'Изменить сервер';

  @override
  String get addDomain => 'Добавить домен';

  @override
  String get editDomain => 'Изменить домен';

  @override
  String get systemDns => 'Системный DNS';

  @override
  String get usedDnsServers => 'Используемые серверы';

  @override
  String dnsServersCount(Object first, Object count) {
    return '$first и другие ($count)';
  }

  @override
  String get dnsFollowRules => 'По правилам';

  @override
  String get dnsExitUnusable => 'В имени есть & или =, для DNS оно не подходит';

  @override
  String get dnsAddressDesc =>
      'Можно указать и адрес, который начинается с https://, tls:// или quic://.';

  @override
  String get dnsServerWholeDesc =>
      'Эту запись нельзя разбить на поля. Она сохранится как есть.';

  @override
  String get dnsAddressInvalid =>
      'Здесь серверы разделяются запятыми, пробелами и точками с запятой, поэтому в адресе их быть не может';

  @override
  String dnsOpeningUnknown(Object opening) {
    return 'Адрес не может начинаться с $opening. Используйте tcp://, tls://, https:// или quic:// либо просто IP-адрес.';
  }

  @override
  String get dnsServerIpOnly => 'Укажите IP-адрес';

  @override
  String get dnsParamsInvalid =>
      'Записывайте параметры как имя=значение и соединяйте их знаком &';

  @override
  String get dnsSpecifiedDomains => 'Указанные домены';

  @override
  String get dnsOtherDomains => 'Остальные домены';

  @override
  String get dnsSpecifiedSeparately => 'Отдельно';

  @override
  String get dnsPolicyOrderDesc =>
      'Проверяются сверху вниз. Среди соседних доменов важнее более точный.';

  @override
  String get dnsParallelDesc =>
      'Опрашиваются одновременно, берётся первый ответ.';

  @override
  String get dnsNoServersDesc =>
      'Если ничего не добавлено, используются собственные серверы ядра.';

  @override
  String get dnsNoServersKept => 'Если ничего не добавлено, замены не будет.';

  @override
  String get dnsDirectDomains => 'Домены прямых соединений';

  @override
  String get dnsProxyServerDomains => 'Домены прокси-серверов';

  @override
  String get dnsServerDomains => 'Домены DNS-серверов';

  @override
  String get dnsProxyServerLoopTip =>
      'Не указано, чем разрешать домены прокси-серверов. Они тоже идут через прокси, и узлы могут не подключиться.';

  @override
  String get dnsProxyServerRequiredTip =>
      'Не указано, чем разрешать домены прокси-серверов, поэтому профиль не загрузится.';

  @override
  String get dnsSpecify => 'Указать';

  @override
  String get dnsFollowRulesDesc =>
      'Если включено «Соблюдать правила», серверы без выхода идут по правилам.';

  @override
  String get advancedSettings => 'Дополнительно';

  @override
  String get otherSettings => 'Прочие настройки';

  @override
  String get notSpecified => 'Не указано';

  @override
  String get landing => 'Выходной прокси';

  @override
  String get landingEmpty => 'Пока не настроено';

  @override
  String landingRowLabel(Object via, Object exit) {
    return 'Вышестоящий $via, выходной прокси $exit';
  }

  @override
  String get landingLoop => 'Ведёт обратно к себе';

  @override
  String get landingDeleted => 'Удалён';

  @override
  String get landingGone => 'Больше нет в подписке';

  @override
  String landingFrontBroken(Object name) {
    return 'Вышестоящий для $name недоступен';
  }

  @override
  String get landingRuleStuck => 'Не удаётся изменить правила';

  @override
  String landingNoUdp(Object name) {
    return '$name не поддерживает UDP';
  }

  @override
  String get landingCannotFollow => 'Не может идти через другой прокси';

  @override
  String get landingVia => 'Вышестоящий';

  @override
  String landingPairedWith(Object name) {
    return 'Уже связан с $name';
  }

  @override
  String get landingNotWithProxy => 'Нельзя вместе с прокси';

  @override
  String get landingNotWithGroup => 'Нельзя вместе с группой';

  @override
  String get landingNotLocal => 'Нельзя с локальным прокси';

  @override
  String get landingNotSelf => 'Нельзя через самого себя';

  @override
  String get landingHasFront => 'У выходного прокси уже есть вышестоящий';

  @override
  String get landingIgnoresFront => 'Его вышестоящий не используется';

  @override
  String landingOwnFront(Object name) {
    return 'Свой вышестоящий: $name';
  }

  @override
  String get landingFromProfile => 'Из подписки';

  @override
  String get landingRefused => 'Соединения отклоняются, а не идут напрямую';

  @override
  String get landingGlobalMode => 'Не действует в глобальном режиме';

  @override
  String get landingTest => 'Тест';

  @override
  String get landingWholePath => 'Весь путь';

  @override
  String get landingSite => 'Сайт';

  @override
  String get landingViewPath => 'Показать путь';

  @override
  String landingNoneFor(Object name) {
    return '$name, без выходного прокси';
  }
}
