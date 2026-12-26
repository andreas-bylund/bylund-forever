# Changelog

All notable changes to Bylund Forever are listed here. The version is the `## Version` field in
`BylundForever.toc`.

## 0.23.4 - 2026-12-26

- Fixed: gold mailed to your own character counted as spending when the name was typed with other capitals ("Bank bylund").
  Old entries are corrected too.
- Old "Mail sent" entries without a recipient are now called "Other spending", because most of them were purchases (see
  0.20.1). Amounts and dates are unchanged.
- The addon list and the README now say first what the addon is for: players with two WoW accounts.

## 0.23.3 - 2026-12-26

- New icon: the Bylund B.

## 0.23.2 - 2026-12-26

- New icon.

## 0.23.1 - 2026-12-26

- The addon has its own icon, on the minimap button, in the window and in the addon list.

## 0.23.0 - 2026-12-26

- *Getting started* on Home has a step for professions: open each profession window once to list its recipes.
- Mining, herbs, skinning, disenchanting and pickpocketing are recognized when the game runs in another language than
  English, and so are the coins from a pocket.
- Privacy: the name you gave your account is no longer included in what is sent to the guild channel, and a character you
  have not accepted can no longer name an account in your lists.
- Clearer texts for things that have not been read yet.

## 0.22.0 - 2026-12-26

- Items > What you gathered is rebuilt: it opens on *By item*, with everything disenchanting, gathering, pickpocketing and
  services gave you added up, who got it and what it is worth. *By source* shows what each vein, herb, creature or
  disenchanted item gives on average, and *Every time* lists each one. Icons, quality colors and item tooltips as on the
  other pages; click a row to see each time.
- Fixed: the item you disenchanted was usually not recorded, and sometimes a dust or an essence was recorded instead. Old
  entries with a wrong item now say "Unknown item".

## 0.21.0 - 2026-12-26

- New: see what every character is wearing, on all your accounts. A character's page opens on *Equipped* with each slot,
  item level and empty slots; hold the mouse over an item for its stats and enchants. *Items* next to it shows the list of
  everything the character has. Log in once on each character to read it.
- Item tooltips and Items > What you own say when an item is equipped, and by whom. Equipped items count as worth nothing.

## 0.20.2 - 2026-12-26

- Old "Mail received" entries without a sender are now called "Other", because many of them were loot or sales (see
  0.20.1). Amounts and dates are unchanged.

## 0.20.1 - 2026-12-26

- Fixed: after a visit to the mailbox, looted gold, sales to vendors and repairs were recorded as "Mail received" or
  "Mail sent" until you logged out. The game no longer tells addons that the mailbox closed the way it used to.
- Fixed: a lot of looted gold was recorded as "Other", because the game says it was loot just after the gold arrives.
- Gold from mail is matched to the letter with that amount, also when another addon empties the mailbox, so auction sales
  and senders are recorded.
- Fixed: an auction sale could be saved as item number 0.
- A character's page shows who the mail came from, and says when the professions have not been read yet. Recipes lists
  each character once under "Not read yet".

## 0.20.0 - 2026-12-26

- New page: Crafting > Recipes. Every recipe your characters know on all your accounts, who can make it, and what the
  materials cost, what it sells for and the profit at today's Auctionator prices. Search by name, choose a profession or
  a character, or tick *I have the materials* to see only what you can make now. A click opens the character.
- Recipes are read when you open a profession window. The page says which professions have not been read yet. Recipes
  that the addon Profession Export has already read on the account are taken from there.
- A character's page shows its professions and skill. Click one to see its recipes.
- Item tooltips say which of your characters can craft the item. On a recipe they say who knows it, and who has the
  profession but has not learned it. Settings > General turns it off.
- A character's page: a box that has no room no longer leaves an empty space.

## 0.19.1 - 2026-12-26

- `/bf raids` prints which saved raids the game itself reports for the character you play, including expired ones.
- Fixed: a raid lockout you have extended was not counted.

## 0.19.0 - 2026-12-26

- New: a page for each character. Click a character on Everyone or Rested XP to see its gold and the change in 7 days,
  its items and what they are worth, level, rested XP, cooldowns, raid lockouts and latest gold changes. It also says
  which of its bags, bank, mail and auctions have not been read yet.
