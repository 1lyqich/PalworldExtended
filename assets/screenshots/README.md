# Скриншоты для README

В этой папке лежат картинки, которые показывает README.

| Файл | Что на кадре |
|---|---|
| `aurora-overlay.png` | Оверлей Aurora по F10, вкладка «Обзор»: шапка с эмблемой-драконом, версия 1.5.3, карточки с золотыми метками |
| `aurora-settings.png` | Оверлей Aurora, раздел «Мир и осады» |
| `aurora-minimap.png` | Оверлей Aurora, настройки мини-карты и HUD |
| `hud-minimap.png` | HUD: круглая мини-карта с золотым кольцом и уведомления в стиле «Драконье ядро» |

Все четыре картинки — рендер 1600×900 тем же кодом отрисовки, что работает в игре (оверлей — `PalboxUI`, HUD — скрипты `minimapa.lua` и `hud.lua`).

## Как заменить на настоящий кадр из игры

- Разрешение: 1920×1080 или 1600×900, пропорции 16:9.
- Формат: PNG, вес до ~400 КБ на файл (pngquant или TinyPNG).
- Без курсора, лишних окон, оверлеев Discord/Steam и водяных знаков.

```bash
cp мой_скрин.png assets/screenshots/aurora-overlay.png
git add assets/screenshots
git commit -m "readme: real screenshots"
git push
```

Отдельно править `README.md` не нужно: пути к картинкам уже прописаны.

## Скриншоты из Steam

F12 сохраняет кадр в `.jpg` в такую папку:

```
C:\Program Files (x86)\Steam\userdata\<id>\760\remote\1623730\screenshots
```

Дальше два пути: либо снять экран через Win+Shift+S / Print Screen и сохранить как PNG, либо переименовать файл в `.jpg` и поправить расширение в `README.md`.
