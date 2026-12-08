# Product

Starbook turns a preschool homework sheet into a sticker book on a phone. A parent loads the week's sheet, the child does the work on paper as usual, and the parent gives a sticker for each job in the app. The child watches the week fill up, fills a sticker book, ticks good habits, and puts trophies on a shelf. Between homework days the child can flip through picture word books and read very short stories that read themselves aloud.

It is built for children aged 3 to 6 and the adults around them. Nothing in it is tied to one school: every sheet, word book, story and reward is a JSON pack that anyone can write, share and import.

## Who uses it

| Who | What they do |
|---|---|
| Child (3 to 6, pre-reader or early reader) | Looks at this week's page, sees stickers land, ticks good habits, opens the sticker book and trophy shelf, flips word books, listens to and reads stories. Never gives a homework award. |
| Parent | Opens the parent area behind a gate, marks tasks done and picks the award, ticks good habits, adds the family's own habits, imports packs, edits the week, sets the special weekly reward. |
| Pack author (a parent, a teacher, a contributor) | Writes a pack JSON by hand or by copying a sample, shares the file. |

## The week

A sheet is a weekly plan: some school days, each with a short list of tasks and a title ("Alphabet Adventure"), optional every-day items (story time), and rest days. When a new week starts the app opens a fresh page from the active sheet, or from the next sheet if the sheet names one. The sample pack runs Little learner weeks 1 to 9 (two or three letters a week, a to z), then Sound it out weeks 1 to 8 (joining sounds by ear, then reading three-letter words, then the repeated words of a story), then Early writing weeks 1 to 9 (forming the week's letters with their path words, then writing a short word sound by sound, on paper with a grown-up), which start again at its week 1. Last week's page is kept on the phone and in the backup as it was, empty slots and all.

The child's home screen is this week's page. Each school day is a big slot. Tasks inside a day show as small pictures with their text read aloud on tap. When the parent marks a task done, a sticker lands in that day. When every task in a day is done, the day gets its big star. When every school day is done, the week earns the reward the parent typed in, for example "Park with Papa on Sunday". With no reward typed, home shows none.

A missed day stays an empty outline. Nothing is lost, nothing turns red, nothing is taken away.

## Awards

The parent gives an award for a finished task. The default set has one:

| Award | What the child sees | Counts as |
|---|---|---|
| Sticker | A sticker peels off and goes into the sticker book | 1 star and 1 sticker |

Awards are defined in packs, so a family can rename it, add "Excellent!" or "Superstar!", or change which sticker set is used. One task always gives one award. A sticker award is a surprise among the stickers the child does not have yet, so the book fills up page by page; once the set is complete the surprise comes from the whole set. There are no timers, no lost stickers, no purchases, rarity levels or currencies.

Earlier versions also offered Star, "Very good!" and "Well done!". They are no longer offered, but a week that already holds one still shows it. A pack marks an award like this as retired (see [Pack format](pack-format.md)).

## Sticker book

The stickers the parent gives, and the one for a day's good habits, go into a book of 188 stickers on eight pages. A sticker not earned yet shows as a pale shape. A tap on an earned sticker plays it with its sound.

## Good habits

A sheet can list good habits, such as brushing teeth or putting toys away. The parent can add the family's own, up to 6, with their days and a picture, from a short list of ready ideas or in their own words. The child taps a habit to tick it, and only the parent can undo a tick. A ticked habit shows its own sticker or picture in its row, and that stays on the habit screen. Ticking all of the day's habits gives one new sticker for the book. A habit whose daily sticker the parent turned off does not count, and with none left no sticker comes. Habits give no stars, and a missed day changes nothing.

## Milestones and trophies

Milestones turn totals into trophies: first job done, 10 jobs done, first full week, first word book finished, 3 stories, and so on. They are defined in packs with simple rules (`stars >= 10`). Filling a page of the sticker book earns a trophy too. A trophy is never taken back, even if a parent undoes an award later. The child can open the trophy shelf any time; locked trophies show as pale outlines with no numbers.

No streaks. A sick day must not break anything.

## Word books

A word book is a deck of picture cards: one big picture (or, on a counting card, that many), one word, tap to hear it. The default books follow how many preschools teach vowels: one short vowel at a time with word families ("a": cat, bat, hat, mat, van, fan, cap, map). A second set uses initial sounds ("A for apple"). Letter sounds has one card for each letter A to Z that says the name and a word ("B. B for ball."), and for the held sounds (m, s, f, l, n, r, v, z) and the five vowels the sound too ("M. M says mmm. M for mango."), with the letters whose name holds their sound first and C and W last. Sound games has 17 cards in three groups, each card tagged in its corner: Clap (the word in beats, "ba-na-na", and "Clap 3 times!"), Rhyme ("cat, hat, bat") and First sound ("ball, bus, bed"). Three Sound it out books (a; i; o, u, e) have 28 short words made only of letters the child has met: each card shows the letters apart ("s a t") with the word under it, and says each sound and then the word ("sss... aaa... t. sat."). How to write it has a card for each small letter in the order the Letter sounds weeks teach them: the letter big, and the voice says its name and the way to write it ("M. Down, up and over, up and over."), so the child can write it in the air and then on paper. Topic books cover the usual sheet items: fruits, vegetables, flowers, animals, body parts, shapes, patterns, transport, community helpers, days, months, numbers with spellings, "Count with me 1 to 5" and "Count with me 1 to 10" (each card shows the numeral and that many pictures), and Hindi letters. The Shapes book also has three "not a" cards, each after the shape it is not, that say why ("This is not a square. It is long."). Patterns is a short book of three AB patterns (red, blue, red, blue): a card asks "what comes next?" and the next card shows and says the answer. Nothing on it is marked right or wrong; the child says the answer out loud and turns the card. Monday's "Find 3 red things at home" in the Little learner week opens it. On the fruit, vegetable, animal and community helper cards the voice says the word and then one short sentence about it ("Brinjal. A brinjal is a purple vegetable."); the card still shows only its picture and word.

A task can link to a word book, so "Learn vowel A" on Monday opens the "a" book. A number task can link to the count to 10 board instead: a straight row of squares 1 to 10, a spinner that gives 1 or 2 and a token the child moves, with the voice saying each number. Reaching 10 ends it with one calm line and no reward, score or timer.

## Stories

Short stories for children who are just starting to read: 6 to 10 pages, one sentence per page, large type, a picture per page. Words are short and easy, with a few sight words (I, see, a, the, is, can, my, go). Three counting stories use the number words one to six. Eight more stories are about the morning, bath time, bedtime, feelings, helping at home, a pond, a growing plant and family.

- Tap any word to hear it.
- Tap play to hear the sentence, with each word lighting up as it is spoken.
- A slower reading speed is available.
- A page can carry a short ask for the grown-up, shown as a small grey line under the picture and never read aloud. Every page of the First stories pack has one.

Reading a story does not give a sticker by itself. The sheet can have a story-time task the parent marks done, like any other task.

## Parent area

Behind a gate a pre-reader cannot pass: one question with a two-digit answer (a sum such as "23 + 15", a difference such as "42 − 17", or a times question such as "3 × 4"), never the same one twice in a row, the answer typed on a keypad, a new question after a wrong answer, and a short lockout after three wrong answers in a row.

Inside:
- Today and the 6 days before it: mark tasks done, pick the award, tick the good habits, undo. A habit ticked on 20 days in total gets a quiet offer to keep it, turn off its daily sticker or swap it; it is for you only, and the child sees a change only if you turn a habit's daily sticker off. A task may have a tip for you, shown in small grey text under it and never to the child. No other day can be marked.
- Packs: import from a file or from a share (WhatsApp, email, Files), see what is installed, update a pack by importing a newer revision, remove a pack.
- Courses: the courses the installed packs name, in order (Letter sounds, then Sound it out, then Early writing), with where this week is ("Week 3 of 9 now"). Starting a course makes its first week the next one; this week stays as it is. Parent today says when a week starts a new course.
- This week's sheet: switch the active sheet on Packs. On Whole week, edit task text (which drops the task's tip) and add or remove a task for this week only. A task that already has an award cannot be removed. The special weekly reward is set on Today.
- Past weeks: every earlier week kept on the phone, newest first, with its dates, sheet, letters, how many jobs were done and how many days each habit was ticked. Tap a week to see its days as they were. Nothing is graded and nothing can be changed there.
- Own habits: add, change or remove the family's own good habits.
- Child: name and picture shown on the home page.
- Family phones: pair a second phone once with eight words, then send the week to it as a file through the share sheet (WhatsApp, Nearby Share, email). The other phone opens the file with Starbook and adds what it does not have, so both parents' phones show the same week. An award or tick given on both phones counts once; when both phones gave a sticker for one job, both stickers stay in the sticker book and parent today says so once. Or pick a shared folder once on each phone: each time the app opens it writes its news there and adds the other phone's. The picker shows folders on the phone, so pick one that a sync app on both phones already keeps in step. No account, no server, no network call.
- Backup: save everything to one JSON file or share it, and restore it later. A restore shows what the file holds and replaces what is on the phone. Voice packs you added are not in the file.
- Settings: sounds on or off, slow reading, and a check of the phone's own voice for English and Hindi (the voice used for text without a clip). The recorded voice is picked on Packs.
- Voice: pick the active voice pack and import more (`.starbook-voice` files) on Packs.
- Credits for the fonts, pictures, sounds, voices and any story that carries a credit.
- How to use Starbook together: 8 short tips for using the app with your child.