- Right-click a character for the menu that a click used to open (hide, gold over time, forget). Leveling has it too.
- Items: a saved search word is now shown in the search box.

## 0.18.0 - 2026-12-26

- One pop-up instead of two. "While you were away" lists mail about to expire, ready cooldowns and rested characters in
  the same window; a click on a row opens its page, and *Remind me...* hides all of it for a while. Settings > Reminders
  has a tick for each kind and one *Show it now*.
- Gold > Summary: four cards instead of eight boxes (gold on hand, change, income, spending), so the chart gets more
  room. Hold the mouse over Income or Spending for every source; a click opens Every change for the same period. Highest
  and lowest stand under the chart. "Right now" is gone from the page; Home shows it.
- Gold > Every change: larger rows with an icon and item names in the colour of their quality. The amount is alone at the
  right edge. A saved search word is now shown in the search box; before, it could hide entries without a trace.
- New page: Gold > By item (was the tick box "Per item"). A click on an item shows each time it was bought or sold.

## 0.17.0 - 2026-12-26

- New: "Getting started" on Home for new players. It says to open the bank, the mailbox and the auction house once and
  to install Auctionator for prices, ticks each step by itself and goes away when they are done. *Hide* puts it away;
  Settings > General shows it again.
- Settings has four pages instead of one crowded one: General, Reminders (mail, cooldowns, rested XP), Accounts and
  Data (import, troubleshooting, delete everything). The import buttons show only when there is something to import.
- Settings > Accounts explains step by step how to connect another WoW account. The sync numbers and the speed test
  show only while *Debug messages* is on.
- Counts read "1 character" and "2 characters" instead of "character(s)".

## 0.16.0 - 2026-12-26

- New: hold the mouse over any item in the game to see which of your characters have it, how many, and where (bags,
  bank, mail, auction house), on all your accounts. *Settings > Show who has an item in its tooltip* turns it off.

## 0.15.0 - 2026-12-26

- New: raid lockouts. Home shows each raid someone is saved to, with who and how many bosses, how many of your
  characters at the highest level can still go, and when it resets. Hold the mouse over a raid for the full list. Each
  character is read by itself when you log in on it and after a boss kill, and the lockouts sync between your accounts.
  Everyone shows a character's lockouts in its tooltip.
- Home: "Coming up" shows up to six things, with icons, and a click opens the page.
- Items: icons, names in the colour of their quality, and a column for who has the item.
- Crafting has the same rows as Characters, with a bar for how far each cooldown has come. Right-click gives the same
  menu as on Everyone. "Scan now" is gone from the page; the character you play is read by itself.
- Fixed: level stretches were missing from the line in every graph. Graphs start where your history starts instead of
  showing a flat area before it, and Home says "since" that date when the history is shorter than 30 days.

## 0.14.2 - 2026-12-26

- Characters > Rested XP and Characters > Leveling have the same rows as Everyone: class icon, name, class and
  account. Rested XP shows a bar for how close each character is to its cap, and a line at the top for who is full
  and who is next. Leveling shows a bar for the level in progress and says "Max level" at the cap.
- Account, Well Rested, XP and the number of tracked levels moved into the row's second line or its tooltip.
- "Full at" shows a date instead of a weekday when it is more than six days away.
- Clicking a character on Rested XP opens the same menu as on Everyone. "Scan now" is gone from that page; the
  character you play is read by itself.
- Leveling has a button back to everyone when you look at one character.

## 0.14.1 - 2026-12-26

- Characters > Everyone is a table: level, rested XP, next cooldown, gold, items and last played for each character.
  Click a heading to sort. Hidden characters are left out; a button at the top right shows them, always last.
- "Last played" uses the newest thing read on the character, not only the last time it gained a level.
- Tables with more rows than fit show a thin bar at the right edge for where you are in the list.
- Fixed: "Characters" was cut off in the menu, the window title sat too high in the Naowh Forever look, and a time
  more than a week back read "2026-12-10 ago".

## 0.14.0 - 2026-12-26

