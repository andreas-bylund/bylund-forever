# Bylund Forever

**Made for players with two WoW accounts.** Your two accounts talk to each other inside the game, so gold, items, gear,
recipes, cooldowns and rested experience for every character on both are in one window, whichever account you play.
For WoW: Forever (Interface 16001, retail 12.x addon API).

WoW never lets an addon read another account's saved files, and Bylund Forever has no program running in the
background. The accounts send each other hidden addon messages instead, so **both have to be online at the same time**
to share. After that, each one remembers everything, also when the other is offline. It works for more than two
accounts, and for one.

It replaces CraftCooldowns and RestedAlts, and the bookkeeping part of Forever Profiteer. It does not touch the
auction house: keep using your auction addon. Prices come from Auctionator when it is installed.

Built on BylundUI, a component library. The component files are embedded under `Libs\BylundUI`, so there is
nothing else to install.

## Support

All support, bug reports and feature requests go through the Discord server: **https://discord.gg/jhtQpjRaYW**.
More addons and news: **https://bylundgg.com/**. When you report a problem, turn on *Debug messages* under
Settings > Data, reproduce it, and paste the chat lines Bylund Forever printed.

## The window

The menu on the left has six sections. A section with several pages lists them to the right of its heading.

| Section | Page | What it shows |
|---|---|---|
| Home | | What is worth doing on any character right now: mail about to expire, ready cooldowns with their profit, fully rested characters. Then what comes up next, which characters are saved to which raid and who can still go, your gold with its change over 30 days, and what your items are worth. Click a line to go to its page. |
| Characters | Everyone | Every character with account, level, rested XP, next cooldown, gold, item value and when it was last played. Click a heading to sort, right-click a character to hide or forget it. Hidden characters are left out until you press *Show hidden*. |
| Characters | One character | Click a character on Everyone or Rested XP: what it is wearing, its gold, professions, items, level, rested XP, cooldowns, raid lockouts and latest gold changes. Right-click for the menu. |
| Characters | Rested XP | Rested experience per character and when it reaches the cap. |
| Characters | Leveling | How each character has leveled: time played, XP and XP per hour for every level, the pace on the level in progress and the time to the next one. |
| Gold | Summary | Gold over time as a chart, for all accounts, one account or one character, with a line per account if you want. Gold on hand, the change, income and spending for the period; hold the mouse over income or spending to see every source. |
| Gold | Every change | Every change in a character's gold: auction sales, purchases and deposits, vendor sales and purchases, repairs, mail, quest rewards, loot, trades, flights and training. |
| Gold | By item | The same entries added up per item: how many you sold and bought, and what it came to. Click an item to see each time. |
| Items | What you own | Every item you hold, one row per item: how many in bags, bank, mail and on the auction house, the price each and the value. Hover a row to see who has it. Click an item for its price over time (recorded for your 200 most valuable items from the day you install the addon). |
| Items | What you gathered | What disenchanting, gathering, pickpocketing and services (gold received in a trade) gave you. *By item* adds up each item and says who got it, *By source* shows what each vein, herb, creature or disenchanted item gave on average, and *Every time* lists it all. Click a row in the first two to see each time. |
| Crafting | Recipes | Every recipe your characters know, who can make it, and materials, sale price and profit at today's Auctionator prices. Search, choose a profession or a character, or tick *I have the materials*. Recipes are read when you open a profession window, so open each one once per character. |
| Crafting | Cooldowns | Transmutes and the other long profession cooldowns, and the Legacy perk *Dedicated Study*, with profit from Auctionator prices. Cards at the top sum it up: what is ready now, gold per day and per week at today's prices, what is ready next and the best cooldown. A price graph shows gold per day over time, or one recipe's profit, price and materials when you click a row; the history is recorded from the day you install the addon, each time Auctionator has fresh prices. |
| Settings | General | The account's name, the look, what is shown and which pages there are. |
| Settings | Reminders | Expiring mail, ready cooldowns and rested characters: chat lines, sounds and pop-ups. |
| Settings | Accounts | How to connect your other WoW accounts, and the characters you share data with. |
| Settings | Data | Import from other addons, troubleshooting, and delete everything. |

