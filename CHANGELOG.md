# ForeverTrading

## v1.1.5

**New**
- **Sorting**: click a column's title to sort the list by it, again for the other way round, a third time for the list's own order (undercut auctions first and so on). Now on the Sell page too (your bags and your auctions) and in the craft queue; **by type** in the Item column puts the auction house's categories under headings. The choice is kept between sessions. Thanks: kernelplv (#3).
- **Calculator**: the button in the header, or `/ft calc`. Money sums as you write them: `12g 50s * 20 - 15%`, `1,204g`, `5k g`, `12 gold 50 silver` (Russian units too). Shift+click an item (bags, the auction house, chat links, ForeverTrading's lists) or Alt+click it in ForeverTrading: its price - the lowest lot, the median, the fair price or what a vendor pays. Under the result: what is left after the auction house's cut. Enter or `=` keeps it in the history; a click on a line of the history puts it back. The input is three lines tall and scrolls.
- **The auction house cut in Settings** (Prices): 5% at your faction's auction house, 15% at Blackwater, or numbers of your own. It is no longer learned from sale letters - that made Blackwater's sales count at 5%. `/ft cut` shows the cuts and the deposits. Thanks: nabokov93 (#2).
- **Two prices at each auction house**: item tooltips show your faction's auction house and Blackwater, each with its lowest lot and its median - what it sold for there in the last 14 days, or its day lows of the last week.
- **Honest deals between the houses** (Signals > Deals > Between houses): both prices shown and the deal counts on the lower one, only where the item really sells or holds its price - no more 999g lots nobody buys - with the deposit of the house it is sold at. Resale deals cover a lost deposit too. Thanks: nabokov93 (#2).
- **Several at once**: on the Sell page identical items that don't stack are one row with how many you have - post several at once, each its own auction.
- **TradeSkillMaster** as a price source (Settings > Sources, off by default): the prices TSM's desktop app downloads go into the history at each login, and while an item's own history is short TSM's market value and the region's sales stand in. Thanks: Dragoy (PR #1).
- **Price history in the exchange** (Settings > Exchange > Price history too, off by default): someone who hasn't seen the market gets the closing prices of the last 3 days along with the exchange - signals and resale deals work at once. Both sides need 1.1.5.
- **Settings > Thanks**: nabokov93, kernelplv, Dragoy (GitHub); special thanks to Tyoma (YouTube).

**Changes**
- Mastercraft is off by default (Settings > Sources); if it was on for you, it stays on.
- What's new and the tour show the new things.

**Fixes**
- With TradeSkillMaster installed a click on an item in ForeverTrading opens it (TSM took it into its own search), and "Open ForeverTrading instead of the auction house window" hides TSM's window too (it stayed over ForeverTrading).
- What's new: the text no longer runs over the next lines when the window is moved.

**Новое**
- **Сортировка**: щелчок по заголовку колонки сортирует список, ещё один — в обратную сторону, третий возвращает обычный порядок (перебитые лоты первыми и т. п.). Теперь и на «Продаже» (сумки и ваши лоты), и в очереди крафта; **по типу** в колонке «Предмет» — категории аукциона под заголовками. Выбор запоминается. Спасибо: kernelplv (#3).
- **Калькулятор**: кнопка в шапке или `/ft calc`. Расчёты в деньгах так, как вы их пишете: `12з 50с * 20 - 15%`, `1,204з`, `5к з`, `12 зол 50 сер`. Shift+клик по предмету (сумки, аукцион, ссылки в чате, списки ForeverTrading) или Alt+клик в ForeverTrading — его цена: минимальный лот, медиана, справедливая или у торговца. Под результатом — что останется после комиссии аукциона. Enter или `=` сохраняет результат в историю, щелчок по строке истории возвращает его. Строка ввода — на три строки, с прокруткой.
- **Комиссия аукциона в настройках** («Цены»): 5% у аукциона фракции, 15% у Черноводья или свои цифры. Больше не берётся из писем о продажах — из-за этого продажи у Черноводья считались с 5%. `/ft cut` показывает комиссии и залоги. Спасибо: nabokov93 (#2).
- **Две цены на каждом аукционе**: в подсказке предмета — аукцион фракции и Черноводье, у каждого минимальный лот и медиана: цены продаж там за последние 14 дней или дневные минимумы за неделю.
- **Честные сделки между аукционами** («Сигналы > Сделки > Между аукционами»): видны обе цены, сделка считается по меньшей и только там, где товар правда продаётся или держит цену, — без лотов по 999з, которые никто не покупает, — и с залогом аукциона, где продаёте. Сделки на перепродажу тоже покрывают пропавший залог. Спасибо: nabokov93 (#2).
- **Сразу несколько**: на «Продаже» одинаковые нестакающиеся вещи — одна строка с количеством; можно выставить сразу несколько, каждую отдельным лотом.
- **TradeSkillMaster** как источник цен («Настройки > Источники данных», по умолчанию выключено): цены, которые скачивает приложение TSM, при каждом входе попадают в историю, а пока своей истории у предмета мало, в ход идут рыночная цена TSM и продажи по региону. Спасибо: Dragoy (PR #1).
- **История цен в обмене** («Настройки > Обмен > Также историю цен», по умолчанию выключено): тот, кто ещё не видел рынок, получает при обмене цены закрытия за 3 дня — сигналы и перепродажа работают сразу. Нужен 1.1.5 у обоих.
- **«Настройки > Благодарность»**: nabokov93, kernelplv, Dragoy (GitHub); отдельная благодарность — Tyoma (YouTube).

**Изменения**
- Mastercraft по умолчанию выключен («Настройки > Источники данных»); если у вас он был включён, он останется включённым.
- «Что нового» и обучение показывают новинки.

**Исправления**
- С установленным TradeSkillMaster щелчок по предмету в ForeverTrading открывает его (раньше его забирал поиск TSM), а «Открывать ForeverTrading вместо окна аукциона» прячет и окно TSM (оно оставалось поверх ForeverTrading).
- «Что нового»: текст больше не наезжает на соседние строки, если сдвинуть окно.
