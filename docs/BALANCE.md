# BALANCE – טבלאות איזון

נוצר אוטומטית מקובצי הנתונים (`client/data/*.json`) על ידי `tools/balance.py`. לא לערוך ידנית: משנים את הנתונים ומריצים את הכלי מחדש. המספרים הם ממוצעים לפי חוקי המשחק.

## הגיבור לפי רמה

ציוד ההתחלה, וכל נקודות הסטטים במאפיין הראשי של המקצוע (STR ללוחם, DEX לקשת, ENE לקוסם). DPS = נזק לשנייה בתקיפה רגילה נגד המפלצת של אותה רמה, כולל קומבו, קריטי, החטאות והגנה.

### Warrior

| רמה | HP | התקפה | הגנה | קריטי | שנ' בין מכות | מפלצת | DPS | שנ' להריגה | שנ' עד שהיא הורגת |
|---|---|---|---|---|---|---|---|---|---|
| 1 | 100 | 8~12 | 4 | 8.0% | 0.45 | Slime | 26.4 | 1.5 | 25 |
| 2 | 115 | 13~19 | 4 | 8.0% | 0.45 | Slime | 42.2 | 0.9 | 29 |
| 3 | 130 | 18~26 | 4 | 8.0% | 0.45 | Blue Slime | 52.9 | 2.1 | 12 |
| 4 | 145 | 22~34 | 4 | 8.0% | 0.45 | Twin Slime | 68.0 | 1.9 | 17 |
| 5 | 160 | 27~41 | 4 | 8.0% | 0.45 | Puffcap | 87.1 | 1.0 | 24 |
| 6 | 175 | 32~48 | 4 | 8.0% | 0.45 | Mossback Beetle | 90.5 | 3.0 | 18 |
| 8 | 205 | 42~62 | 4 | 8.0% | 0.45 | Snapjaw Turtle | 117.6 | 4.4 | 12 |
| 10 | 235 | 51~77 | 4 | 8.0% | 0.45 | Lantern Wisp | 139.0 | 1.9 | 17 |
| 12 | 265 | 61~91 | 4 | 8.0% | 0.45 | Lantern Wisp | 166.3 | 1.6 | 19 |
| 15 | 310 | 75~113 | 4 | 8.0% | 0.45 | Crag Imp | 215.4 | 2.4 | 16 |
| 18 | 355 | 90~134 | 4 | 8.0% | 0.45 | Ruin Sentinel | 261.3 | 2.7 | 16 |

### Archer

| רמה | HP | התקפה | הגנה | קריטי | שנ' בין מכות | מפלצת | DPS | שנ' להריגה | שנ' עד שהיא הורגת |
|---|---|---|---|---|---|---|---|---|---|
| 1 | 80 | 7~11 | 2 | 13.0% | 0.50 | Slime | 21.9 | 1.8 | 15 |
| 2 | 93 | 10~16 | 2 | 14.8% | 0.49 | Slime | 34.6 | 1.2 | 18 |
| 3 | 106 | 14~22 | 2 | 16.5% | 0.47 | Blue Slime | 44.6 | 2.5 | 9 |
| 4 | 119 | 18~26 | 2 | 18.2% | 0.46 | Twin Slime | 57.7 | 2.3 | 12 |
| 5 | 132 | 22~32 | 2 | 20.0% | 0.45 | Puffcap | 77.3 | 1.2 | 18 |
| 6 | 145 | 25~37 | 2 | 21.8% | 0.43 | Mossback Beetle | 75.7 | 3.6 | 14 |
| 8 | 171 | 32~48 | 2 | 25.2% | 0.41 | Snapjaw Turtle | 102.0 | 5.1 | 9 |
| 10 | 197 | 39~59 | 2 | 28.7% | 0.39 | Lantern Wisp | 161.9 | 1.6 | 14 |
| 12 | 223 | 46~70 | 2 | 32.2% | 0.38 | Lantern Wisp | 205.7 | 1.3 | 16 |
| 15 | 262 | 58~86 | 2 | 37.5% | 0.35 | Crag Imp | 271.2 | 1.9 | 14 |
| 18 | 301 | 68~102 | 2 | 42.8% | 0.33 | Ruin Sentinel | 338.0 | 2.1 | 13 |

### Mage (מוסתר כרגע)

| רמה | HP | התקפה | הגנה | קריטי | שנ' בין מכות | מפלצת | DPS | שנ' להריגה | שנ' עד שהיא הורגת |
|---|---|---|---|---|---|---|---|---|---|
| 1 | 70 | 7~11 | 1 | 5.0% | 0.60 | Slime | 17.6 | 2.3 | 11 |
| 2 | 81 | 12~18 | 1 | 5.0% | 0.60 | Slime | 29.2 | 1.4 | 13 |
| 3 | 92 | 17~25 | 1 | 5.0% | 0.60 | Blue Slime | 37.1 | 3.0 | 7 |
| 4 | 103 | 22~32 | 1 | 5.0% | 0.60 | Twin Slime | 48.3 | 2.7 | 9 |
| 5 | 114 | 26~40 | 1 | 5.0% | 0.60 | Puffcap | 62.4 | 1.4 | 14 |
| 6 | 125 | 31~47 | 1 | 5.0% | 0.60 | Mossback Beetle | 64.7 | 4.2 | 11 |
| 8 | 147 | 41~61 | 1 | 5.0% | 0.60 | Snapjaw Turtle | 84.6 | 6.1 | 7 |
| 10 | 169 | 50~76 | 1 | 5.0% | 0.60 | Lantern Wisp | 101.0 | 2.6 | 11 |
| 12 | 191 | 60~90 | 1 | 5.0% | 0.60 | Lantern Wisp | 121.2 | 2.1 | 12 |
| 15 | 224 | 74~112 | 1 | 5.0% | 0.60 | Crag Imp | 157.2 | 3.3 | 11 |
| 18 | 257 | 89~133 | 1 | 5.0% | 0.60 | Ruin Sentinel | 191.0 | 3.7 | 10 |

## מפלצות

מול לוחם ברמה של המפלצת, עם ציוד ההתחלה: "שנ' להריגה" בתקיפה רגילה בלבד, "פגיעה בלוחם" נזק ממוצע למכה רגילה (אחרי הגנה והתחמקות), ו"שנ' עד שהיא הורגת" בלי לרפא. מכות מיוחדות (הסתערות, מכת קרקע, התפרצות) חזקות יותר אבל מסומנות מראש.

