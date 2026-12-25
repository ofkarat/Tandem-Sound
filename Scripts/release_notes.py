#!/usr/bin/env python3
# Tandem Sound. © 2026 Karat. All rights reserved. See LICENSE.md.
"""Prints the description of the newest version for its release on GitHub, from Resources/News.json.

The app shows the news from it, in its own language: it finds the three languages in TITLES by their headings and
all the others by the code at the end of theirs.
Usage: release_notes.py > notes.md
"""
import json
import os
import sys

TITLES = {"en": "What's new in %s", "ru": "Что нового в %s", "uk": "Що нового у %s"}
INSTALL = """### Install

1. Download **Tandem-Sound-%(version)s.dmg** below, open it and drag Tandem Sound to Applications.
2. Open Tandem Sound. It is not notarized by Apple, so macOS will block the first launch. Go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway**.
3. Allow Bluetooth and system audio recording when macOS asks. The sound is only passed on to your headphones, nothing is recorded.

macOS 14.2 or later, Apple silicon and Intel.

Already have Tandem Sound? Open About and click Check: the app updates itself.

### Установка

Скачай **Tandem-Sound-%(version)s.dmg** ниже, открой его и перетащи Tandem Sound в «Программы». При первом запуске зайди в **Системные настройки → Конфиденциальность и безопасность** и нажми **«Все равно открыть»**. Потом разреши Bluetooth и запись системного аудио: звук только идёт к твоим наушникам, ничего не записывается.

Tandem Sound уже стоит? Открой «О программе» и нажми «Проверить»: программа обновится сама.

### Встановлення

Завантаж **Tandem-Sound-%(version)s.dmg** нижче, відкрий його й перетягни Tandem Sound у «Програми». Під час першого запуску зайди в **Системні параметри → Приватність і безпека** й натисни **«Усе одно відкрити»**. Потім дозволь Bluetooth і запис системного аудіо: звук тільки йде до твоїх навушників, нічого не записується.

Tandem Sound уже встановлено? Відкрий «Про програму» й натисни «Перевірити»: програма оновиться сама."""


def part(heading: str, story: dict) -> str:
    points = "\n".join("- **%s** %s" % (point["title"], point["text"]) for point in story["points"])
    return "### %s\n\n%s\n\n%s" % (heading, story["intro"], points)


def main() -> None:
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Resources", "News.json")
    with open(path, encoding="utf-8") as f:
        news = json.load(f)
    version, stories = news["versions"][0]["version"], news["versions"][0]["stories"]
    others = {code: name for code, name in news["languages"].items() if code not in TITLES}
    parts = [part(title % version, stories[code]) for code, title in TITLES.items()]
    parts.append(INSTALL % {"version": version})
    parts.append("<details><summary>In %d other languages</summary>" % len(others))
    parts += [part("%s (%s)" % (name, code), stories[code]) for code, name in others.items()]
    parts.append("</details>")
    sys.stdout.reconfigure(encoding="utf-8")
    print("\n\n".join(parts))


if __name__ == "__main__":
    main()
