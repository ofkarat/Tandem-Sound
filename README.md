<p align="center">
  <img src="docs/images/banner.png" alt="Tandem Sound: two pairs of headphones on one Mac" width="100%">
</p>

<p align="center">
  <b>English</b> · <a href="#tandem-sound-по-русски">Русский</a> · <a href="#tandem-sound-українською">Українська</a><br><br>
  <a href="../../releases/latest"><b>Download for Mac</b></a> ·
  <a href="CHANGELOG.md">What's new</a> ·
  <a href="https://t.me/ofkarat">Telegram</a> ·
  <a href="https://www.instagram.com/ofkarat/">Instagram</a>
</p>

# Tandem Sound: connect two pairs of headphones to one Mac

A free macOS app for two people and one Mac. Connect two pairs of AirPods or any other Bluetooth headphones and watch a movie together. The volume keys of the Mac turn both, and whoever wants it quieter gets a volume of their own. Or listen to different things: a movie for one, music for the other.

<p align="center">
  <img src="docs/images/together.png" alt="Two pairs of AirPods connected to one Mac, one of them with a volume of its own" width="82%">
</p>

## Together

- **Two and more pairs at once.** AirPods, Beats, Sony, JBL, speakers: whatever your Mac can pair with. One button connects the two you always listen with.
- **The volume keys work.** The keys of the Mac and the slider in its menu bar turn the headphones, everybody's at once. Take them off, and the Mac is as loud as it was before.
- **Or a volume for each.** Loud for one, quiet for the other: one switch on the card, and that pair has a slider of its own.
- **Laugh at the same moment.** Different headphones are late by different amounts. The quick ones wait for the slow ones, so nobody hears the joke first.
- **Let's talk.** One button turns it down for everybody and brings it back when you have talked it over.
- **Sleep timer.** Choose the minutes and see how many are left. In the last one the sound fades away, and only for the one who sleeps.
- **Tonight.** Movie for two, to each their own, or a night show: everything set with one button.

<p align="center">
  <img src="docs/images/demo.png" alt="The volume keys of the Mac turn two pairs of AirPods at once, and one switch gives a pair a volume of its own" width="380">
</p>

## To each their own

<p align="center">
  <img src="docs/images/own.png" alt="A different app in each pair of headphones on a Mac" width="82%">
</p>

- Choose which app plays in which headphones. The sounds never mix.
- A volume for every app, from 0 to 200%.
- Some apps can be left alone, calls for example: they play where the Mac itself plays.

## Equalizer

<p align="center">
  <img src="docs/images/equalizer.png" alt="System-wide equalizer for headphones on a Mac" width="82%">
</p>

- Ten sliders and 22 well-known presets, from Acoustic to Vocal Booster. Or move the sliders and save a sound of your own.
- The list of presets is right on the card of every pair, one click away.
- Separate for every pair of headphones, and for the Mac itself: built-in speakers, wired headphones, USB, HDMI.
- Never crackles: when a preset gets too loud, the level goes down by itself, and only by as much as it needs.

## The menu bar, put together by you

The panel in the menu bar consists of blocks: the talk, everybody's headphones, the volume for all, the evening, the apps. All headphones stand in one list: connect one pair or both, see the battery of the earbuds and of the case, and give a volume of its own to whoever wants it quieter. Take a ready-made layout or switch on what you need and drag the blocks into your own order. The picture next to it changes at once.

<p align="center">
  <img src="docs/images/menu.png" alt="Putting together the menu bar panel of Tandem Sound from blocks" width="82%">
</p>

Duet, Light, Dark, Movie Theater with a velvet curtain, and Vinyl: take one theme for the day and another for the night if you like. Each has an app icon to match.

<p align="center">
  <img src="docs/images/themes.png" alt="The menu bar panel of Tandem Sound in five themes: Duet, Light, Dark, Movie Theater and Vinyl" width="100%">
</p>

## And also