## Setup

1. Put the `BylundForever` folder in `Interface\AddOns`.
2. Log in once on each character. Gold, bags, cooldowns and rested experience are read right away. Open the
   bank, the mailbox, the auction house and each profession window once per character so those are read too.
   *Getting started* on Home shows what is left.
3. Open the window with the minimap button (`/bylund` also works). Under **Settings**, give each WoW account a name
   so you can tell the accounts apart.

## Getting the other accounts' characters

WoW keeps saved data per WoW account, so an addon on one account cannot read another account's data. The addon
gets around that in the game: log in on two accounts at the same time. On one of them, open **Settings > Accounts**, type the
other character's full name ("Bylund Priest") and press *Add*. The other side gets a request under Settings > Accounts;
accept it there. After that the two accounts exchange everything whenever a trusted character is online, and
new entries arrive within seconds. Characters on the same account trust each other automatically.

Nothing is sent to characters you have not added. If you are in a guild, the addon tells the guild channel that it is
online with a random number, so that your own other accounts notice it; no names, gold or items are included.

Bags are sent at most every five minutes, because they change all the time. Everything else is sent a few
seconds after it changes.

## Item tooltips

Hold the mouse over any item in the game to see how many each of your characters has and where: bags, bank, mail or
the auction house. *Settings > General > Show who has an item in its tooltip* turns it off. It also says which of your characters can craft the
item and, on a recipe, who already knows it; *Show who can craft an item in its tooltip* turns that off.

## What things are worth

An item is valued at Auctionator's latest price, and at what a vendor pays when there is no auction price.
Soulbound items are counted but worth nothing. Each account uses its own Auctionator prices, so the same item
can show a slightly different value on different accounts.

## The ledger

The addon watches the logged-in character's gold. Every change becomes one entry, named after what was open or
what you just did. Gold mailed or traded between your own characters, on any account, counts as *moved* and is
neither income nor spending. Looted gold is collected into one entry per 15 minutes. What the addon cannot
explain is listed as *Other*; tell us on Discord what you were doing and it will be added.

Entries are kept for 400 days.

## Coming from other addons

- **CraftCooldowns and RestedAlts**: with them enabled, Bylund Forever reads their characters, account names and
  trusted characters at the first login (*Settings > Data > Import from my old addons* does it again). While an old addon
  is still enabled, Bylund Forever leaves the notices and pop-ups to it. Disable the old addons when you are happy.
- **Forever Profiteer**: with it enabled, press *Settings > Data > Import from Forever Profiteer* once on each account.
  Its ledger and gold history are read into Bylund Forever. Nothing in Forever Profiteer is changed.

## Notices

- One pop-up window, "While you were away", lists mail about to expire, ready cooldowns and characters at or near the
  rested cap. It opens at login and when something new is ready, never in combat. It can be snoozed.
- Chat lines for the same things. *Settings > Reminders* decides what the window and the chat show.

## Naowh Forever and EllesmereUI

With Naowh Forever installed the windows take its look. Without it the EllesmereUI look is used if EllesmereUI
is installed, and the classic look otherwise.

## Commands

The window and the minimap button do everything. `/bylund` opens the window, `/bylund sync` opens Settings > Accounts,
`/bylund raids` prints the raid lockouts the game reports, `/bylund debug` toggles debug messages and `/bylund minimap` shows or hides the minimap button (`/bf` is the short form). `/ccd` and `/rested`
open Crafting and Rested XP when the old addons are not loaded.

## License

GPL-3.0-or-later, see `LICENSE`. You may use, change and share the addon, as long as you keep the credit to
Andreas Bylund, mark what you changed, and share your version under the same license.
