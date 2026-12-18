WoW Settings Copier 1.1.0
=========================
Written by Headbusta. Version 1.1.0 with fixes by Metron.
Download and how-to: https://metron-metron.github.io/wow-guides/settings-copier/

Copies your World of Warcraft addons and settings to another game folder
(for example live -> PTR) or to another character, in about a minute.

It does the file steps of Metron's guide for you:
https://metron-metron.github.io/wow-guides/copy-settings/


WHAT IT COPIES
--------------
- Addons (Interface\AddOns)
- Addon settings, account-wide and per character (SavedVariables).
  Each copied character also gets its addon profiles under its new name
  and realm, so addons like Details, Plater, Questie and ElvUI do not
  start from scratch.
- Keybindings, macros, chat windows, character options and frame positions
- If you want: graphics, sound and UI scale

It also tells the game not to swap these files for the copy kept on
Blizzard's server.


WHAT YOU STILL DO IN THE GAME
-----------------------------
- Action bars: the server keeps them, not your files. Use the ActionBarCopy
  addon (included in the download, and in the guide under "Level 2"):
  /abcopy save on the old character BEFORE you run this tool (with dual
  spec: in each spec), then /abcopy restore on the new one (in each spec).
- Edit Mode layout: Esc > Edit Mode > Share > Copy to Clipboard on the old
  character, then Esc > Edit Mode > Import on the new one, and Save.
- WeakAuras or OPie rings set to load for one character name: add the new
  name in their load options.
The tool shows this list again when it finishes.


BEFORE YOU START
----------------
1. Close the game completely.
2. In the game you copy TO, log in once with every character you want to
   copy to, then close the game. (This creates the character's folder.)


HOW TO USE
----------
1. Unzip this folder anywhere, for example to your Desktop.
2. Double-click "Copy WoW Settings.bat".
3. Answer the questions: which game to copy from and to, which characters,
   and a few options. Press Enter to take the suggested answer.
4. Check the summary, type Y, and wait for "Done!".
5. Follow the "Next, in the game" list it shows.

If Windows says "Windows protected your PC": click "More info", then
"Run anyway". The tool is a plain text script: you can open
Copy-WowSettings.ps1 in Notepad to see exactly what it does.

If it says it needs administrator rights, answer Y and carry on in the
new window that opens.


UNDO
----
Every copy first makes a backup in
  <game folder>\SettingsCopier-Backups\<date and time>
To undo, run the tool again and choose "2) Undo an earlier copy".
Undo deletes nothing: what it replaces is moved into that backup folder.


TRY IT WITHOUT CHANGING ANYTHING
--------------------------------
Open PowerShell in this folder and run:
  powershell -ExecutionPolicy Bypass -File .\Copy-WowSettings.ps1 -DryRun
It asks the same questions and shows what it would do.


GOOD TO KNOW
------------
- Copying between different games (for example Retail and Classic) is
  allowed, but addons and their settings may not work in both. The tool
  warns you first.
- For the game you copy TO, the tool turns off server sync of keybindings,
  macros, options and chat (5 "synchronize" lines in WTF\Config.wtf), so
  the copy is not overwritten. To turn sync back on, delete those lines.
- Copying to another character of the SAME account (for example your main's
  settings to an alt): addon profiles are copied, but whatever the alt already
  has of its own stays - its bags and bank in Syndicator/Baganator, lockouts,
  its own per-character addon files (quest and guide progress, gear sets).
  If an addon still shows the alt's old settings, use that addon's
  Profiles > Copy From.
- Some addons store characters by an internal ID (GUID), for example Nova
  addons and Gargul. Their per-character data may look new.
- TradeSkillMaster keeps its own sync data. Leaving it out on a PTR is a
  good idea (the tool asks which addons to leave out).
- If a realm folder is only a number, the tool asks for the realm's name
  as the game shows it.
- Windows only (Windows 10 or 11). Nothing to install.


FOR ADVANCED USERS
------------------
Every choice can be given on the command line. See all options with:
  Get-Help .\Copy-WowSettings.ps1 -Full

Example (live Anniversary -> Anniversary PTR, one character to two):
  .\Copy-WowSettings.ps1 -From _anniversary_ -To _classic_era_ptr_ `
     -FromAccount 123456789#1 -ToAccount 123456789#2 `
     -Characters 'Thunderstrike/Mychar>Some PTR Realm/Mychar','Thunderstrike/Mychar>Some PTR Realm/Mychars' `
     -Skip TradeSkillMaster -CopyAddOns Yes -CopyGraphics No -Yes

Undo the newest copy without questions:
  .\Copy-WowSettings.ps1 -Restore -To _classic_era_ptr_ -Yes


CHANGES
-------
1.1.0 (Metron)
- Same-account copies no longer write the main's bags, bank, lockouts and
  other addon data over the alt's (only AceDB profiles are replaced), and the
  alt's own per-character addon files are kept.
- A copied profile now points to its own copy ("Alt - Realm"), not to the
  main's profile, so changing one no longer changes the other.
- Addon text spread over several lines (WeakAuras code and the like) no longer
  makes a file fall back to "copied without renaming", and such text is
  copied whole.
- Realm names with spaces: only the spelling the addon uses is written.
- cache.md5: character keybinding files are copied but no longer written into
  a record nobody has confirmed.
- Links point to the right part of the guide.

Not affiliated with Blizzard Entertainment.