- You decide what the red button does: the app stays in the Dock, goes up into the menu bar and leaves the Dock, or quits. In the first two cases the sound goes on for everybody. When the app quits, the music stays in the headphones as well: macOS goes on playing there by itself, but for one pair only.
- Can open together with the Mac. It does so only when you turn it on.
- One red button brings all settings back to how they were on the first day. It asks first, and it only works when something has been changed.
- After the Mac has slept, everything plays as before.
- Your headphones keep the name you gave them and have the same icon as in the Bluetooth menu of the Mac. The battery of the earbuds and of the case is on every card and in the menu bar.
- Mono for those who share one pair, balance, a volume limit for children.
- ⌃⌥⌘T is "Let's talk", ⌃⌥⌘M mutes everybody, ⌃⌥⌘C connects both pairs, ⌃⌥⌘↑ and ⌃⌥⌘↓ change the volume. Choose another beginning or other keys, and one button puts them all back.
- 40 languages. The app speaks the language of your Mac, or any other you choose.
- Built with Swift and C for macOS. No drivers, subscriptions, ads, accounts or tracking.

## Install

Requires macOS 14.2 or later. Works on Apple silicon and Intel.

1. Download `Tandem-Sound-<version>.dmg` from the [latest release](../../releases/latest).
2. Open it and drag Tandem Sound to Applications.
3. Open Tandem Sound. The app is not notarized by Apple, so macOS will block the first launch. Go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway**.
4. Allow Bluetooth and system audio recording when macOS asks. The second one sounds scary, but without it macOS gives no app the sound of others. I pass the sound on and record nothing.

You only need to do this once. New versions are installed from inside the app.

## Questions

**How do I connect two AirPods to one Mac?**
Pair both once in System Settings → Bluetooth. Then open Tandem Sound and press "Connect" next to each. The next time one button, "Connect both", is enough.

**Is there Share Audio on a Mac?**
Not like on the iPhone. macOS can send one sound to two pairs through a Multi-Output Device in Audio MIDI Setup, but then the volume keys stop working and everybody hears the same. In Tandem Sound the keys work, and each pair can have a volume, an equalizer and an app of its own.

**Why do the volume keys not work with two pairs of headphones?**
A Multi-Output Device has no volume, so macOS has nothing to turn: the keys do nothing, and the slider in the menu bar is gray. With Tandem Sound they turn all headphones at once, without any setup and without extra permissions.

**How do I set a different volume for each pair of headphones?**
Turn on "Own volume" on the card of a pair, and it gets a slider of its own. The volume on the headphones themselves works as well: whoever turns it there changes only what they hear.

**Can two people listen to different things on one Mac?**
Yes. Choose an app on each card, or press "To each their own" while both apps are playing.

**Is the sound in sync with the picture?**
Bluetooth is always a little late, usually by 0.1 to 0.3 seconds. Between the headphones Tandem Sound evens the delay out by itself, and you can correct it by hand. Against the picture it helps to shift the sound in the player: VLC and IINA can do that.

**Does it work with one pair?**
Yes, as an equalizer and as a volume mixer for apps.

**How many pairs can I connect?**
Bluetooth manages two or three well. More may begin to stutter, and that is not something an app can change.

## Privacy

The sound stays on your Mac: it goes from your apps to your headphones and nowhere else. Tandem Sound connects to the internet for updates only: once a day it asks GitHub whether there is a new version, and downloads it if you agree. You can turn the daily check off in About. The log stays on your Mac and only goes back seven days.

## Support the project

Tandem Sound is free, and I want to keep it that way. If it has saved your evening from an argument about whose headphones matter more, you can buy me a coffee. I promise to drink it without a sound.