| מפלצת | רמה | HP | נזק | הגנה | התחמקות | EXP | זהב (ממוצע) | EXP ל-HP | שנ' להריגה | פגיעה בלוחם | שנ' עד שהיא הורגת |
|---|---|---|---|---|---|---|---|---|---|---|---|
| Slime | 1 | 40 | 9 | 0 | 5% | 20 | 3.0 | 0.50 | 1.5 | 4.8 | 25 |
| Blue Slime | 3 | 110 | 18 | 2 | 5% | 70 | 10.0 | 0.64 | 2.1 | 13.3 | 12 |
| Spore Shroom | 4 | 70 | 14 | 1 | 5% | 55 | 7.0 | 0.79 | 1.0 | 9.5 | 31 |
| Twin Slime | 4 | 130 | 15 | 2 | 6% | 51 | 7.5 | 0.39 | 1.9 | 10.4 | 17 |
| Puffcap | 5 | 90 | 18 | 1 | 5% | 75 | 9.0 | 0.83 | 1.0 | 13.3 | 24 |
| Mossback Beetle | 6 | 270 | 18 | 7 | 2% | 79 | 9.5 | 0.29 | 3.0 | 13.3 | 18 |
| Slime King | 8 | 1500 | 30 | 4 | 0% | 900 | 225.0 | 0.60 | 11.2 | 24.7 | 12 |
| Golden Slime | 3 | 60 | 8 | 1 | 10% | 60 | 37.5 | 1.00 | 1.1 | 3.8 | 41 |
| Bramble Boar | 9 | 420 | 34 | 6 | 5% | 180 | 18.0 | 0.43 | 3.1 | 28.5 | 10 |
| Lantern Wisp | 10 | 260 | 30 | 3 | 18% | 170 | 16.0 | 0.65 | 1.9 | 24.7 | 17 |
| Dusk Imp | 11 | 350 | 28 | 4 | 12% | 210 | 18.5 | 0.60 | 2.2 | 22.8 | 20 |
| Rootling | 13 | 650 | 44 | 9 | 6% | 275 | 24.0 | 0.42 | 3.4 | 38.0 | 10 |
| Moss Golem | 15 | 1300 | 58 | 14 | 0% | 330 | 36.0 | 0.25 | 5.8 | 51.3 | 11 |
| Bubble Slime | 6 | 220 | 24 | 3 | 6% | 90 | 12.0 | 0.41 | 2.3 | 19.0 | 11 |
| Bubblet | 5 | 55 | 12 | 1 | 8% | 20 | 2.5 | 0.36 | 0.7 | 7.6 | 21 |
| Snapjaw Turtle | 8 | 520 | 32 | 10 | 0% | 150 | 18.0 | 0.29 | 4.4 | 26.6 | 12 |
| Marsh Frog | 9 | 330 | 30 | 5 | 10% | 170 | 16.0 | 0.52 | 2.5 | 24.7 | 11 |
| Rock Beetle | 14 | 820 | 46 | 16 | 2% | 260 | 26.0 | 0.32 | 4.2 | 39.9 | 10 |
| Crag Imp | 15 | 520 | 40 | 6 | 12% | 270 | 27.0 | 0.52 | 2.4 | 34.2 | 16 |
| Gale Harpy | 16 | 640 | 52 | 8 | 15% | 300 | 30.0 | 0.47 | 2.9 | 45.6 | 9 |
| Stormcrest Roc | 17 | 7000 | 64 | 15 | 0% | 3600 | 525.0 | 0.51 | 27.6 | 57.0 | 9 |
| Stone Gargoyle | 17 | 900 | 60 | 18 | 4% | 340 | 34.0 | 0.38 | 3.8 | 53.2 | 8 |
| Mimic | 18 | 1100 | 68 | 12 | 0% | 420 | 90.0 | 0.38 | 3.9 | 60.8 | 7 |
| Ruin Sentinel | 18 | 700 | 52 | 10 | 8% | 360 | 38.0 | 0.51 | 2.7 | 45.6 | 16 |
| Snow Wolf | 19 | 760 | 58 | 10 | 10% | 380 | 38.0 | 0.50 | 2.8 | 51.3 | 7 |
| Frost Wraith | 20 | 640 | 54 | 6 | 20% | 400 | 39.0 | 0.62 | 2.4 | 47.5 | 13 |
| Ice Golem | 21 | 1500 | 72 | 22 | 0% | 460 | 46.0 | 0.31 | 5.0 | 64.6 | 11 |
| Frost Wyrm | 23 | 15000 | 90 | 24 | 0% | 8000 | 900.0 | 0.53 | 45.5 | 81.7 | 8 |

## קצב עליית רמות (לוחם)

EXP לרמה: 80 x רמה^2.2. מפלצת שרמתה נמוכה בהרבה נותנת פחות EXP (באחוזים בטבלה). בכל רמה נבחרה המפלצת שנותנת הכי הרבה EXP לדקה, מבין המפלצות שרמתן לכל היותר רמה אחת מעל הגיבור. זמן לכל מפלצת: זמן ההריגה ועוד 5 שנ' הליכה ואיסוף. בלי משימות, בוס ומבוך.