- The ten tabs below the window are now a menu on the left with six sections: Home, Characters, Gold, Items,
  Crafting and Settings. Every page is still there: Overview is Gold > Summary, Ledger is Gold > Every change,
  Rested and Leveling are under Characters, History is Items > What you gathered, Cooldowns is Crafting and Sync is
  Settings > Accounts. A number next to Crafting counts the cooldowns that are ready. `/ccd`, `/rested` and
  `/bylund sync` open the same pages as before.
- New: Home, the page the window opens on. It lists what is worth doing on any character (mail about to expire,
  ready cooldowns with their profit, fully rested characters), what comes up next, your gold with its change over 30
  days, and what your items are worth. Click a line to go to its page.
- The menu follows the theme you have picked, Naowh Forever and EllesmereUI.
- The window is wider to make room for the menu, and its smallest size is larger. A saved window is widened once.

## 0.13.3 - 2026-12-25

- Cooldowns: a character that drops Leatherworking no longer keeps the Salt Shaker cooldown because the item is
  still in the bags or the bank.

## 0.13.2 - 2026-12-22

- Cooldowns: the price graph no longer jumps when an account with an old sale price gets a new material price.
  The sale price and the materials are now judged separately, so only the one that changed counts. The saved
  history is not rewritten; old jumps disappear from the graph too.

## 0.13.1 - 2026-12-21

- Cooldowns: the price graph no longer spikes when several accounts with differently old Auctionator price
  lists take turns writing the price history. A recipe is saved only when all its prices were scanned today on
  that account, an account saves a point only when its own prices have changed, and when the graph is drawn an
  account repeating its old value is ignored (the latest change wins). The saved history is not rewritten; the
  graph just reads it this way, so old spikes disappear too.

## 0.13.0 - 2026-12-20

- Leveling: a progress bar for "every class to 60" above the character list. It is counted in XP, not in levels
  (the last levels cost far more than the first), with one small bar per class for the character that has come
  furthest, the XP left and a rough guess of the play time left from your measured pace per level.

## 0.12.4 - 2026-12-20

- Cooldowns: a closed "Cooldowns ready" pop-up is no longer forgotten at every login. It shows again for a
  cooldown only after that cooldown has been used and is ready again. A cooldown that is already ready keeps the
  time it became ready, so logging in on its character does not make it look new.

## 0.12.3 - 2026-12-20

- Rested: the pop-up no longer comes back all the time. A closed pop-up is remembered per character as "soon" or
  "full" (not with the time of the reading, which moved every 30 seconds for a character logged in on another
  account), and it is no longer forgotten at every login. It shows again when the character goes from "soon" to
  "full", or has been played and nears the cap again.
- Rested and Cooldowns: "Remind me..." now holds when you log in on another character.

## 0.12.2 - 2026-12-20

- Cooldowns: a momentary "0 left" from the game (seen right after login: Salt Shaker with two days left gave a
  "Cooldowns ready" pop-up) no longer marks a running cooldown as ready. The zero is accepted only when it has
  held for 30 seconds, and never from the login or logout reading. The profession window is still trusted at once.

## 0.12.1 - 2026-12-20

- Cooldowns: a Legacy perk that has been respecced away (Dedicated Study) is removed from the list, also while
  its old cooldown is still running. It happens about ten seconds after the respec, or the next time that
  character is logged in.

## 0.12.0 - 2026-12-13

- Ledger: a "smallest amount" choice (1g, 10g, 100g or 1000g or more) hides small entries, both income and
  spending, so the big ones stand out.
- Settings: every tab except Overview, Sync and Settings can be turned off. A hidden tab disappears after a
  reload. Hiding Cooldowns or Rested also stops its chat notices and pop-up. Data is still collected and synced.
- Sync: accounts that stay online together compare their data again every ten minutes. Before, they only
  compared at login, so some changes stayed behind until someone logged in again.
- Sync: the status line at the top names an account whose data has not been synced for over an hour (or never),
  so old numbers are not mistaken for current ones. The Sync tab shows when each account was last in sync.

## 0.11.2 - 2026-12-12

- Cooldowns: when a character drops a profession, its cooldowns are removed from the list (and from the other
  accounts through the sync), so they no longer show up as ready. It happens about ten seconds after the
  profession is gone, while that character is logged in. Legacy perks are never removed this way.