| Network | Coins | Address |
| --- | --- | --- |
| TRON (TRC-20) | USDT | `TXtfWdscD8mvumh8SzhXg8zQvtg5biB7jR` |
| BNB Smart Chain (BEP-20) | BNB, USDT, USDC | `0x7377C8F47a56203Da955e5f089F87524CCDE9479` |
| Ethereum (ERC-20) | ETH, USDT, USDC | `0x7377C8F47a56203Da955e5f089F87524CCDE9479` |
| Bitcoin | BTC | `bc1qpf6652uylwk0uxdnpel9dv8mfka5kmygxsgz7a` |
| Solana (SPL) | SOL, USDC, USDT | `BLSXYZVqeC4nM7Wr4wiaKUnCPbZqSo7PooWaiLE8pbJC` |
| TON | GRAM, USDT | `UQAh6CJCNZZ-1WiuQBYbqWzjlsU2wlkD-NPeQn6f_TdBQ2_Q` |

Please check the network before sending: a transfer over another network cannot be returned. A star on GitHub costs nothing and makes my day too.

Found a bug or have an idea? Open an [issue](../../issues) or write to me on [Telegram](https://t.me/ofkarat).

---

# Tandem Sound по-русски

**Две пары наушников на одном Маке: общий звук, своя громкость у каждого.**

Бесплатная программа для macOS, для двоих и одного Мака. Подключи две пары AirPods или любых других Bluetooth-наушников и смотрите фильм вместе. Клавиши громкости Мака работают для обеих пар, а кому нужно потише, у того будет своя громкость. Или слушайте разное: одному фильм, другому музыка.

[**Скачать для Mac**](../../releases/latest)

## Вместе

- **Две пары и больше одновременно.** AirPods, Beats, Sony, JBL, колонки: всё, что подключается к Маку. Те две, с которыми вы всегда слушаете, подключает одна кнопка.
- **Клавиши громкости работают.** Клавиши Мака и ползунок в его строке меню меняют звук в наушниках, сразу у всех. А когда наушники сняты, Мак звучит так же громко, как до них.
- **Или своя громкость у каждого.** Одному громко, другому тихо: один тумблер на карточке, и у этой пары свой ползунок.
- **Смеяться одновременно.** Разные наушники опаздывают по-разному. Быстрые ждут медленных, и никто не слышит шутку первым.
- **Поговорим.** Одна кнопка делает тише у всех и возвращает звук, когда всё обсудили.
- **Таймер сна.** Выбираешь минуты и видишь, сколько их осталось. В последнюю звук плавно затихает, и только у того, кто спит.
- **Сегодня вечером.** Кино вдвоём, каждому своё или ночной сеанс: всё настроится одной кнопкой.

## Каждому своё

- Выбери, какая программа играет в каких наушниках. Звуки не смешиваются.
- Своя громкость у каждой программы, от 0 до 200%.
- Какие-то программы можно не трогать, например звонки: они играют там же, где сам Мак.

## Эквалайзер

- Десять ползунков и 22 знакомых пресета, от «Акустической» до «Больше вокала». Или подвинь ползунки и сохрани свой звук.
- Список пресетов прямо на карточке каждой пары, никуда переходить не нужно.
- Отдельный для каждой пары и для самого Мака: динамики, проводные наушники, USB, HDMI.
- Не хрипит: если пресет становится слишком громким, уровень снижается сам, и ровно настолько, насколько нужно.

## Строка меню: собери окошко сам

Окошко в строке меню состоит из блоков: разговор, наушники каждого, громкость для всех, вечер, программы. Все наушники стоят одним списком: подключаешь одну пару или обе, видишь заряд наушников и кейса, а кому нужно потише, тому даёшь свою громкость. Возьми готовую схему или включи нужное и перетащи блоки в свой порядок. Рисунок рядом меняется сразу.

Пять тем: «Дуэт», «Светлая», «Тёмная», «Кинозал» с бархатным занавесом и «Винил». Можно выбрать одну на день и другую на ночь. К каждой есть свой значок программы.

## А ещё

- Ты решаешь, что делает красная кнопка: программа остаётся в Dock, уходит в строку меню и не занимает место в Dock или закрывается совсем. В первых двух случаях звук играет дальше у всех. Если закрыть программу, музыка тоже остаётся в наушниках: дальше играет сама macOS, но только в одну пару.
- Программа может открываться вместе с Маком. Но только если ты сам это включишь.
- Одна красная кнопка возвращает все настройки к первому дню. Сначала переспросит, а работает, только если что-то менялось.
- Мак поспал и проснулся, а всё играет как раньше.
- Наушники называются так, как их назвал ты, а значок у них тот же, что в меню Bluetooth на Маке. Заряд наушников и кейса виден на карточке и в строке меню.
- Моно для тех, у кого один комплект на двоих, баланс, предел громкости для детей.
- ⌃⌥⌘T это «Поговорим», ⌃⌥⌘M выключает звук у всех, ⌃⌥⌘C подключает обе пары, ⌃⌥⌘↑ и ⌃⌥⌘↓ меняют громкость. Выбери другое начало или другие клавиши, а одна кнопка вернёт всё как было.
- 40 языков. Программа говорит на языке твоего Мака или на любом другом, который ты выберешь.
- Без драйверов, подписок, рекламы, аккаунтов и слежки.

## Как установить

Нужна macOS 14.2 или новее, подходит для Apple Silicon и Intel.

1. Скачай `Tandem-Sound-<версия>.dmg` из [последнего выпуска](../../releases/latest).
2. Открой его и перетащи Tandem Sound в «Программы».
3. Открой Tandem Sound. Программа не заверена в Apple, поэтому первый запуск macOS остановит. Зайди в **Системные настройки → Конфиденциальность и безопасность**, прокрути вниз и нажми **«Все равно открыть»**.
4. Разреши Bluetooth и запись системного аудио, когда macOS спросит. Второе звучит страшно, но без него macOS никому не отдаёт звук чужих программ. Я только передаю звук и ничего не записываю.

Это нужно сделать один раз. Новые версии ставятся прямо из программы.

## Вопросы

**Как подключить две пары AirPods к одному Маку?**
Добавь обе один раз в Системных настройках → Bluetooth. Потом открой Tandem Sound и нажми «Подключить» у каждой. В следующий раз хватит одной кнопки «Подключить обе».

**Есть ли на Маке «Поделиться аудио»?**
Такой функции, как на iPhone, нет. macOS умеет отправить один звук в две пары через «Устройство с несколькими выходами» в «Настройке Audio-MIDI», но тогда не работают клавиши громкости и все слышат одно и то же. В Tandem Sound клавиши работают, а у каждой пары может быть своя громкость, свой эквалайзер и своя программа.

**Почему с двумя парами наушников не работают клавиши громкости?**
У «Устройства с несколькими выходами» нет громкости, и macOS нечего менять: клавиши молчат, а ползунок в строке меню серый. С Tandem Sound они меняют звук сразу во всех наушниках, ничего настраивать не нужно и лишних разрешений тоже.

**Как сделать разную громкость в двух наушниках?**
Включи «Своя громкость» на карточке пары, и у неё появится свой ползунок. Громкость на самих наушниках тоже работает: кто крутит её там, меняет звук только себе.

**Можно ли слушать разное на одном Маке?**
Да. Выбери программу на каждой карточке или нажми «Каждому своё», пока играют обе.

**Звук не отстаёт от картинки?**
Bluetooth всегда немного опаздывает, обычно на время от 0,1 до 0,3 секунды. Между наушниками задержку выравнивает сам Tandem Sound, а подправить её можно вручную. Если звук отстаёт от картинки, сдвинь его в плеере: это умеют VLC и IINA.

**С одной парой работает?**
Да, как эквалайзер и как микшер громкости программ.

**Программа следит за мной?**
Нет. Звук идёт от программ к наушникам и никуда больше. Раз в сутки она спрашивает у GitHub, нет ли новой версии, и это можно выключить. Журнал лежит только на твоём Маке и хранит последние семь дней.

**Поддержать меня** можно по адресам из [таблицы выше](#support-the-project). Обещаю пить кофе беззвучно. Нашёл ошибку или есть идея, пиши в [Telegram](https://t.me/ofkarat).

---

# Tandem Sound українською

**Дві пари навушників на одному Маку: спільний звук, своя гучність у кожного.**

Безплатна програма для macOS, для двох і одного Мака. Під’єднай дві пари AirPods або будь-яких інших Bluetooth-навушників і дивіться фільм разом. Клавіші гучності Мака працюють для обох пар, а кому треба тихіше, той матиме власну гучність. Або слухайте різне: одному фільм, іншому музика.

[**Завантажити для Mac**](../../releases/latest)

## Разом

- **Дві пари й більше одночасно.** AirPods, Beats, Sony, JBL, колонки: усе, що під’єднується до Мака. Ті дві, з якими ви завжди слухаєте, під’єднує одна кнопка.
- **Клавіші гучності працюють.** Клавіші Мака й повзунок у його рядку меню змінюють звук у навушниках, одразу в усіх. А коли навушники знято, Мак звучить так само гучно, як до них.
- **Або своя гучність у кожного.** Одному гучно, іншому тихо: один тумблер на картці, і ця пара має власний повзунок.
- **Сміятися одночасно.** Різні навушники запізнюються по-різному. Швидкі чекають на повільні, і ніхто не чує жарт першим.
- **Поговоримо.** Одна кнопка робить тихіше в усіх і повертає звук, коли все обговорили.
- **Таймер сну.** Обираєш хвилини й бачиш, скільки їх лишилося. В останню звук плавно затихає, і тільки в того, хто спить.
- **Сьогодні ввечері.** Кіно вдвох, кожному своє або нічний сеанс: усе налаштується однією кнопкою.

## Кожному своє

- Обери, яка програма грає в яких навушниках. Звуки не змішуються.
- Своя гучність у кожної програми, від 0 до 200%.
- Якісь програми можна не чіпати, наприклад дзвінки: вони грають там само, де сам Мак.

## Еквалайзер

- Десять повзунків і 22 знайомі пресети, від «Акустичної музики» до «Більше вокалу». Або посунь повзунки й збережи свій звук.
- Список пресетів просто на картці кожної пари, нікуди переходити не треба.
- Окремий для кожної пари й для самого Мака: динаміки, дротові навушники, USB, HDMI.
- Не хрипить: якщо пресет стає заголосним, рівень знижується сам, і рівно настільки, наскільки потрібно.

## Рядок меню: збери віконце сам

Віконце в рядку меню складається з блоків: розмова, навушники кожного, гучність для всіх, вечір, програми. Усі навушники стоять одним списком: під’єднуєш одну пару або обидві, бачиш заряд навушників і кейса, а кому треба тихіше, тому даєш власну гучність. Візьми готову схему або ввімкни потрібне й перетягни блоки у свій порядок. Малюнок поруч змінюється одразу.

П’ять тем: «Дует», «Світла», «Темна», «Кінозал» з оксамитовою завісою і «Вініл». Можна обрати одну на день та іншу на ніч. До кожної є своя іконка програми.

## І ще

- Ти вирішуєш, що робить червона кнопка: програма залишається в Dock, іде в рядок меню й не займає місця в Dock або закривається зовсім. У перших двох випадках звук грає далі в усіх. Якщо закрити програму, музика теж лишається в навушниках: далі грає сама macOS, але тільки в одну пару.
- Програма може відкриватися разом із Маком. Але тільки якщо ти сам це ввімкнеш.
- Одна червона кнопка повертає всі налаштування до першого дня. Спершу перепитає, а працює, тільки якщо щось змінювалося.
- Мак поспав і прокинувся, а все грає як раніше.
- Навушники звуться так, як їх назвав ти, а значок у них той самий, що в меню Bluetooth на Маку. Заряд навушників і кейса видно на картці та в рядку меню.
- Моно для тих, у кого один комплект на двох, баланс, межа гучності для дітей.
- ⌃⌥⌘T це «Поговоримо», ⌃⌥⌘M вимикає звук в усіх, ⌃⌥⌘C під’єднує обидві пари, ⌃⌥⌘↑ і ⌃⌥⌘↓ змінюють гучність. Обери інший початок або інші клавіші, а одна кнопка поверне все як було.
- 40 мов. Програма говорить мовою твого Мака або будь-якою іншою, яку ти обереш.
- Без драйверів, підписок, реклами, акаунтів і стеження.

## Як установити

Потрібна macOS 14.2 або новіша, підходить для Apple Silicon та Intel.

1. Завантаж `Tandem-Sound-<версія>.dmg` з [останнього випуску](../../releases/latest).
2. Відкрий його й перетягни Tandem Sound у «Програми».
3. Відкрий Tandem Sound. Програму не завірено в Apple, тому перший запуск macOS зупинить. Зайди в **Системні параметри → Приватність і безпека**, прокрути вниз і натисни **«Усе одно відкрити»**.
4. Дозволь Bluetooth і запис системного аудіо, коли macOS запитає. Друге звучить страшно, але без нього macOS нікому не віддає звук чужих програм. Я тільки передаю звук і нічого не записую.

Це потрібно зробити один раз. Нові версії встановлюються прямо з програми.

## Питання

**Як під’єднати дві пари AirPods до одного Мака?**
Додай обидві один раз у Системних параметрах → Bluetooth. Потім відкрий Tandem Sound і натисни «Під’єднати» біля кожної. Наступного разу вистачить однієї кнопки «Під’єднати обидві».

**Чи є на Маку Share Audio, як на iPhone?**
Такої функції немає. macOS уміє надіслати один звук у дві пари через Multi-Output Device в Audio MIDI Setup, але тоді не працюють клавіші гучності і всі чують те саме. У Tandem Sound клавіші працюють, а кожна пара може мати свою гучність, свій еквалайзер і свою програму.

**Чому з двома парами навушників не працюють клавіші гучності?**
Multi-Output Device не має гучності, і macOS нема чого змінювати: клавіші мовчать, а повзунок у рядку меню сірий. З Tandem Sound вони змінюють звук одразу в усіх навушниках, нічого налаштовувати не треба й зайвих дозволів теж.

**Як зробити різну гучність у двох навушниках?**
Увімкни «Своя гучність» на картці пари, і в неї з’явиться власний повзунок. Гучність на самих навушниках теж працює: хто крутить її там, змінює звук лише собі.

**Чи можна слухати різне на одному Маку?**
Так. Обери програму на кожній картці або натисни «Кожному своє», доки грають обидві.

**Звук не відстає від картинки?**
Bluetooth завжди трохи запізнюється, зазвичай на час від 0,1 до 0,3 секунди. Між навушниками затримку вирівнює сам Tandem Sound, а підправити її можна вручну. Якщо звук відстає від картинки, посунь його в плеєрі: це вміють VLC та IINA.

**З однією парою працює?**
Так, як еквалайзер і як мікшер гучності програм.

**Програма стежить за мною?**
Ні. Звук іде від програм до навушників і нікуди більше. Раз на добу вона питає в GitHub, чи немає нової версії, і це можна вимкнути. Журнал лежить тільки на твоєму Маку і зберігає останні сім днів.

**Підтримати мене** можна за адресами з [таблиці вище](#support-the-project). Обіцяю пити каву беззвучно. Знайшов помилку або маєш ідею, пиши в [Telegram](https://t.me/ofkarat).

---

## License

© 2026 Karat. All rights reserved.

You may use Tandem Sound free of charge on any Mac, including at work. The source code is published so that you can see what the app does. You may not change, redistribute or sell it. See [LICENSE.md](LICENSE.md) and [NOTICE.md](NOTICE.md).

Tandem Sound is not affiliated with Apple. AirPods, Beats, Mac, iPhone and macOS are trademarks of Apple Inc. Other names belong to their owners.