| רמה | EXP לרמה הבאה | מפלצת | EXP להריגה | הריגות | דקות | דקות מההתחלה |
|---|---|---|---|---|---|---|
| 1 | 80 | Slime | 20 (100%) | 4 | 0.4 | 0 |
| 2 | 368 | Blue Slime | 74 (105%) | 5 | 0.7 | 1 |
| 3 | 897 | Blue Slime | 70 (100%) | 13 | 1.5 | 3 |
| 4 | 1689 | Puffcap | 79 (105%) | 21 | 2.2 | 5 |
| 5 | 2759 | Puffcap | 75 (100%) | 37 | 3.7 | 9 |
| 6 | 4121 | Puffcap | 75 (100%) | 55 | 5.4 | 14 |
| 7 | 5785 | Snapjaw Turtle | 158 (105%) | 37 | 6.2 | 20 |
| 8 | 7760 | Marsh Frog | 179 (105%) | 43 | 5.6 | 26 |
| 9 | 10056 | Lantern Wisp | 179 (105%) | 56 | 6.6 | 32 |
| 10 | 12679 | Dusk Imp | 221 (105%) | 57 | 7.1 | 39 |
| 11 | 15637 | Dusk Imp | 210 (100%) | 74 | 8.9 | 48 |
| 12 | 18936 | Rootling | 289 (105%) | 66 | 9.5 | 58 |
| 13 | 22582 | Rootling | 275 (100%) | 82 | 11.5 | 69 |
| 14 | 26581 | Crag Imp | 284 (105%) | 94 | 11.8 | 81 |
| 15 | 30938 | Gale Harpy | 315 (105%) | 98 | 13.3 | 94 |
| 16 | 35658 | Stone Gargoyle | 357 (105%) | 100 | 15.1 | 110 |
| 17 | 40745 | Ruin Sentinel | 378 (105%) | 108 | 14.1 | 124 |
| 18 | 46205 | Snow Wolf | 399 (105%) | 116 | 15.4 | 139 |
| 19 | 52041 | Frost Wraith | 420 (105%) | 124 | 15.6 | 155 |
| 20 | 58258 | Frost Wraith | 400 (100%) | 146 | 18.1 | 173 |


EXP לפי פער הרמות (רמת הגיבור פחות רמת המפלצת):

| פער | EXP |
|---|---|
| -5 | 125% |
| -3 | 115% |
| -1 | 105% |
| +0 | 100% |
| +2 | 100% |
| +3 | 85% |
| +4 | 70% |
| +5 | 55% |
| +6 | 40% |
| +8 | 10% |
| +10 | 10% |

## משימות

לפי הסדר של ההרפתקה (`client/data/quests.json`). "פרק" הוא החלק של ההרפתקה, "יומית" חוזרת כל יום. "מהרמה": ה-EXP של המשימה מתוך ה-EXP שצריך ברמה שבה היא נפתחת. ציוד למקצוע נבחר לפי המקצוע של הגיבור.

| פרק | משימה | רמה | מה צריך | EXP | מהרמה | זהב | עוד |
|---|---|---|---|---|---|---|---|
| 1 | A Friendly Face | 1 | לדבר עם Sister Lune | 40 | 50% | 0 | Blue Potion x2 |
| 1 | Slime Cleanup | 1 | להביס 8 Slime | 120 | 150% | 60 | Red Potion x5 |
| 1 | Sticky Business | 2 | לאסוף 5 Slime Jelly | 150 | 41% | 120 | - |
| 1 | Blue Trouble | 3 | להביס 6 Blue Slime | 400 | 45% | 150 | Ember Stone x2, ציוד למקצוע, רמה 4, uncommon+ |
| יומית | Daily Patrol | 2 | להביס 15 מפלצות | 200 | 54% | 80 | Ember Stone x1 |
| יומית | Jelly for the Pantry | 2 | לאסוף 10 Slime Jelly | 150 | 41% | 150 | - |
| 3 | Trial of the King | 10 | להביס 1 Slime King | 500 | 4% | 300 | שדרוג מקצוע |

## מה נותנת כל נקודה

לכל נקודה (מתוך 5 בכל רמה). העמודות האחרונות: מה משנות 10 נקודות לגיבור ברמה 10.

