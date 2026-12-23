/// Static reference data for the built-in Help screen.
class HelpEntry {
  const HelpEntry(this.key, this.description);
  final String key;
  final String description;
}

class AppHelp {
  AppHelp._();

  static const shortcuts = <HelpEntry>[
    HelpEntry(
      'Ctrl + K',
      'Командная палитра: быстрый поиск по документам, OCR-тексту, тегам и команды действий',
    ),
    HelpEntry('Ctrl + N', 'Создать новый документ'),
    HelpEntry('Ctrl + L', 'Заблокировать хранилище (обычная блокировка)'),
    HelpEntry('Ctrl + ,', 'Открыть настройки'),
    HelpEntry('F1', 'Открыть справку и подсказки по горячим клавишам'),
    HelpEntry(
      'Ctrl + V',
      'Вставить скриншот или файл из буфера обмена — файл попадёт во «Входящие»',
    ),
    HelpEntry(
      'Ctrl + Shift + L',
      'Panic Lock: мгновенная блокировка, затирание ключей, временных файлов и буфера обмена DocRadar',
    ),
    HelpEntry(
      'Drag & Drop',
      'Перетащите PDF или изображения в окно, чтобы создать карточки во «Входящих»',
    ),
    HelpEntry(
      'Виджет Android',
      'Счётчики светофора, три ближайших срока и кнопка «+ Скан» прямо на рабочем столе',
    ),
    HelpEntry(
      'docradar://',
      'QR-ярлыки и ссылки: docradar://doc/<id>, docradar://dossier/<id>, docradar://scan, docradar://registry?filter=urgent',
    ),
  ];

  static const securityFacts = <HelpEntry>[
    HelpEntry(
      'Только локально',
      'Нет облачных бэкендов, аналитики, телеметрии, внешних OCR/LLM и REST-сервисов — приложение полностью работает без интернета',
    ),
    HelpEntry(
      'Шифрование',
      'Argon2id → KEK → DEK; SQLCipher для базы; AES-256-GCM для файлов блоками по 64 КиБ; ключ восстановления из 24 слов',
    ),
    HelpEntry(
      'Временные файлы',
      'Расшифрованные сканы и OCR-временные файлы живут только в изолированной папке vault/tmp и удаляются в finally, при блокировке и Panic Lock',
    ),
    HelpEntry(
      'Синхронизация',
      'LAN HTTPS/WSS с самоподписанным ECDSA P-256 сертификатом и pinning по SHA-256, QR-сопряжение X25519, mDNS _docradar._tcp, WebDAV/папка — только шифрованные файлы',
    ),
    HelpEntry(
      'Журнал',
      'audit_log и комментарии append-only, синхронизируются и экспортируются в XLSX/CSV',
    ),
    HelpEntry(
      'Автообновление',
      'Офлайн: обновления читаются только из локальной папки (по умолчанию updates рядом с настройками), проверяются по SHA-256 и версии; сеть не используется, автоматическая установка — только по явному включению',
    ),
    HelpEntry(
      'Биометрия и Recovery Key',
      'Android: local_auth + аппаратный ключ Android Keystore (biometric_wrapped_dek), 5 неудач → мастер-пароль, инвалидация при смене отпечатков; Recovery Key — 24 слова BIP-39 и печатный PDF-лист с QR; автоблокировка при сворачивании и FLAG_SECURE включены по умолчанию',
    ),
    HelpEntry(
      'Веб-доступ и Portable',
      'Встроенный shelf-сервер отдаёт Flutter Web-клиент с CSP/no-store и Zero-Knowledge API: мастер-пароль и DEK расшифровываются только в RAM браузера, ответы API шифруются HKDF(DEK, web-api-v1); TunnelManager публикует HTTPS через cloudflared/Tailscale с SHA-256 проверкой и Kill Switch. Portable-режим (portable.mode / --portable) хранит все данные и временные файлы в ./data рядом с exe',
    ),
    HelpEntry(
      'ЭЦП, .eml и режим показа',
      'Пары .sig/.p7s автоматически привязываются к родительскому файлу (бейдж ЭЦП) и следуют за ним в ZIP-пакете; .eml импортируется как карточка входящего письма с вложениями; «Режим показа» скрывает меню, поиск, настройки и остальные папки до подтверждения биометрией или паролем; OCR Diff подсвечивает изменения между версиями',
    ),
    HelpEntry(
      'Telegram и Wake-on-LAN',
      'Telegram-уведомления с ПК выключены по умолчанию и отправляют только категорию/срок без номеров и OCR-текста; Android может разбудить офлайн-ПК Magic Packet (102 байта) по MAC из QR-сопряжения',
    ),
  ];

  static const ocrSteps = <HelpEntry>[
    HelpEntry(
      'PDF с текстовым слоем',
      'Извлекается напрямую через pdfrx/pdfium без OCR — быстро и точно',
    ),
    HelpEntry(
      'Сканы PDF и изображения',
      'Windows: встроенный Windows.Media.Ocr (rus+eng), fallback — Tesseract; Android: встроенный Tesseract 5 (rus+eng); Linux: локальный Tesseract',
    ),
    HelpEntry(
      'Качество',
      'Оценка 0–100 по разрешению, объёму и словарным словам; при низком качестве карточка подсвечивается',
    ),
    HelpEntry(
      'Очередь',
      'Ожидающие и неудавшиеся распознавания можно дозапустить одной кнопкой с прогрессом и отменой',
    ),
  ];
}