If the phone's store cannot be opened, the app shows a plain "Starbook could not open just now." screen instead of crashing. When a save fails, the parent sees "That did not save. Please try again." and the child "Please try that again."; nothing is shown as raw error text.

## App icon

A pink hibiscus drawn as a sticker (white outline, soft shadow, slight tilt) on warm paper, as an Android adaptive icon with a legacy icon for Android 7.

## Principles

- Offline only. No account, no network permission, no analytics, no ads.
- The parent gives every homework sticker. The only book sticker the child can earn alone comes from ticking all of a day's good habits.
- Praise the effort, not the child ("You finished Tuesday!", not "You are so smart").
- Nothing is ever taken away. No streaks, no loss messages, no sad characters.
- Calm by default. Motion and sound are saved for the moment a reward lands.
- Content is data. Anything school-specific lives in a pack, never in code.

## Version 1 scope

In: the week page, the letters of the week, awards, stickers, good habits and the family's own habits, Past weeks, Family phones (a file or a shared folder), milestones and trophies, word books, stories with read-along, the parent gate, pack import from file and share, pack update by revision, the default packs, backup export and import, English and Hindi text (Devanagari).

Out of version 1, possibly later: several children on one phone, parent-recorded voice per card, an in-app pack editor beyond editing this week's tasks, packs with bundled images (zip), a "sound it out" card that lights each letter as its sound plays, Marathi interface text, iOS builds.