| מקצוע | סטט | לכל נקודה | HP (10 נק') | הגנה (10 נק') | DPS (10 נק') |
|---|---|---|---|---|---|
| Warrior | STR | attack 1 | +0 | +0 | +58% |
| Warrior | DEX | attack 0.34, crit_chance 0.005, attack_speed 0.006, accuracy 0.01 | +0 | +0 | +35% |
| Warrior | VIT | max_hp 5, defense 0.3334 | +50 | +3 | +0% |
| Warrior | ENE | max_stamina 2, skill_damage 0.01 | +0 | +0 | +0% |
| Archer | STR | attack 0.5, max_hp 2 | +20 | +0 | +31% |
| Archer | DEX | attack 0.7, crit_chance 0.0035, attack_speed 0.006, accuracy 0.01 | +0 | +0 | +63% |
| Archer | VIT | max_hp 5, defense 0.3334 | +50 | +3 | +0% |
| Archer | ENE | max_stamina 2, skill_damage 0.01 | +0 | +0 | +0% |
| Mage | STR | attack 0.5, max_hp 2 | +20 | +0 | +31% |
| Mage | DEX | attack 0.34, crit_chance 0.005, attack_speed 0.006, accuracy 0.01 | +0 | +0 | +36% |
| Mage | VIT | max_hp 5, defense 0.3334 | +50 | +3 | +0% |
| Mage | ENE | max_stamina 2, skill_damage 0.01, attack 1 | +0 | +0 | +62% |

## בניות לדוגמה (רמה 10, נגד Blue Slime)

"מאוזן": 60% בסטט הראשי, 20% ב-VIT, והשאר ב-DEX (לקשת: ב-STR).

| מקצוע | בנייה | HP | התקפה | הגנה | קריטי | שנ' בין מכות | DPS | שנ' עד שהיא הורגת |
|---|---|---|---|---|---|---|---|---|
| Warrior | הכול בסטט הראשי | 235 | 64 | 4 | 8% | 0.45 | 164 | 21 |
| Warrior | מאוזן | 280 | 49 | 7 | 12% | 0.43 | 141 | 32 |
| Warrior | הכול ב-VIT | 460 | 19 | 19 | 8% | 0.45 | 45 | 163 |
| Archer | הכול בסטט הראשי | 197 | 49 | 2 | 29% | 0.39 | 165 | 16 |
| Archer | מאוזן | 260 | 41 | 5 | 22% | 0.43 | 122 | 26 |
| Archer | הכול ב-VIT | 422 | 18 | 17 | 13% | 0.50 | 39 | 152 |
| Mage | הכול בסטט הראשי | 169 | 63 | 1 | 5% | 0.60 | 119 | 12 |
| Mage | מאוזן | 214 | 48 | 4 | 10% | 0.57 | 102 | 19 |
| Mage | הכול ב-VIT | 394 | 18 | 16 | 5% | 0.60 | 31 | 127 |

## סקילים (רמה 5, נגד Blue Slime)

"DPS למטרה": הנזק של שימוש אחד לחלק בזמן עד השימוש הבא, לפי ה-Cooldown או לפי קצב המילוי של ה-Stamina, הארוך מביניהם. הסקילים מצטרפים לתקיפה הרגילה, ולא באים במקומה.

| מקצוע | סקיל | נזק | Cooldown | עלות | DPS למטרה | מטרות | נזק לשימוש |
|---|---|---|---|---|---|---|---|
| Warrior | תקיפה רגילה | - | 0.45 | - | 84.6 | 1 / קשת | - |
| Warrior | Spin Slash | x2.0 | 1.0 | 40 | 19.6 | אזור | 65 |
| Warrior | Power Strike | x3.0 | 4.0 | 25 | 24.7 | אחת | 99 |
| Warrior | War Cry | - | 20.0 | 30 | - | באף | - |
| Warrior | Ground Slam | x2.2 | 8.0 | 35 | 9.0 | אזור | 72 |
| Warrior | Great Cleave | x4.0 | 8.0 | 45 | 16.6 | אזור | 132 |
| Archer | תקיפה רגילה | - | 0.45 | - | 74.6 | 1 / קשת | - |
| Archer | Multi Shot | x1.4 | 1.4 | 22 | 21.7 | אזור | 40 |
| Archer | Piercing Arrow | x3.2 | 3.5 | 25 | 26.5 | קו | 93 |
| Archer | Eagle Eye | - | 20.0 | 30 | - | באף | - |
| Archer | Arrow Rain | x0.9 x4 | 9.0 | 40 | 10.9 | אזור | 98 |
| Archer | Spirit Arrow | x4.5 | 7.0 | 45 | 18.9 | קו | 132 |
| Mage | תקיפה רגילה | - | 0.60 | - | 60.5 | 1 / קשת | - |
| Mage | Fireball | x2.0 | 1.2 | 18 | 43.9 | אזור | 79 |
| Mage | Frost Nova | x1.5 | 5.0 | 30 | 11.7 | אזור | 58 |
| Mage | Mana Shield | - | 20.0 | 30 | - | באף | - |
| Mage | Meteor | x3.2 | 10.0 | 45 | 12.7 | אזור | 127 |
| Mage | Chain Lightning | x2.8 | 7.0 | 45 | 15.7 | אזור | 110 |

## עץ הסקילים של הקשת

1 נקודת סקיל בכל רמה. רמה 2: 1, רמה 5: 4, רמה 10: 9, רמה 15: 14, רמה 20: 19, רמה 23: 22, רמה 30: 29. כדי למלא את כל העץ צריך 34 נקודות (כשהרמה הראשונה של סקיל מתחילה, של שדרוג המקצוע ושל ספר חינם), ולכן צריך לבחור. הנזק הוא כפול ההתקפה, לכל חץ או גל.

| ענף | סקיל | נפתח ברמה | צריך | מקסימום | Lv1 | Lv3 | מקסימום | מסלולים (במקסימום) |
|---|---|---|---|---|---|---|---|---|
| VOLLEY | Multi Shot | 1 | - | 5 | x1.40, 5 חצים, 1.4 שנ' | x1.64, 5 חצים, 1.4 שנ' | x1.88, 5 חצים, 1.4 שנ' | Volley: x1.88, 7 חצים, 1.4 שנ'<br>Focus Fire: x1.13, 3 חצים (כולם על אחד), 1.4 שנ' |
| VOLLEY | Arrow Rain | 5 | multi_shot 2 | 5 | x0.90 x4 גלים, אזור 130, 9.0 שנ' | x1.05 x5 גלים, אזור 146, 9.0 שנ' | x1.20 x6 גלים, אזור 162, 9.0 שנ' | - |
| VOLLEY | Fleet Foot | 6 | arrow_rain 1 | 3 | +4% run_speed, +2% evasion | +12% run_speed, +6% evasion | +12% run_speed, +6% evasion | - |
| PRECISION | Piercing Arrow | 1 | - | 5 | x3.20, חודר, 3.5 שנ' | x3.70, חודר, 3.1 שנ' | x4.20, חודר, 2.7 שנ' | Lance: x4.40, חודר, 2.7 שנ'<br>Heartseeker: x5.40, עוצר בראשון, +50% עלית, 2.7 שנ' |
| PRECISION | Spirit Arrow | 10 | piercing_arrow 3 | 5 | x4.50, חודר, 7.0 שנ' | x5.30, חודר, 6.5 שנ' | x6.10, חודר, 6.0 שנ' | - |
| HUNTER | Bow Mastery | 2 | - | 5 | +3% attack_percent, +2% accuracy | +9% attack_percent, +6% accuracy | +15% attack_percent, +10% accuracy | - |
| HUNTER | Eagle Eye | 3 | bow_mastery 1 | 5 | +25.0% קריטי, 10.0 שנ' | +30.0% קריטי, 11.0 שנ' | +35.0% קריטי, 12.0 שנ' | - |
| HUNTER | Keen Eyes | 6 | eagle_eye 1 | 5 | +2% crit_chance, +6% crit_damage | +6% crit_chance, +18% crit_damage | +10% crit_chance, +30% crit_damage | - |

## קריטי

מכה קריטית = x1.5 ועוד ה-Critical Damage. ההגנה יורדת מהמכה, אבל נשאר לפחות 20% ממנה. ההתחמקות פחות הדיוק, עד 60%.

| סיכוי | מכפיל | תוספת ממוצעת לנזק |
|---|---|---|
| 5% | x1.50 | x1.025 |
| 5% | x1.65 | x1.032 |
| 5% | x1.80 | x1.040 |
| 8% | x1.50 | x1.040 |
| 8% | x1.65 | x1.052 |
| 8% | x1.80 | x1.064 |
| 10% | x1.50 | x1.050 |
| 10% | x1.65 | x1.065 |
| 10% | x1.80 | x1.080 |
| 15% | x1.50 | x1.075 |
| 15% | x1.65 | x1.097 |
| 15% | x1.80 | x1.120 |
| 30% | x1.50 | x1.150 |
| 30% | x1.65 | x1.195 |
| 30% | x1.80 | x1.240 |

## ציוד (נגד Blue Slime)

"הכי טוב": בכל משבצת, הפריט הרגיל (Common) שהגיבור יכול ללבוש ברמה הזאת ונותן הכי הרבה DPS כפול שניות חיים. כולל ציוד שדרוג המקצוע ברמה 10 וציוד העץ הקדום (רק משלל) ברמה 12. "+6": אותו ציוד משודרג לכל +6 (בזהב). נקודות הסטטים כולן בסטט הראשי.

| מקצוע | רמה | ציוד | התקפה | HP | הגנה | DPS | DPS מול ההתחלה | שנ' בחיים | פריטים |
|---|---|---|---|---|---|---|---|---|---|
| Warrior | 1 | התחלה | 10 | 100 | 4 | 21 | +0% | 9 | Red Headband, Training Sword, Leather Gloves, Red Cape, Blue Plate Armor, Leather Boots |
| Warrior | 1 | הכי טוב | 10 | 100 | 4 | 21 | +0% | 9 | Red Headband, Training Sword, Leather Gloves, Red Cape, Blue Plate Armor, Leather Boots |
| Warrior | 6 | התחלה | 40 | 175 | 4 | 100 | +0% | 16 | Red Headband, Training Sword, Leather Gloves, Red Cape, Blue Plate Armor, Leather Boots |
| Warrior | 6 | הכי טוב | 52 | 215 | 8 | 132 | +32% | 29 | Verdant Headband, Crimson Sword, Verdant Gloves, Verdant Cape, Crimson Plate, Verdant Boots |
| Warrior | 6 | הכי טוב +6 | 65 | 289 | 17 | 166 | +66% | 105 | Verdant Headband, Crimson Sword, Verdant Gloves, Verdant Cape, Crimson Plate, Verdant Boots |
| Warrior | 10 | התחלה | 64 | 235 | 4 | 164 | +0% | 21 | Red Headband, Training Sword, Leather Gloves, Red Cape, Blue Plate Armor, Leather Boots |
| Warrior | 10 | הכי טוב | 76 | 293 | 8 | 207 | +26% | 36 | Verdant Headband, Crimson Sword, Verdant Gloves, Champion Cape, Crimson Plate, Swift Boots |
| Warrior | 10 | הכי טוב +6 | 90 | 377 | 17 | 242 | +48% | 131 | Verdant Headband, Crimson Sword, Hawk Gloves, Champion Cape, Crimson Plate, Verdant Boots |
| Warrior | 12 | התחלה | 76 | 265 | 4 | 195 | +0% | 24 | Red Headband, Training Sword, Leather Gloves, Red Cape, Blue Plate Armor, Leather Boots |
| Warrior | 12 | הכי טוב | 91 | 349 | 13 | 279 | +43% | 84 | Elderwood Band, Elderwood Blade, Elderwood Gloves, Elderwood Cape, Elderwood Plate, Elderwood Boots |
| Warrior | 12 | הכי טוב +6 | 110 | 462 | 25 | 338 | +73% | 166 | Elderwood Band, Elderwood Blade, Elderwood Gloves, Elderwood Cape, Elderwood Plate, Elderwood Boots |
| Archer | 1 | התחלה | 9 | 80 | 2 | 17 | +0% | 7 | Green Hood, Short Bow, Leather Gloves, Ranger Vest, Leather Boots |
| Archer | 1 | הכי טוב | 9 | 85 | 2 | 17 | +0% | 7 | Green Hood, Short Bow, Leather Gloves, Ranger Vest, Leather Boots, Red Cape |
| Archer | 6 | התחלה | 31 | 145 | 2 | 90 | +0% | 12 | Green Hood, Short Bow, Leather Gloves, Ranger Vest, Leather Boots |
| Archer | 6 | הכי טוב | 34 | 198 | 3 | 108 | +20% | 19 | Sporecap Hood, Jellystring Bow, Hawk Gloves, Shadow Vest, Verdant Boots, Verdant Cape |
| Archer | 6 | הכי טוב +6 | 49 | 274 | 12 | 148 | +66% | 63 | Sporecap Hood, Crimson Bow, Hawk Gloves, Shadow Vest, Verdant Boots, Verdant Cape |
| Archer | 10 | התחלה | 49 | 197 | 2 | 165 | +0% | 16 | Green Hood, Short Bow, Leather Gloves, Ranger Vest, Leather Boots |
| Archer | 10 | הכי טוב | 62 | 258 | 4 | 252 | +53% | 26 | Royal Jelly Circlet, Wispglass Bow, Hawk Gloves, Bramblehide Vest, Frogleap Boots, Duelist Cape |
| Archer | 10 | הכי טוב +6 | 76 | 352 | 15 | 310 | +88% | 116 | Royal Jelly Circlet, Wispglass Bow, Hawk Gloves, Thicket Vest, Frogleap Boots, Duelist Cape |
| Archer | 12 | התחלה | 58 | 223 | 2 | 209 | +0% | 18 | Green Hood, Short Bow, Leather Gloves, Ranger Vest, Leather Boots |
| Archer | 12 | הכי טוב | 74 | 319 | 7 | 308 | +48% | 40 | Royal Jelly Circlet, Wispglass Bow, Elderwood Gloves, Elderwood Vest, Elderwood Boots, Elderwood Cape |
| Archer | 12 | הכי טוב +6 | 90 | 424 | 19 | 392 | +88% | 168 | Elderwood Hood, Elderwood Bow, Elderwood Gloves, Elderwood Vest, Elderwood Boots, Elderwood Cape |
| Mage | 1 | התחלה | 9 | 70 | 1 | 14 | +0% | 5 | Sage Hat, Oak Staff, Violet Robe, Leather Boots |
| Mage | 1 | הכי טוב | 10 | 75 | 1 | 16 | +16% | 6 | Sage Hat, Oak Staff, Violet Robe, Leather Boots, Leather Gloves, Red Cape |
| Mage | 6 | התחלה | 39 | 125 | 1 | 72 | +0% | 9 | Sage Hat, Oak Staff, Violet Robe, Leather Boots |
| Mage | 6 | הכי טוב | 44 | 168 | 3 | 87 | +20% | 14 | Sage Hat, Ember Staff, Midnight Robe, Verdant Boots, Hawk Gloves, Verdant Cape |
| Mage | 6 | הכי טוב +6 | 58 | 240 | 11 | 115 | +60% | 44 | Sage Hat, Ember Staff, Midnight Robe, Verdant Boots, Hawk Gloves, Verdant Cape |
| Mage | 10 | התחלה | 63 | 169 | 1 | 119 | +0% | 12 | Sage Hat, Oak Staff, Violet Robe, Leather Boots |
| Mage | 10 | הכי טוב | 68 | 209 | 3 | 148 | +24% | 17 | Starlit Hat, Ember Staff, Midnight Robe, Swift Boots, Hawk Gloves, Duelist Cape |
| Mage | 10 | הכי טוב +6 | 82 | 298 | 13 | 179 | +50% | 68 | Starlit Hat, Ember Staff, Midnight Robe, Swift Boots, Hawk Gloves, Duelist Cape |
| Mage | 12 | התחלה | 75 | 191 | 1 | 142 | +0% | 14 | Sage Hat, Oak Staff, Violet Robe, Leather Boots |
| Mage | 12 | הכי טוב | 89 | 277 | 7 | 204 | +44% | 32 | Elderwood Hat, Elderwood Staff, Elderwood Robe, Elderwood Boots, Elderwood Gloves, Elderwood Cape |
| Mage | 12 | הכי טוב +6 | 108 | 390 | 19 | 249 | +75% | 139 | Elderwood Hat, Elderwood Staff, Elderwood Robe, Elderwood Boots, Elderwood Gloves, Elderwood Cape |

## שדרוג ציוד (בזהב)

מחיר: 35 x (1 + 0.2 x (רמת הפריט - 1)) x 1.45 בחזקת ה-+, מעוגל ל-5. בכישלון הפריט נשאר באותו +, ולניסיון הבא שלו נוסף 10% (`miss_bonus`). שום דבר לא נשבר. אבן מוסיפה 15%. "ניסיונות": ממוצע הניסיונות לכל +, בלי אבנים. בסוגריים: הזהב הממוצע עד ה-+ הזה מ-+0.

| שלב | סיכוי | ניסיונות | פריט רמה 1 | פריט רמה 6 | פריט רמה 12 |
|---|---|---|---|---|---|
| +0 -> +1 | 100% | 1.00 | 35 (35) | 70 (70) | 110 (110) |
| +1 -> +2 | 100% | 1.00 | 50 (85) | 100 (170) | 160 (270) |
| +2 -> +3 | 100% | 1.00 | 75 (160) | 145 (315) | 235 (505) |
| +3 -> +4 | 95% | 1.05 | 105 (270) | 215 (541) | 340 (862) |
| +4 -> +5 | 90% | 1.10 | 155 (441) | 310 (882) | 495 (1,406) |
| +5 -> +6 | 85% | 1.16 | 225 (701) | 450 (1,403) | 720 (2,240) |
| +6 -> +7 | 75% | 1.29 | 325 (1,120) | 650 (2,241) | 1040 (3,581) |
| +7 -> +8 | 70% | 1.37 | 470 (1,762) | 945 (3,532) | 1510 (5,644) |
| +8 -> +9 | 65% | 1.45 | 685 (2,756) | 1370 (5,520) | 2190 (8,822) |
| +9 -> +10 | 55% | 1.65 | 990 (4,393) | 1985 (8,801) | 3175 (14,070) |
| +10 -> +11 | 50% | 1.77 | 1440 (6,946) | 2875 (13,899) | 4600 (22,227) |
| +11 -> +12 | 45% | 1.91 | 2085 (10,927) | 4170 (21,860) | 6670 (34,961) |
| +12 -> +13 | 40% | 2.06 | 3025 (17,170) | 6045 (34,337) | 9675 (54,930) |
| +13 -> +14 | 35% | 2.24 | 4385 (26,997) | 8770 (53,990) | 14030 (86,371) |
| +14 -> +15 | 30% | 2.44 | 6355 (42,533) | 12715 (85,075) | 20340 (136,097) |

### דקות ציד בשביל השדרוג (פריט אחד, הזהב של לוחם באותה רמה)

| רמה | זהב בשעה | עד +3 | עד +6 | עד +10 | עד +15 |
|---|---|---|---|---|---|
| 6 | 6,249 | 3 | 13 | 85 | 817 |
| 12 | 10,784 | 3 | 12 | 78 | 757 |

### כמה כוח נותן השדרוג (כל הציוד הכי טוב, מול אותו ציוד ב-+0)

כל + מוסיף לפי המשבצת, כפול (1 + 0.08 x (רמת הפריט - 1)).

| מקצוע | רמה | + | התקפה | HP | הגנה | DPS |
|---|---|---|---|---|---|---|
| Warrior | 6 | +3 | 59 | 252 | 12 | +14% |
| Warrior | 6 | +6 | 65 | 289 | 17 | +26% |
| Warrior | 6 | +10 | 74 | 338 | 22 | +44% |
| Warrior | 6 | +15 | 85 | 400 | 29 | +66% |
| Warrior | 12 | +3 | 100 | 405 | 19 | +10% |
| Warrior | 12 | +6 | 110 | 462 | 25 | +21% |
| Warrior | 12 | +10 | 122 | 537 | 34 | +35% |
| Warrior | 12 | +15 | 138 | 631 | 44 | +53% |
| Archer | 6 | +3 | 40 | 236 | 8 | +19% |
| Archer | 6 | +6 | 49 | 274 | 12 | +38% |
| Archer | 6 | +10 | 58 | 324 | 18 | +64% |
| Archer | 6 | +15 | 69 | 388 | 26 | +96% |
| Archer | 12 | +3 | 79 | 361 | 13 | +6% |
| Archer | 12 | +6 | 90 | 424 | 19 | +27% |
| Archer | 12 | +10 | 102 | 499 | 28 | +44% |
| Archer | 12 | +15 | 118 | 593 | 38 | +67% |

| משבצת | תוספת לכל + (פריט רמה 1) |
|---|---|
| head | +0.5 defense, +2 max_hp |
| weapon | +1.25 attack |
| gloves | +0.4 attack |
| cape | +2.5 max_hp |
| armor | +0.6 defense, +3 max_hp |
| boots | +2.5 max_hp |

## כלכלה

| פריט | מחיר | הריגות Slime | הריגות Blue Slime |
|---|---|---|---|
| Red Potion | 20 | 7 | 2 |
| Blue Potion | 30 | 10 | 3 |
| Ember Stone | 300 | 100 | 30 |
| Training Sword | 120 | 40 | 12 |
| Blue Plate Armor | 200 | 67 | 20 |
| Book: Ground Slam | 800 | 267 | 80 |
| Rebirth Scroll | 1500 | 500 | 150 |

## שלל

השלל לפי משפחות מפלצות (`client/data/loot.json`): לכל משפחה רשימת ציוד משלה, סיכוי קטן לפריט ממנה, ופריט ייחודי (signature) בהטלה נפרדת. עילית: סיכוי גבוה יותר ודרגה טובה יותר. בוס: פריט אחד בטוח, ופריט ייחודי בסיכוי נמוך. אין הבטחה אחרי מספר הריגות. הטבלה לקשת, ל-100 הריגות, כולל עילית.

| מפלצת | רמה | משפחה | זהב להריגה | Red Potion | Blue Potion | Ember Stone | Moon Stone | ציוד | נדיר ומעלה | פריט ייחודי |
|---|---|---|---|---|---|---|---|---|---|---|
| Slime | 1 | Slimes | 3 | 12.0 | 1.5 | 3.0 | 0.6 | 0.43 | 0.066 | Jellystring Bow |
| Blue Slime | 3 | Slimes | 12 | 12.0 | 1.5 | 3.0 | 0.6 | 0.43 | 0.066 | Jellystring Bow |
| Spore Shroom | 4 | Mushrooms | 8 | 8.8 | 4.0 | 6.0 | 1.0 | 0.43 | 0.066 | Sporecap Hood |
| Twin Slime | 4 | Slimes | 9 | 12.0 | 1.5 | 3.0 | 0.6 | 0.43 | 0.066 | Jellystring Bow |
| Puffcap | 5 | Mushrooms | 10 | 8.8 | 4.0 | 6.0 | 1.0 | 0.43 | 0.066 | Sporecap Hood |
| Mossback Beetle | 6 | Beetles and Boars | 11 | 13.6 | 0.0 | 5.0 | 1.2 | 0.43 | 0.066 | Bramblehide Vest |
| Slime King | 8 | Slimes | 225 | 0.0 | 0.0 | 100.0 | 100.0 | 112.00 | 25.267 | Royal Jelly Circlet |
| Golden Slime | 3 | Slimes | 44 | 4.0 | 0.0 | 27.0 | 0.6 | 0.10 | 0.022 | - |
| Bramble Boar | 9 | Beetles and Boars | 21 | 13.6 | 0.0 | 5.0 | 1.2 | 0.43 | 0.066 | Bramblehide Vest |
| Lantern Wisp | 10 | Twilight Spirits | 19 | 10.4 | 5.0 | 2.0 | 1.8 | 0.43 | 0.066 | Wispglass Bow |
| Dusk Imp | 11 | Twilight Spirits | 21 | 10.4 | 5.0 | 2.0 | 1.8 | 0.43 | 0.066 | Wispglass Bow |
| Rootling | 13 | Grove Guardians | 28 | 13.6 | 3.0 | 5.0 | 1.6 | 0.43 | 0.066 | Mossbound Gloves |
| Moss Golem | 15 | Grove Guardians | 42 | 13.6 | 3.0 | 5.0 | 1.6 | 0.43 | 0.066 | Mossbound Gloves |
| Bubble Slime | 6 | Slimes | 14 | 12.0 | 1.5 | 3.0 | 0.6 | 0.43 | 0.066 | Jellystring Bow |
| Bubblet | 5 | Slimes | 3 | 12.0 | 1.5 | 3.0 | 0.6 | 0.10 | 0.022 | - |
| Snapjaw Turtle | 8 | Lakefolk | 21 | 13.6 | 2.0 | 4.0 | 0.6 | 0.43 | 0.066 | Frogleap Boots |
| Marsh Frog | 9 | Lakefolk | 19 | 13.6 | 2.0 | 4.0 | 0.6 | 0.43 | 0.066 | Frogleap Boots |
| Rock Beetle | 14 | Beetles and Boars | 30 | 13.6 | 0.0 | 5.0 | 1.2 | 0.43 | 0.066 | Bramblehide Vest |
| Crag Imp | 15 | Ridge Hunters | 31 | 12.0 | 3.0 | 2.0 | 1.8 | 0.43 | 0.066 | Galefeather Cape |
| Gale Harpy | 16 | Ridge Hunters | 35 | 12.0 | 3.0 | 2.0 | 1.8 | 0.43 | 0.066 | Galefeather Cape |
| Stormcrest Roc | 17 | Ridge Hunters | 525 | 100.0 | 60.0 | 100.0 | 100.0 | 110.00 | 24.816 | Stormcaller Longbow |
| Stone Gargoyle | 17 | Ruin Wardens | 39 | 12.0 | 4.0 | 5.0 | 2.1 | 0.43 | 0.109 | Moonfall Bow |
| Mimic | 18 | Ruin Wardens | 104 | 12.0 | 4.0 | 5.0 | 12.1 | 3.15 | 0.459 | Moonfall Bow |
| Ruin Sentinel | 18 | Ruin Wardens | 44 | 12.0 | 4.0 | 5.0 | 2.1 | 0.43 | 0.109 | Moonfall Bow |
| Snow Wolf | 19 | Frost Beasts | 44 | 13.6 | 4.0 | 5.0 | 2.1 | 0.43 | 0.109 | Frostfang Bow |
| Frost Wraith | 20 | Frost Beasts | 45 | 13.6 | 4.0 | 5.0 | 2.1 | 0.43 | 0.109 | Frostfang Bow |
| Ice Golem | 21 | Frost Beasts | 53 | 13.6 | 4.0 | 5.0 | 2.1 | 0.43 | 0.109 | Frostfang Bow |
| Frost Wyrm | 23 | Frost Beasts | 900 | 100.0 | 80.0 | 100.0 | 100.0 | 112.00 | 34.560 | Frostfang Bow |

### שלל בשעה (קשת, ציוד התחלה, אותה מפלצת כמו בקצב עליית הרמות)

הטבלה מניחה הריגה רצופה עם 5 שניות בין מפלצות, כך שבמשחק אמיתי יוצא פחות. "שעות ל...": כמה שעות בממוצע עד שנופל אחד. סימולציה של הטלות אמיתיות: `tools/loot_sim.py`.

| רמה | מפלצת | הריגות בשעה | זהב בשעה | שיקוי אדום בשעה | שיקוי כחול בשעה | ציוד רגיל בשעה | שעות לנדיר | שעות לאפי | שעות לייחודי |
|---|---|---|---|---|---|---|---|---|---|
| 1 | Slime | 506 | 1761 | 61 | 8 | 1.8 | 3.0 | 17.4 | 3.8 |
| 3 | Blue Slime | 458 | 5311 | 55 | 7 | 1.7 | 3.3 | 19.3 | 4.2 |
| 5 | Puffcap | 567 | 5918 | 50 | 23 | 2.0 | 2.7 | 15.6 | 3.4 |
| 7 | Snapjaw Turtle | 299 | 6248 | 41 | 6 | 1.1 | 5.0 | 29.5 | 6.5 |
| 9 | Lantern Wisp | 507 | 9404 | 53 | 25 | 1.8 | 3.0 | 17.4 | 3.8 |
| 11 | Dusk Imp | 498 | 10683 | 52 | 25 | 1.8 | 3.0 | 17.7 | 3.9 |
| 13 | Rootling | 420 | 11701 | 57 | 13 | 1.5 | 3.6 | 21.0 | 4.6 |
| 15 | Gale Harpy | 461 | 16046 | 55 | 14 | 1.7 | 3.3 | 19.1 | 4.2 |

### תפקיד לכל שלב (U10)

לכל שלב באזור (I, II, III) תפקיד משלו (`stage` ב-`maps.json`): ב-I מעט עילית, ב-II יותר ציוד, וב-III פי 2 עילית. לעילית סיכוי פי 10 לפריט הייחודי. הטבלה לקשת, ל-1,000 הריגות, לפי תמהיל המפלצות של המפה. הטור "ציוד" הוא בלי הפריט הייחודי.

| מפה | התפקיד | עילית | ציוד | ציוד ל-1,000 | ייחודי ל-1,000 |
|---|---|---|---|---|---|
| Green Meadow I | Calm fields, few elites | 2% | x1 | 3.0 | 0.35 |
| Green Meadow II | Gear drops more often here | 8% | x1.5 | 5.6 | 0.52 |
| Green Meadow III | Elites gather here | 16% | x1 | 4.7 | 0.73 |
| Mossy Woods I | Calm woods, few elites | 2% | x1 | 3.0 | 0.35 |
| Mossy Woods II | Gear drops more often here | 8% | x1.5 | 5.6 | 0.52 |
| Mossy Woods III | Elites gather here | 16% | x1 | 4.7 | 0.73 |

### הפריטים הייחודיים (לקשת)

| פריט | רמה | משבצת | נתונים |
|---|---|---|---|
| Jellystring Bow | 3 | weapon | attack 6, crit_chance 0.03, attack_speed 0.08 |
| Sporecap Hood | 5 | head | max_hp 14, evasion 0.03, accuracy 0.06, crit_chance 0.02 |
| Bramblehide Vest | 7 | armor | max_hp 34, defense 4, evasion 0.03, attack 2 |
| Frogleap Boots | 8 | boots | max_hp 12, evasion 0.04, attack_speed 0.07, max_stamina 15 |
| Royal Jelly Circlet | 8 | head | max_hp 24, attack 3, crit_chance 0.03, evasion 0.02 |
| Wispglass Bow | 10 | weapon | attack 11, crit_chance 0.04, crit_damage 0.15, accuracy 0.04 |
| Mossbound Gloves | 13 | gloves | attack 5, crit_chance 0.03, defense 2, accuracy 0.04 |
| Galefeather Cape | 15 | cape | max_hp 24, evasion 0.04, attack_speed 0.07, crit_damage 0.12 |
| Stormcaller Longbow | 16 | weapon | attack 17, crit_chance 0.05, attack_speed 0.06, crit_damage 0.12 |

### דרגות

רגיל: הטלה אחת. עילית: הטוב מבין 2 הטלות. בוס: הטוב מבין 2, ולפחות uncommon. "התחלת הטווח": כמה מהטווח של כל בונוס דרגה גבוהה מדלגת (פריט נדיר מקבל בונוסים גבוהים יותר).

| דרגה | בונוסים | התחלת הטווח | שניות על הרצפה | רגיל | עילית | בוס |
|---|---|---|---|---|---|---|
| Common | 0 | 0% | 60 | 64.0% | 41.0% | 0.0% |
| Uncommon | 1 | 0% | 60 | 24.0% | 36.5% | 77.4% |
| Rare | 2 | 30% | 90 | 10.0% | 18.6% | 18.6% |
| Epic | 3 | 60% | 120 | 2.0% | 4.0% | 4.0% |

### טווחי הבונוסים האקראיים

הטווח גדל עם רמת הפריט: מספרים שלמים ב-12% לכל רמה, אחוזים ב-4% לכל רמה (`option_growth`).

| בונוס | רמה 1 | רמה 6 | רמה 12 | רמה 12 נדיר | רמה 12 אפי |
|---|---|---|---|---|---|
| attack | 1~3 | 2~5 | 2~7 | 4~7 | 5~7 |
| max_hp | 5~15 | 8~24 | 12~35 | 19~35 | 26~35 |
| defense | 1~2 | 2~3 | 2~5 | 3~5 | 4~5 |
| crit_chance | 1~3% | 1~3.5% | 1.5~4.5% | 2.5~4.5% | 3~4.5% |
| evasion | 1~2% | 1~2.5% | 1.5~3% | 2~3% | 2.5~3% |
| max_stamina | 5~15 | 8~24 | 12~35 | 19~35 | 26~35 |
| crit_damage | 5~15% | 6~18% | 7~21.5% | 11.5~21.5% | 16~21.5% |
| accuracy | 2~5% | 2.5~6% | 3~7% | 4~7% | 5.5~7% |
| attack_speed | 3~8% | 3.5~9.5% | 4.5~11.5% | 6.5~11.5% | 8.5~11.5% |
