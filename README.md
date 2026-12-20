<p align="center">
  <img src="assets/banner.png" alt="Palworld Extended — клиентский модпак для Palworld 1.1.0 (build 6044)" width="100%">
</p>

<p align="center">
  <a href="https://github.com/1lyqich/PalworldExtended/releases/latest"><img src="https://img.shields.io/github/v/release/1lyqich/PalworldExtended?style=flat-square&label=release&color=2563eb" alt="Последний релиз"></a>
  <img src="https://img.shields.io/badge/Palworld-1.1.0%20(build%206044)-4f46e5?style=flat-square" alt="Palworld 1.1.0 (build 6044)">
  <img src="https://img.shields.io/badge/paks-104-0ea5e9?style=flat-square" alt="104 пака">
  <img src="https://img.shields.io/badge/Windows-10%2F11%20x64-334155?style=flat-square" alt="Windows 10/11 x64">
</p>

<p align="center">
  Модпак для игры на своём сервере: квесты, боссы, сложности, скины и крылья.<br>
  Серверная часть в репозиторий не входит. Здесь лежат клиент, лаунчер и обновления к ним.
</p>

## Скриншоты

<table>
  <tr>
    <td width="50%" align="center">
      <img src="assets/screenshots/aurora-overlay.png" alt="Оверлей Aurora" width="100%">
      <br><b>Aurora</b> — меню по F10: задания, карта, настройки
    </td>
    <td width="50%" align="center">
      <img src="assets/screenshots/hud-locator.png" alt="HUD Locator" width="100%">
      <br><b>HUD Locator</b> — метки на палов, игроков, сундуки и яйца, меню по Alt+F6
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img src="assets/screenshots/launcher.png" alt="Лаунчер PWE_Setup" width="100%">
      <br><b>PWE_Setup</b> — установка, проверка и обновление
    </td>
    <td width="50%" align="center">
      <img src="assets/screenshots/gameplay.png" alt="Квесты и боссы" width="100%">
      <br><b>В игре</b> — квесты, боссы и новые сложности
    </td>
  </tr>
</table>

## Что внутри

| Компонент | Что делает |
|---|---|
| **PalworldExtended Balanced 1.5.3** | Квесты, боссы, сложности и правки баланса. Прогресс заданий хранит сервер, у каждого игрока он свой. |
| **Aurora (PalboxUI)** | Оверлей по **F10**: задания, карта, настройки. |
| **HUD Locator 2.14.1** | Метки на палов, игроков, сундуки, яйца и реликвии. Меню по **Alt+F6**. Автор — whell2. |
| **104 пака** | 81 скин крыльев, 8 скинов тела, 7 причёсок, а также сеты, оружие, мечи, золотые скины, Plasma Multicutter и уровни крыльев. |
| **Ядро** | UE4SS 4.0.0 и PalSchema 0.6.72. |

Задания считает сервер. Адрес моста берётся из IP сервера, порт 27100/TCP. Подробности лежат в `README_RU.txt` внутри архива.

## Установка