## 0.11.1 - 2026-12-11

- Fixed a Lua error every time the mailbox was opened (`Inventory.lua:144`, "base out of range"). Because of it
  the mailbox was never read: the Mail column on the Items tab stayed empty and mail about to expire was not
  warned about.

## 0.11.0 - 2026-12-11

- Items tab: click an item to see its price over time (7, 30 or 90 days, or all time).
- Overview tab: an "Item value" checkbox adds a line for what your items are worth over time, for all accounts
  or the chosen account.
- The history is recorded by the addon, from the day you install this version: prices for your 200 most valuable
  items (only the prices that changed since the last point) and each account's item value. A point is saved when
  prices have changed (at most one an hour, and only on an account that has scanned the auction house that day),
  kept for 400 days and synced between your accounts.

## 0.10.0 - 2026-12-11

- Cooldowns tab: a price graph under the cards. It shows gold per day from all your cooldowns over time; click a
  row and it shows that recipe's profit, what it sells for and its materials. Periods of 7, 30 and 90 days or all
  time, and a "Price graph" checkbox to hide it.
- Auctionator only knows today's price, so the history is recorded by the addon and starts the day you install
  this version. A point is saved when prices have changed (at most one an hour, and only on an account that has
  scanned the auction house that day), kept for 400 days and synced between your accounts.

## 0.9.1 - 2026-12-11

- Cooldowns tab: a row of cards at the top sums the cooldowns up at today's prices: how many are ready and the
  profit in them, gold per day and per week if every cooldown is used as soon as it is ready, the next one to
  become ready, and the best cooldown.
- `/bylund` opens the window (`/bf` still works).

## 0.9.0 - 2026-12-10

- **Leveling tab.** How each character has leveled: time played, XP, XP per hour and the share of XP from quests
  for every level completed since the addon was installed, and the pace on the level in progress with the time
  to the next level. *All characters* compares them side by side.

## 0.8.1 - 2026-12-10

- History: with debug messages on, the probe line is printed once per spell instead of several times per loot.

## 0.8.0 - 2026-12-10

- First packaged release: README, this changelog and the license text.

## 0.7.0 - 2026-12-10

- **History tab.** What disenchanting, gathering (mining, herbs, skinning, fishing), pickpocketing and services
  gave you. A service is gold received in a trade, listed with the customer and the spell you cast just before.
  *Grouped* adds the entries up per source, with the number of times, the total value and the average.

## 0.6.1 - 2026-12-10

- Ledger: vendor sales no longer lose their item when you click fast, when the bag slot is already empty, or when
  something else sold the item for you. The addon compares the bags before and after the sale.

## 0.6.0 - 2026-12-10

- **Import from Forever Profiteer** (Settings). Reads its ledger and gold history into the Ledger and the gold
  chart, once per character, and only what is older than Bylund Forever's own first entry so nothing counts twice.

## 0.5.0 - 2026-12-10

- **Items tab.** Bags, bank, mail and your own auctions for every character, valued at Auctionator's price or
  the vendor price. Soulbound items count as worth nothing.
- Item value on the Overview and Characters tabs.
- A chat line at login when mail with items is about to expire on any character.

## 0.4.0 - 2026-12-10

- **Ledger tab.** Every change in a character's gold, with type, item, quantity and the other party. Filters,
  search and a *Per item* view.
- Income, spending and net on the Overview tab, with where it came from and went.

## 0.3.1 - 2026-12-10

- CraftCooldowns and RestedAlts each had their own id for the same WoW account, which showed as twice as many
  accounts. The ids are now treated as one.

## 0.3.0 - 2026-12-10

- **Overview tab.** Gold over time as a chart, per account or character, with change, high, low and gold per day.
- Gold and its seven-day change on the Characters tab. *Forget this character* removes a character on all
  accounts.
- A speed test on the Sync tab.

## Before 0.3.0

- The window, the Characters, Sync and Settings tabs, and the sync between accounts.
- **Cooldowns and Rested tabs**, taken over from CraftCooldowns and RestedAlts, with their notices and pop-ups.
  Their data is imported at the first login.
