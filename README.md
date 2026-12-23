<p align="center">
  <picture>
    <source media="(max-width: 600px)" srcset="docs/storefront/cover-mobile.jpg">
    <img src="docs/storefront/cover.jpg" width="100%" alt="Palworld Reborn. Героиня с Палом плывёт к островам. Подземелья, осады и твой отряд Палов.">
  </picture>
</p>

<p align="center"><strong>Русскоязычная сборка для Palworld в Steam.</strong><br>
Подбери Палов для боя с боссом, охоться за редкими образами, а сортировку добычи на базе оставь Коллекционеру.</p>

<p align="center">
  <a href="https://github.com/1lyqich/PalworldExtended/releases/download/v2.3.28/PWE_Setup.exe"><img src="assets/reborn-download.svg" width="292" alt="Скачать лаунчер Palworld Reborn для Windows"></a><br>
  <a href="https://github.com/1lyqich/PalworldExtended/releases/download/v2.3.28/PWE_Setup.exe"><strong>PWE_Setup.exe</strong></a> · 17,5 МБ · Windows 10/11 x64
</p>

## Как начать

1. Установи Palworld в Steam, если игры ещё нет: она не входит в сборку. Закрой игру и, если уже ставил моды, сохрани копию их папок и настроек.
2. Запусти **PWE_Setup.exe**, проверь путь к Palworld в Steam и нажми **Установить**.
3. Запусти игру, войди в мир и нажми <kbd>F10</kbd>. Начать можно с **Прогресс → Задания**.

Номер лаунчера и номер сборки могут отличаться: установщик загружает актуальный клиент. Если лаунчер уже есть, просто проверь обновления у мельницы. [Что изменилось в сборке →](https://github.com/1lyqich/PalworldExtended/releases/latest)

## Кем станешь в этом мире?

[![Раздел «Мастерство»: героиня у кристаллов, список занятий и бонус «Мастер-шахтёр»](docs/storefront/mastery.jpg)](docs/storefront/mastery.jpg)

**Шахтёром, поваром или исследователем.** В Reborn 13 мастерств. У каждого своя шкала опыта и свой бонус: например, мастер-шахтёр повышает эффективность добычи руды.

**Командиром отряда.** В [Палбоксе](assets/palbox.png) можно улучшать Палов сразу на целой странице, а в формациях сохранять состав под следующую вылазку.

**Защитником базы.** Отражай осады и побеждай боссов подземелий ради новых [образов в гардеробе](assets/wardrobe.png). Дома оставь рутину Коллекционеру: укажи, какие ресурсы отправлять в сундуки, а какие продукты в кормушки.

<details>
<summary><strong>Посмотреть Палбокс и гардероб</strong></summary>

[![Палбокс: выбор отряда, страницы хранилища и улучшений](assets/palbox.png)](assets/palbox.png)

[![Гардероб: костюмы, крылья, полные образы и пресеты](assets/wardrobe.png)](assets/wardrobe.png)

</details>

<details>
<summary><strong>Посмотреть лаунчер Reborn</strong></summary>

| [![Лаунчер: дневное оформление](assets/reborn-day.png)](assets/reborn-day.png) | [![Лаунчер: ночное оформление](assets/reborn-night.png)](assets/reborn-night.png) |
| :---: | :---: |
| День | Ночь |

</details>

## А если играем на своём сервере?

Кнопка скачивания устанавливает сборку **игроку**, не серверу. Для серверных возможностей администратору нужна совместимая серверная часть. Обновления с пометкой **«только сервер / server-only»** в папку игры ставить не нужно.

Если тебя позвали на закрытый сервер, адрес и доступ даёт его владелец. Установка клиента сама по себе не подключает тебя к нему.

<details>
<summary><strong>Проверка загрузки и помощь</strong></summary>

У лаунчера нет цифровой подписи. Чтобы проверить скачанный файл, открой PowerShell в папке загрузки:

```powershell
Get-FileHash .\PWE_Setup.exe -Algorithm SHA256
```

Сравни результат с `launcher_sha256` в [манифесте](manifest.txt). Если хеш отличается, не запускай файл.

Для обычной установки нужен интернет. [Полный офлайн-комплект 2.3.22](https://github.com/1lyqich/PalworldExtended/releases/tag/v2.3.22) старше текущего клиента: скачай все три части, распакуй их в одну папку и запусти установщик рядом с `payload`. Для перехода на актуальную сборку понадобится обновление в лаунчере. Архив **Source code** от GitHub не заменяет установщик.

Если установка прервалась, проверь соединение в диагностике лаунчера и повтори обновление. [Сообщить о проблеме](https://github.com/1lyqich/PalworldExtended/issues)

</details>

---

<sub>Palworld Reborn — независимый проект сообщества, не связанный с Pocketpair. HUD Locator — работа whell2. Права на UE4SS, PalSchema и другие моды принадлежат их авторам.</sub>