1. Скачай **PWE_Setup.exe** со страницы [релизов](https://github.com/1lyqich/PalworldExtended/releases/latest).
2. Запусти его. Palworld лаунчер найдёт сам через Steam. Если игра стоит в `Program Files`, понадобятся права администратора — лаунчер попросит их сам.
3. Нажми «Установить» и разреши загрузку из интернета. Скачается около 1.3 ГБ: ядро мода и сжатые паки. Каждый файл сверяется по SHA-256.

Игру перед установкой закрой. При следующих запусках лаунчер проверяет обновления и докачивает только изменившиеся файлы.

> **Что нужно:** Windows 10/11 x64, Steam-версия Palworld 1.1.0.106683 (build 6044), около 5 ГБ на диске.

### Медленный интернет

В том же релизе есть офлайн-архив `PalworldExtended_ClientPack_6044_offline.zip` (1.14 ГБ). Распакуй его целиком в короткую папку вроде `C:\PWE_ClientPack` и запусти `PWE_Setup.exe` оттуда — установка пойдёт с диска. Обновления после неё ставятся через лаунчер как обычно.

## Обновления

Лаунчер сверяет `manifest.txt` с файлами на диске:

- скрипты и конфиги качаются поштучно из `client/`, только изменившиеся; ядро идёт в 8 потоков, паки — по очереди;
- паки лежат в релизах `paks-vN` в сжатом виде (`.zz`), качаются тоже только изменившиеся;
- в лаунчере три вкладки: «Обзор» — статус, обновления и кнопки, «Журнал» — что делает установщик, «О моде» — что лежит в сборке;
- если вышла новая версия лаунчера, он подменит себя при выходе.

Вручную всё то же самое доступно кнопкой «Обновить» или ключами:

| Ключ | Действие |
|---|---|
| `PWE_Setup.exe /check` | проверить, есть ли обновление, и выйти |
| `PWE_Setup.exe /update` | обновить модпак |
| `PWE_Setup.exe /online` | установить модпак из интернета |
| `PWE_Setup.exe /install` | установить из папки `payload` рядом с лаунчером (так работает офлайн-архив) |
| `PWE_Setup.exe /uninstall` | удалить файлы модпака |
| `PWE_Setup.exe /clean` | очистить папку игры от модов и посторонних файлов |

Ещё есть `/quiet` (без окна, вывод в консоль), `/game <путь>` (указать папку игры вручную) и `/repo <url>` (другой репозиторий обновлений).

## Частые вопросы

**Windows пишет «Неизвестный издатель».** Так и должно быть: `PWE_Setup.exe` подписан самоподписанным сертификатом «Palworld Extended Team». Как добавить его в доверенные, написано в `README_RU.txt` внутри архива.

**Лаунчер просит права администратора.** Они нужны, только если Palworld установлен в `Program Files`. Отмена запроса ничего не ломает.

**«Игра сейчас запущена».** Закрой Palworld и нажми кнопку ещё раз.

**Хочу всё снести.** Кнопка «Очистить игру» возвращает папку игры к ванильному состоянию, как после проверки целостности в Steam. Сохранения остаются на месте.

**Где лог установки.** `install_log.txt` рядом с `PWE_Setup.exe`.

## Устройство репозитория

| Путь | Что это |
|---|---|
| `manifest.txt` | версия, список файлов с SHA-256 и ссылками; этот файл читает лаунчер |
| `client/` | ядро мода: скрипты, конфиги, PalSchema, PalboxUI, HUD Locator, `dwmapi.dll`, `UE4SS.dll` |
| `dist/PWE_Setup.exe` | собранный лаунчер; из него лаунчер и обновляет сам себя |
| `installer/` | исходники лаунчера: C++ Win32 + GDI+, распаковка через miniz |
| `paks_state.json`, `paks_version.txt` | версия и SHA-256 паков |
| `tools/publish.py` | публикация: синк `client/`, сжатие и заливка паков, манифест, коммит, push |
| `assets/` | картинки для README |

<details>
<summary><b>Как выпустить обновление</b></summary>

```bash
python tools/publish.py --version 2.3.0 --notes "что нового"
```

Токен берётся из `GITHUB_TOKEN` или `C:/PalworldMods/pwe_github_token.txt` (fine-grained PAT, право Contents: Read and write). Скрипт смотрит, что изменилось: если паки не менялись, они не заливаются; если менялись — уходят в новый релиз `paks-vN`.

</details>

## Оговорки

- Только свой или приватный сервер. На официальных серверах и в публичных сессиях моды запрещены.
- С Pocketpair проект не связан. Права на UE4SS, PalSchema, HUD Locator и другие сторонние моды принадлежат их авторам.

<p align="center"><sub>Palworld Extended · клиентский модпак для Palworld 1.1.0 (build 6044)</sub></p>
