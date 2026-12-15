#!/usr/bin/env python3
"""Builds data/meal-recipes.json: the recipes the meal generator draws from.

Every ingredient names the exact food-database entry it resolves to (a name prefix). Numbers always come from that entry at runtime; the
grams here are one regular serving and the app scales them to fit what's left of the day. Run from the repo root:
    python3 tools/recipes/build_recipes.py        # writes data/meal-recipes.json and checks every ingredient against App/Resources/foods.sqlite
"""
import json, sqlite3, sys, itertools, collections

# key -> (label shown in the app, database name prefix)
P = {
 'chicken': ('Chicken breast, cooked', 'Chicken, broilers or fryers, breast, meat only, cooked, roasted'),
 'thigh': ('Chicken thigh, cooked', 'Chicken, broilers or fryers, thigh, meat only, cooked, roasted'),
 'turkey': ('Ground turkey', 'Turkey, ground, 93% lean, 7% fat, raw'),
 'beef': ('Lean ground beef', 'Beef, ground, 90% lean meat / 10% fat, raw'),
 'flank': ('Flank steak, cooked', 'Beef, flank, steak, separable lean only'),
 'sirloin': ('Sirloin steak, cooked', 'Beef, top sirloin, steak, separable lean only'),
 'pork': ('Pork tenderloin, cooked', 'Pork, fresh, loin, tenderloin, separable lean only, cooked, roasted'),
 'salmon': ('Salmon, cooked', 'Fish, salmon, Atlantic, farmed, cooked, dry heat'),
 'cod': ('Cod, cooked', 'Fish, cod, Atlantic, cooked, dry heat'),
 'tilapia': ('Tilapia, cooked', 'Fish, tilapia, cooked, dry heat'),
 'tuna': ('Tuna, canned', 'Fish, tuna, light, canned in water, drained solids'),
 'shrimp': ('Shrimp, cooked', 'Crustaceans, shrimp, mixed species, cooked, moist heat'),
 'tofu': ('Firm tofu', 'Tofu, extra firm, prepared with nigari'),
 'tempeh': ('Tempeh', 'Tempeh, cooked'),
 'egg': ('Eggs', 'Egg, whole, raw, fresh'),
 'eggwhite': ('Egg whites', 'Egg, white, raw, fresh'),
 'hbegg': ('Hard-boiled eggs', 'Egg, whole, cooked, hard-boiled'),
 'bacon': ('Turkey bacon', 'Turkey bacon, cooked'),
 'ham': ('Ham', 'Ham, sliced, regular'),
 'deli': ('Deli turkey', 'Turkey breast, low salt, prepackaged or deli, luncheon meat'),
 'jerky': ('Beef jerky', 'Beef jerky'),
 'black': ('Black beans, cooked', 'Beans, black, mature seeds, cooked, boiled, without salt'),
 'kidney': ('Kidney beans', 'Beans, kidney, red, mature seeds, canned, drained solids'),
 'pinto': ('Pinto beans, cooked', 'Beans, pinto, mature seeds, cooked, boiled, without salt'),
 'chickpea': ('Chickpeas', 'Chickpeas (garbanzo beans, bengal gram), mature seeds, canned, drained'),
 'lentil': ('Lentils, cooked', 'Lentils, mature seeds, cooked, boiled, without salt'),
 'edamame': ('Edamame', 'Edamame, frozen, prepared'),
 'rice': ('White rice, cooked', 'Rice, white, long-grain, regular, enriched, cooked'),
 'brice': ('Brown rice, cooked', 'Rice, brown, long-grain, cooked'),
 'pasta': ('Pasta, cooked', 'Pasta, cooked, enriched, without added salt'),
 'wwpasta': ('Whole-wheat pasta, cooked', 'Pasta, whole-wheat, cooked'),
 'quinoa': ('Quinoa, cooked', 'Quinoa, cooked'),
 'couscous': ('Couscous, cooked', 'Couscous, cooked'),
 'noodle': ('Egg noodles, cooked', 'Noodles, egg, cooked, enriched, with added salt'),
 'potato': ('Baked potato', 'Potatoes, baked, flesh and skin, without salt'),
 'sweetpot': ('Baked sweet potato', 'Sweet potato, cooked, baked in skin, flesh, without salt'),
 'oats': ('Rolled oats', 'Oats, whole grain, rolled, old fashioned'),
 'bread': ('Whole wheat bread', 'Bread, whole-wheat, commercially prepared'),
 'bagel': ('Bagel', 'Bagels, plain'),
 'tortilla': ('Flour tortilla', 'Tortillas, ready-to-bake or -fry, flour, shelf stable'),
 'cornt': ('Corn tortillas', 'Tortillas, ready-to-bake or -fry, corn'),
 'pita': ('Whole-wheat pita', 'Bread, pita, whole-wheat'),
 'muffin': ('English muffin', 'English muffins, plain'),
 'bun': ('Burger bun', 'Rolls, hamburger or hotdog, plain'),
 'cracker': ('Whole-wheat crackers', 'Crackers, whole-wheat'),
 'chips': ('Tortilla chips', 'Snacks, tortilla chips, plain, white corn, salted'),
 'ricecake': ('Rice cakes', 'Snacks, rice cakes, brown rice, plain, unsalted'),
 'popcorn': ('Air-popped popcorn', 'Snacks, popcorn, air-popped'),
 'broccoli': ('Broccoli', 'Broccoli, raw'),
 'spinach': ('Spinach', 'Spinach, raw'),
 'redpep': ('Red pepper', 'Peppers, bell, red, raw'),
 'greenpep': ('Green pepper', 'Peppers, bell, green, raw'),
 'onion': ('Onion', 'Onions, raw'),
 'tomato': ('Tomato', 'Tomatoes, red, ripe, raw'),
 'cuke': ('Cucumber', 'Cucumber, with peel, raw'),
 'carrot': ('Carrots', 'Carrots, raw'),
 'zucchini': ('Zucchini', 'Squash, summer, zucchini, includes skin, raw'),
 'mushroom': ('Mushrooms', 'Mushrooms, white, raw'),
 'romaine': ('Romaine lettuce', 'Lettuce, cos or romaine, raw'),
 'cauli': ('Cauliflower', 'Cauliflower, raw'),
 'greenbean': ('Green beans', 'Beans, snap, green, raw'),
 'asparagus': ('Asparagus', 'Asparagus, raw'),
 'kale': ('Kale', 'Kale, raw'),
 'corn': ('Sweet corn', 'Corn, sweet, yellow, raw'),
 'peas': ('Peas', 'Peas, green, raw'),
 'avocado': ('Avocado', 'Avocados, raw, all commercial varieties'),
 'cabbage': ('Cabbage', 'Cabbage, raw'),
 'celery': ('Celery', 'Celery, raw'),
 'eggplant': ('Eggplant', 'Eggplant, raw'),
 'banana': ('Banana', 'Bananas, raw'),
 'apple': ('Apple', 'Apples, raw, with skin'),
 'blueberry': ('Blueberries', 'Blueberries, raw'),
 'strawberry': ('Strawberries', 'Strawberries, raw'),
 'raspberry': ('Raspberries', 'Raspberries, raw'),
 'orange': ('Orange', 'Oranges, raw, all commercial varieties'),
 'grapes': ('Grapes', 'Grapes, red'),
 'mango': ('Mango', 'Mango, raw'),
 'pineapple': ('Pineapple', 'Pineapple, raw'),
 'pear': ('Pear', 'Pears, raw, bartlett'),
 'melon': ('Watermelon', 'Watermelon, raw'),
 'kiwi': ('Kiwi', 'Kiwifruit, green, raw'),
 'greek': ('Greek yogurt, nonfat', 'Yogurt, Greek, plain, nonfat'),
 'greekv': ('Vanilla Greek yogurt', 'Yogurt, Greek, vanilla, nonfat'),
 'cottage': ('Cottage cheese, 2%', 'Cheese, cottage, lowfat, 2% milkfat'),
 'milk': ('2% milk', 'Milk, reduced fat, fluid, 2% milkfat'),
 'soymilk': ('Soy milk', 'Soymilk, original and vanilla, unfortified'),
 'cheddar': ('Cheddar', 'Cheese, Cheddar'),
 'mozz': ('Mozzarella', 'Cheese, Mozzarella, part skim'),
 'feta': ('Feta', 'Cheese, feta, whole milk, crumbled'),
 'parm': ('Parmesan', 'Cheese, Parmesan, dry grated'),
 'swiss': ('Swiss cheese', 'Cheese, Swiss'),
 'provolone': ('Provolone', 'Cheese, Provolone'),
 'cream': ('Light cream cheese', 'Cheese, cream, low fat'),
 'ricotta': ('Ricotta', 'Cheese, ricotta, part skim milk'),
 'butter': ('Butter', 'Butter, salted'),
 'oil': ('Olive oil', 'Oil, olive, salad or cooking'),
 'pb': ('Peanut butter', 'Peanut butter, creamy'),
 'ab': ('Almond butter', 'Nuts, almond butter, plain, without salt added'),
 'almond': ('Almonds', 'Almonds, unroasted'),
 'walnut': ('Walnuts', 'Nuts, walnuts, English, halves, raw'),
 'cashew': ('Cashews', 'Nuts, cashew nuts, raw'),
 'pistachio': ('Pistachios', 'Nuts, pistachio nuts, raw'),
 'sunflower': ('Sunflower seeds', 'Seeds, sunflower seed, kernel, raw'),
 'pumpkin': ('Pumpkin seeds', 'Seeds, pumpkin seeds (pepitas), raw'),
 'chia': ('Chia seeds', 'Seeds, chia seeds, dried'),
 'flax': ('Ground flax', 'Seeds, flaxseed'),
 'raisin': ('Raisins', 'Raisins'),
 'date': ('Dates', 'Dates, medjool'),
 'honey': ('Honey', 'Honey'),
 'maple': ('Maple syrup', 'Syrups, maple'),
 'jam': ('Jam', 'Jams and preserves, no sugar'),
 'hummus': ('Hummus', 'Hummus, plain'),
 'salsa': ('Salsa', 'Sauce, salsa, ready-to-serve'),
 'marinara': ('Marinara sauce', 'Sauce, pasta, spaghetti/marinara, ready-to-serve'),
 'teriyaki': ('Teriyaki sauce', 'Sauce, teriyaki, ready-to-serve'),
 'soy': ('Soy sauce', 'Soy sauce'),
 'mayo': ('Mayonnaise', 'Mayonnaise, regular'),
 'mustard': ('Mustard', 'Mustard, prepared, yellow'),
 'ranch': ('Ranch dressing', 'Salad dressing, ranch dressing, regular'),
 'italian': ('Italian dressing', 'Salad dressing, Italian dressing, commercial, regular'),
 'cantom': ('Canned tomatoes', 'Tomatoes, red, ripe, canned, packed in tomato juice'),
 'coconut': ('Coconut milk', 'Nuts, coconut milk, canned'),
 'choc': ('Dark chocolate', 'Chocolate, dark, 45- 59% cacao solids'),
 'olive': ('Olives', 'Olives, ripe, canned'),
 'garlic': ('Garlic', 'Garlic, raw'),
}

R = []   # the recipes
def add(meal, mode, title, minutes, steps, ings):
    """ings: list of (key, grams)."""
    R.append({"meal": meal, "mode": mode, "title": title, "minutes": minutes, "steps": steps,
              "ingredients": [{"label": P[k][0], "prefix": P[k][1], "grams": g} for k, g in ings]})

def names(*ks): return [P[k][0].lower().split(',')[0] for k in ks]
def nm(k): return P[k][0].split(',')[0].lower()

# ------------------------------------------------------------------------------------------------ BREAKFAST (light)
fruits = ['banana', 'blueberry', 'strawberry', 'raspberry', 'mango', 'pineapple', 'apple', 'pear', 'kiwi', 'orange']
for f in fruits:      # Greek yogurt parfaits
    for topper, tg in [('almond', 15), ('walnut', 15), ('pumpkin', 12)]:
        add('breakfast', 'instant', f"Greek yogurt with {nm(f)} and {nm(topper)}", 3,
            [f"Spoon the yogurt into a bowl.", f"Slice the {nm(f)} over it and sprinkle on the {nm(topper)}."],
            [('greek', 200), (f, 100), (topper, tg)])
for f, extra in [('banana', 'pb'), ('blueberry', 'almond'), ('apple', 'walnut'), ('strawberry', 'ab'), ('mango', 'cashew'), ('pear', 'walnut'), ('raspberry', 'ab'), ('banana', 'ab')]:
    add('breakfast', 'little', f"{nm(f).capitalize()} and {nm(extra)} oatmeal", 8,
        ["Microwave the oats with the milk for 2–3 minutes, stirring once.", f"Top with the {nm(f)} and {nm(extra)}."],
        [('oats', 45), ('milk', 220), (f, 100), (extra, 15)])
for f, extra in [('blueberry', 'chia'), ('strawberry', 'almond'), ('banana', 'chia'), ('apple', 'walnut'), ('mango', 'chia'), ('raspberry', 'pumpkin')]:
    add('breakfast', 'instant', f"Overnight oats with {nm(f)} and {nm(extra)}", 5,
        ["The night before, stir the oats, milk, yogurt and seeds or nuts together in a jar.", "Cover and refrigerate overnight.", f"In the morning top with the {nm(f)}."],
        [('oats', 40), ('milk', 120), ('greek', 100), (extra, 12), (f, 80)])
for v in ['spinach', 'mushroom', 'redpep', 'tomato', 'onion', 'zucchini']:
    for cheese, cg in [('cheddar', 20), ('feta', 20)]:
        add('breakfast', 'little', f"{nm(v).capitalize()} and {nm(cheese)} scramble on toast", 10,
            [f"Chop the {nm(v)} and beat the eggs.", f"Melt the butter in a pan, soften the {nm(v)} for 2 minutes, then add the eggs.", f"Stir gently until just set, fold in the {nm(cheese)}, and serve on the toast."],
            [('egg', 120), (v, 50), (cheese, cg), ('bread', 40), ('butter', 4)])
for v1, v2 in [('spinach', 'mushroom'), ('redpep', 'onion'), ('tomato', 'spinach'), ('zucchini', 'tomato'), ('mushroom', 'onion'), ('broccoli', 'cheddar')]:
    a, b = (v1, v2)
    add('breakfast', 'lots', f"{nm(a).capitalize()} and {nm(b)} omelet", 15,
        [f"Dice the {nm(a)} and {nm(b)}.", "Heat the oil in a non-stick pan over medium heat and soften the vegetables, 3 minutes.", "Beat the eggs and pour them over; cook until the edges set, lifting them to let the raw egg run under.", "Fold the omelet over, cook 1 minute more and slide onto a plate."],
        [('egg', 150), (a, 50), (b, 40) if b != 'cheddar' else ('cheddar', 25), ('oil', 5)])
for top, tg, extra, eg in [('avocado', 70, 'egg', 50), ('tomato', 80, 'cottage', 80), ('banana', 80, 'pb', 16), ('strawberry', 80, 'ricotta', 60), ('avocado', 60, 'hbegg', 50), ('mushroom', 60, 'egg', 50)]:
    add('breakfast', 'little', f"{nm(top).capitalize()} toast with {nm(extra)}", 8,
        ["Toast the bread.", f"Top with the {nm(extra)} and {nm(top)}.", "Season with a pinch of salt and pepper."],
        [('bread', 60), (top, tg), (extra, eg)])
for fill, fg, extra, eg in [('black', 70, 'cheddar', 25), ('bacon', 30, 'cheddar', 25), ('ham', 40, 'swiss', 25), ('pinto', 70, 'salsa', 40), ('turkey', 60, 'mozz', 25)]:
    add('breakfast', 'lots', f"Breakfast burrito with {nm(fill)}", 15,
        ["Warm the tortilla in a dry pan.", "Scramble the eggs with a little of the oil until just set." if fill != 'turkey' else "Brown the turkey in the oil, then add the eggs and scramble until just set.",
         f"Spoon the eggs, {nm(fill)} and {nm(extra)} down the middle.", "Fold in the sides and roll it up; toast seam-side down for 1 minute."],
        [('tortilla', 60), ('egg', 100), (fill, fg), (extra, eg), ('oil', 4)])
for f, m in [('banana', 'milk'), ('strawberry', 'milk'), ('mango', 'soymilk'), ('blueberry', 'milk'), ('raspberry', 'soymilk'), ('pineapple', 'milk')]:
    for ex, eg in [('pb', 16), ('oats', 25)]:
        add('breakfast', 'instant', f"{nm(f).capitalize()} {nm(ex)} smoothie", 4,
            ["Add everything to a blender.", "Blend until smooth, 45 seconds."], [(f, 120), (m, 200), ('greek', 100), (ex, eg)])
for f in ['blueberry', 'strawberry', 'peach' if False else 'pineapple', 'mango', 'raspberry', 'kiwi']:
    add('breakfast', 'instant', f"Cottage cheese with {nm(f)}", 3, [f"Spoon the cottage cheese into a bowl and top with the {nm(f)} and almonds."],
        [('cottage', 180), (f, 100), ('almond', 12)])
for meat, mg, ch in [('bacon', 30, 'cheddar'), ('ham', 45, 'swiss'), ('egg', 0, 'provolone'), ('turkey', 70, 'cheddar')]:
    add('breakfast', 'little', f"English muffin {'egg and ' + nm(meat) if meat not in ('egg',) else 'egg'} sandwich", 10,
        ["Toast the muffin.", "Cook the egg in a small pan until set." if meat != 'turkey' else "Brown the turkey patty and cook the egg.", f"Stack the egg, {nm(meat) if meat != 'egg' else 'cheese'} and {nm(ch)} in the muffin."],
        [('muffin', 57), ('egg', 60), (ch, 20)] + ([(meat, mg)] if mg else []))
for starch, sg in [('potato', 150), ('sweetpot', 150)]:
    for meat in ['bacon', 'ham', 'turkey']:
        add('breakfast', 'lots', f"{nm(starch).capitalize()} breakfast hash with {nm(meat)}", 25,
            [f"Dice the {nm(starch)}, pepper and onion.", "Heat the oil in a skillet over medium-high heat and cook the potatoes 10 minutes, turning, until crisp.", f"Add the pepper, onion and {nm(meat)}; cook 5 more minutes.", "Push to the side, fry the eggs in the gap and serve on top."],
            [(starch, sg), (meat, 50 if meat != 'turkey' else 70), ('redpep', 40), ('onion', 30), ('egg', 100), ('oil', 6)])
for lead in ['pb', 'ab']:
    for f in ['banana', 'apple', 'strawberry']:
        add('breakfast', 'instant', f"{nm(lead).capitalize()} and {nm(f)} rice cakes", 3, [f"Spread the {nm(lead)} on the rice cakes and top with sliced {nm(f)}."], [('ricecake', 18), (lead, 20), (f, 90), ('greek', 100)])

# ------------------------------------------------------------------------------------------------ LUNCH (medium or heavy)
proteins_l = [('chicken', 110), ('tuna', 100), ('turkey', 0), ('deli', 85), ('shrimp', 100), ('tofu', 120), ('hbegg', 100), ('salmon', 100)]
for p, pg in [('chicken', 110), ('deli', 85), ('tuna', 100), ('hbegg', 100), ('tofu', 110), ('shrimp', 100)]:
    for wrap, wg in [('tortilla', 60), ('pita', 60)]:
        for veg in ['romaine', 'spinach']:
            add('lunch', 'instant' if p in ('deli', 'tuna', 'hbegg') else 'little', f"{nm(p).capitalize()} {nm(wrap).replace('flour ', '')} wrap with {nm(veg)}", 6,
                [f"Lay the {nm(veg)} on the {nm(wrap)}.", f"Add the {nm(p)}, cheese and hummus.", "Roll up tightly and slice in half."],
                [(wrap, wg), (p, pg), (veg, 30), ('hummus', 30), ('provolone', 20)])
for p, pg in [('chicken', 120), ('tuna', 100), ('shrimp', 110), ('salmon', 110), ('hbegg', 110), ('tofu', 120), ('thigh', 110), ('sirloin', 100)]:
    for base, bg in [('romaine', 80), ('kale', 70), ('spinach', 70)]:
        add('lunch', 'little' if p in ('chicken', 'shrimp', 'salmon', 'thigh', 'sirloin') else 'instant', f"{nm(p).capitalize()} salad on {nm(base)}", 10,
            [f"Put the {nm(base)} in a big bowl.", "Chop the cucumber and tomato and add them with the olives.", f"Top with the {nm(p)}.", "Dress with the oil and a squeeze of lemon, or the dressing."],
            [(base, bg), (p, pg), ('cuke', 60), ('tomato', 70), ('olive', 15), ('feta', 20), ('oil', 8)])
for p, pg in [('chicken', 130), ('thigh', 130), ('black', 110), ('chickpea', 120), ('tofu', 130), ('sirloin', 110), ('salmon', 120), ('shrimp', 120)]:
    for grain, gg in [('rice', 170), ('brice', 170), ('quinoa', 160)]:
        add('lunch', 'lots', f"{nm(p).capitalize()} and {nm(grain)} bowl", 25,
            [f"Cook the {nm(grain)} according to the package.", f"Season and cook the {nm(p)} in a pan with the oil." if p not in ('black', 'chickpea') else f"Warm the {nm(p)} with a pinch of cumin and salt.",
             "Steam or sauté the broccoli and pepper until just tender.", "Pile everything in a bowl and top with the salsa."],
            [(grain, gg), (p, pg), ('broccoli', 80), ('redpep', 50), ('salsa', 40), ('oil', 6)])
for p, pg in [('chicken', 100), ('deli', 70), ('tuna', 90), ('ham', 60), ('turkey', 0)]:
    pass
for fill, fg, ch, cg in [('chicken', 70, 'cheddar', 28), ('black', 80, 'cheddar', 28), ('ham', 55, 'swiss', 28), ('shrimp', 75, 'mozz', 28), ('tofu', 80, 'mozz', 25), ('pinto', 80, 'cheddar', 28)]:
    add('lunch', 'little', f"{nm(fill).capitalize()} and {nm(ch)} quesadilla", 12,
        [f"Put the {nm(fill)}, {nm(ch)} and pepper on half of each tortilla and fold over.", "Cook in a dry pan over medium heat, 2–3 minutes per side, until golden and melted.", "Cut into wedges and serve with the salsa."],
        [('tortilla', 90), (fill, fg), (ch, cg), ('redpep', 40), ('salsa', 50)])
for soup, parts in [
    ('Chicken noodle soup', [('chicken', 100), ('noodle', 100), ('carrot', 60), ('celery', 40), ('onion', 40), ('oil', 5)]),
    ('Lentil and carrot soup', [('lentil', 180), ('carrot', 80), ('onion', 60), ('cantom', 150), ('oil', 6)]),
    ('Tomato and white bean soup', [('cantom', 250), ('kidney', 120), ('onion', 60), ('spinach', 40), ('oil', 6), ('parm', 8)]),
    ('Chickpea and spinach stew', [('chickpea', 150), ('spinach', 70), ('cantom', 200), ('onion', 60), ('oil', 6)]),
    ('Turkey chili', [('turkey', 110), ('kidney', 110), ('cantom', 200), ('onion', 60), ('greenpep', 60), ('oil', 4)]),
    ('Beef and vegetable soup', [('beef', 100), ('potato', 120), ('carrot', 60), ('celery', 40), ('cantom', 150), ('onion', 40)]),
    ('Sausage-free minestrone', [('kidney', 100), ('wwpasta', 80), ('zucchini', 60), ('carrot', 50), ('cantom', 180), ('onion', 40), ('parm', 8)]),
    ('Black bean soup', [('black', 180), ('onion', 60), ('redpep', 50), ('cantom', 120), ('oil', 6), ('cheddar', 20)])]:
    add('lunch', 'lots', soup, 40,
        ["Chop the vegetables.", "Warm the oil in a pot over medium heat and soften the onion for 4 minutes.", "Add everything else with enough water to cover.", "Simmer, covered, for 25–30 minutes until the vegetables are tender.", "Season and serve hot."], parts)
for bread, bgm in [('bread', 80), ('pita', 60), ('bun', 55), ('bagel', 85)]:
    for fill, fg, extra, eg in [('deli', 90, 'swiss', 25), ('chicken', 100, 'provolone', 25), ('tuna', 100, 'cheddar', 25), ('ham', 70, 'cheddar', 25), ('hbegg', 100, 'avocado', 50), ('turkey', 0, 'x', 0)]:
        if fill == 'turkey': continue
        add('lunch', 'instant' if fill in ('deli', 'tuna', 'hbegg', 'ham') else 'little', f"{nm(fill).capitalize()} and {nm(extra)} sandwich on {nm(bread)}", 6,
            [f"Layer the {nm(fill)}, {nm(extra)}, tomato and lettuce on the {nm(bread)}.", "Add a little mustard and close it up."],
            [(bread, bgm), (fill, fg), (extra, eg), ('tomato', 50), ('romaine', 20), ('mustard', 5)])
for sauce, sg, pasta in [('marinara', 130, 'pasta'), ('marinara', 130, 'wwpasta')]:
    for p, pg in [('chicken', 100), ('turkey', 0), ('shrimp', 100), ('beef', 0), ('chickpea', 110), ('tofu', 110)]:
        if pg == 0: continue
        add('lunch', 'lots', f"{nm(p).capitalize()} {nm(pasta)} with marinara", 25,
            [f"Boil the {nm(pasta)} until tender, then drain.", f"Heat the oil, add the {nm(p)} and the spinach and cook 4 minutes.", "Stir in the marinara and warm through.", "Toss with the pasta and finish with parmesan."],
            [(pasta, 200), (p, pg), ('spinach', 40), (sauce, sg), ('parm', 10), ('oil', 5)])
for fruit, f2 in [('apple', 'cheddar'), ('pear', 'swiss'), ('grapes', 'provolone'), ('orange', 'mozz')]:
    add('lunch', 'instant', f"Snack plate: {nm(fruit)}, {nm(f2)}, turkey and crackers", 5,
        ["Slice the fruit and cheese.", "Arrange on a plate with the turkey, crackers and hummus."], [(fruit, 150), (f2, 40), ('deli', 70), ('cracker', 30), ('hummus', 40)])
for p, pg, side, sg in [('chicken', 130, 'potato', 180), ('thigh', 130, 'sweetpot', 180), ('salmon', 120, 'potato', 160), ('sirloin', 110, 'sweetpot', 160)]:
    add('lunch', 'lots', f"{nm(p).capitalize()} with roasted {nm(side)} and green beans", 35,
        ["Heat the oven to 425°F (220°C).", f"Cut the {nm(side)} into chunks, toss with half the oil and roast 15 minutes.", f"Add the {nm(p)} and green beans with the rest of the oil and roast 15–20 minutes until cooked through.", "Plate and season."],
        [(p, pg), (side, sg), ('greenbean', 100), ('oil', 10)])

# ------------------------------------------------------------------------------------------------ DINNER (fills almost the rest)
mains = [('chicken', 170), ('thigh', 170), ('salmon', 170), ('cod', 190), ('tilapia', 180), ('sirloin', 150), ('flank', 150), ('pork', 160), ('shrimp', 170), ('tofu', 200), ('turkey', 160), ('beef', 150)]
vegs = [('broccoli', 150), ('asparagus', 140), ('greenbean', 140), ('cauli', 150), ('zucchini', 150), ('carrot', 120)]
starch_d = [('potato', 220), ('sweetpot', 220), ('rice', 200), ('brice', 200), ('quinoa', 190), ('couscous', 190)]
roast_mains = [m for m in mains if m[0] not in ('turkey', 'beef', 'tofu', 'shrimp')]
for (m, mg), (v, vg), (s, sg) in itertools.islice(itertools.product(roast_mains, vegs[:4], starch_d[:3]), 0, 36, 1):
    add('dinner', 'lots', f"Roasted {nm(m)} with {nm(v)} and {nm(s)}", 40,
        ["Heat the oven to 425°F (220°C).", f"Toss the {nm(v)} with half the oil and roast 10 minutes." if s in ('potato', 'sweetpot') else f"Start the {nm(s)}.", f"Season the {nm(m)}; add it to the pan with the {nm(v)} and roast until cooked through, 15–20 minutes.", "Rest 3 minutes and serve together."],
        [(m, mg), (v, vg), (s, sg), ('oil', 12)])
for m, mg in [('chicken', 160), ('thigh', 160), ('shrimp', 160), ('tofu', 200), ('sirloin', 140), ('flank', 140), ('pork', 150), ('turkey', 150)]:
    for base, bg in [('rice', 200), ('brice', 200), ('noodle', 170)]:
        add('dinner', 'lots', f"{nm(m).capitalize()} stir-fry with {nm(base)}", 30,
            [f"Start the {nm(base)}.", f"Slice the {nm(m)} thinly; chop the broccoli, pepper and carrot.", "Heat the oil in a wok until very hot and cook the protein until browned, 4–5 minutes. Set it aside.", "Stir-fry the vegetables 4 minutes, return the protein, add the teriyaki and soy and toss 1 minute.", f"Serve over the {nm(base)}."],
            [(m, mg), (base, bg), ('broccoli', 100), ('redpep', 60), ('carrot', 50), ('teriyaki', 25), ('soy', 8), ('oil', 8)])
for m, mg in [('chicken', 150), ('turkey', 150), ('shrimp', 150), ('beef', 140), ('tofu', 180), ('chickpea', 150), ('lentil', 160)]:
    for pasta in ['pasta', 'wwpasta']:
        add('dinner', 'lots', f"{nm(m).capitalize()} {nm(pasta)} with vegetables", 30,
            [f"Boil the {nm(pasta)} until tender and drain.", "Heat the oil in a large pan and brown the protein with the onion." if m not in ('chickpea', 'lentil') else "Heat the oil and soften the onion, then add the chickpeas or lentils.", "Add the zucchini and tomatoes and cook until soft.", "Stir in the marinara, toss with the pasta and top with parmesan."],
            [(pasta, 220), (m, mg), ('zucchini', 100), ('onion', 40), ('marinara', 150), ('parm', 12), ('oil', 8)])
for m, mg in [('chicken', 130), ('thigh', 130), ('sirloin', 120), ('flank', 120), ('pork', 125), ('shrimp', 130), ('tofu', 150), ('turkey', 120), ('black', 150), ('beef', 120)]:
    for shell, sh in [('cornt', 90), ('tortilla', 90)]:
        add('dinner', 'little', f"{nm(m).capitalize()} tacos on {nm(shell)}", 20,
            [f"Cook the {nm(m)} in a hot pan with a pinch of chili and cumin until done.", f"Warm the {nm(shell)}.", "Fill with the protein, cabbage, tomato, avocado and salsa."],
            [(shell, sh), (m, mg), ('cabbage', 40), ('tomato', 50), ('avocado', 50), ('salsa', 40), ('cheddar', 20), ('rice', 120)])
for m, mg in [('chicken', 160), ('beef', 150), ('turkey', 150), ('tofu', 200), ('pinto', 180), ('black', 180), ('shrimp', 160), ('flank', 140)]:
    for grain, gg in [('rice', 200), ('brice', 200)]:
        add('dinner', 'little', f"{nm(m).capitalize()} burrito bowl with {nm(grain)}", 20,
            ["Cook the rice.", f"Season and cook the {nm(m)} in a pan until done." if m not in ('pinto', 'black') else f"Warm the {nm(m)} with cumin and salt.", "Warm the corn and beans.", "Build the bowl: rice, protein, corn, beans, lettuce, salsa and cheese."],
            [(grain, gg), (m, mg), ('corn', 60), ('black' if m != 'black' else 'pinto', 80), ('romaine', 30), ('salsa', 50), ('cheddar', 25), ('avocado', 40)])
for name, parts in [
    ('Chicken curry with rice', [('chicken', 150), ('coconut', 90), ('cantom', 120), ('onion', 60), ('spinach', 50), ('rice', 200), ('oil', 6)]),
    ('Chickpea curry with rice', [('chickpea', 180), ('coconut', 90), ('cantom', 140), ('onion', 60), ('spinach', 60), ('rice', 200), ('oil', 6)]),
    ('Lentil curry with brown rice', [('lentil', 200), ('coconut', 80), ('cantom', 140), ('onion', 60), ('carrot', 60), ('brice', 200)]),
    ('Shrimp curry with rice', [('shrimp', 160), ('coconut', 90), ('cantom', 120), ('onion', 50), ('greenpep', 60), ('rice', 200)]),
    ('Beef and vegetable stew', [('beef', 150), ('potato', 180), ('carrot', 80), ('celery', 40), ('onion', 60), ('cantom', 150)]),
    ('Turkey and bean chili', [('turkey', 150), ('kidney', 140), ('pinto', 100), ('cantom', 220), ('onion', 60), ('greenpep', 60)]),
    ('Pork and apple skillet with potatoes', [('pork', 160), ('apple', 100), ('potato', 200), ('onion', 50), ('oil', 8)]),
    ('Tofu and vegetable curry', [('tofu', 200), ('coconut', 90), ('cauli', 100), ('peas', 60), ('rice', 200)]),
    ('Chicken cacciatore', [('chicken', 160), ('cantom', 200), ('mushroom', 80), ('greenpep', 60), ('onion', 50), ('pasta', 180)]),
    ('Sausage-free jambalaya', [('chicken', 120), ('shrimp', 100), ('rice', 180), ('cantom', 150), ('greenpep', 60), ('celery', 40), ('onion', 50)])]:
    add('dinner', 'lots', name, 45,
        ["Chop the vegetables and cut the protein into bite-size pieces.", "Warm the oil in a large pot over medium heat and soften the onion, 4 minutes.", "Add the protein and cook until browned, 5 minutes.", "Add the remaining ingredients with a splash of water, bring to a simmer and cook, covered, 20–25 minutes.", "Serve hot."], parts)
for m, mg, side, sg in [('beef', 140, 'potato', 180), ('turkey', 140, 'sweetpot', 180), ('chicken', 140, 'potato', 160), ('beef', 140, 'sweetpot', 180), ('turkey', 140, 'potato', 180), ('chicken', 140, 'sweetpot', 180)]:
    add('dinner', 'lots', f"{nm(m).capitalize()} burgers with {nm(side)} wedges", 35,
        ["Heat the oven to 425°F (220°C) and roast the potato wedges tossed in half the oil for 25 minutes.", f"Form the {nm(m)} into two patties and season.", "Cook the patties in a hot pan, 4–5 minutes per side.", "Serve on the buns with tomato, lettuce and mustard, with the wedges."],
        [(m, mg), (side, sg), ('bun', 55), ('tomato', 50), ('romaine', 20), ('mustard', 5), ('oil', 10)])
for m, mg in [('salmon', 170), ('cod', 190), ('tilapia', 180), ('shrimp', 170), ('chicken', 160), ('tofu', 200)]:
    add('dinner', 'lots', f"Sheet-pan {nm(m)} with vegetables and quinoa", 35,
        ["Heat the oven to 400°F (200°C).", "Toss the broccoli, zucchini and pepper with half the oil on a sheet pan.", f"Add the {nm(m)}, season, and roast 15–18 minutes.", "Serve over the quinoa."],
        [(m, mg), ('quinoa', 190), ('broccoli', 100), ('zucchini', 80), ('redpep', 60), ('oil', 10)])
for m, mg in [('chicken', 150), ('thigh', 150), ('turkey', 150), ('beef', 140), ('tofu', 180), ('shrimp', 150)]:
    add('dinner', 'lots', f"{nm(m).capitalize()} and vegetable skillet", 25,
        ["Heat the oil in a large skillet over medium-high heat.", f"Cook the {nm(m)} until browned, 5–6 minutes.", "Add the vegetables and cook 6–8 minutes until tender.", "Stir in the marinara and cheese, cover for 2 minutes, and serve."],
        [(m, mg), ('zucchini', 100), ('mushroom', 80), ('onion', 50), ('redpep', 60), ('marinara', 90), ('mozz', 30), ('oil', 8), ('potato', 150)])

# ------------------------------------------------------------------------------------------------ SNACKS
fruit_s = ['apple', 'banana', 'pear', 'orange', 'grapes', 'strawberry', 'blueberry', 'mango', 'kiwi', 'pineapple']
for f in fruit_s:
    for lead, lg in [('pb', 16), ('almond', 15), ('cheddar', 25), ('walnut', 14)]:
        add('snacks', 'instant', f"{nm(f).capitalize()} with {nm(lead)}", 2, [f"Slice the {nm(f)} and eat with the {nm(lead)}."], [(f, 120), (lead, lg)])
for veg in ['carrot', 'cuke', 'celery', 'redpep', 'cauli', 'zucchini']:
    for dip, dg in [('hummus', 50), ('ranch', 25)]:
        add('snacks', 'instant', f"{nm(veg).capitalize()} sticks with {nm(dip)}", 3, [f"Cut the {nm(veg)} into sticks and dip."], [(veg, 120), (dip, dg)])
for cr, crg in [('cracker', 30), ('ricecake', 18), ('chips', 28)]:
    for top, tg in [('cheddar', 28), ('hummus', 45), ('tuna', 60), ('cottage', 80), ('mozz', 28), ('swiss', 28), ('cream', 30), ('salsa', 60)]:
        add('snacks', 'instant', f"{nm(cr).capitalize()} with {nm(top)}", 2, [f"Top or serve the {nm(cr)} with the {nm(top)}."], [(cr, crg), (top, tg)])
for y, yg, ex, eg in [('greek', 170, 'blueberry', 70), ('greek', 170, 'strawberry', 80), ('greekv', 170, 'raspberry', 60), ('greek', 170, 'honey', 10), ('greek', 170, 'chia', 10), ('cottage', 150, 'pineapple', 80), ('cottage', 150, 'strawberry', 80), ('ricotta', 100, 'honey', 8), ('greekv', 170, 'walnut', 12), ('greek', 170, 'banana', 70)]:
    add('snacks', 'instant', f"{nm(y).capitalize()} with {nm(ex)}", 2, [f"Spoon the {nm(y)} into a bowl and add the {nm(ex)}."], [(y, yg), (ex, eg)])
for n, parts in [('Hard-boiled eggs and pistachios', [('hbegg', 100), ('pistachio', 20)]), ('Hard-boiled egg and apple', [('hbegg', 50), ('apple', 130)]),
                 ('Edamame', [('edamame', 120)]), ('Edamame and almonds', [('edamame', 100), ('almond', 14)]), ('Beef jerky and an orange', [('jerky', 28), ('orange', 130)]),
                 ('Jerky and almonds', [('jerky', 28), ('almond', 18)]), ('Air-popped popcorn', [('popcorn', 24)]), ('Popcorn and parmesan', [('popcorn', 24), ('parm', 8)]),
                 ('Dates and almonds', [('date', 48), ('almond', 14)]), ('Dates and almond butter', [('date', 48), ('ab', 16)]), ('Dark chocolate and almonds', [('choc', 20), ('almond', 14)]),
                 ('Dark chocolate and raspberries', [('choc', 20), ('raspberry', 100)]), ('Trail mix', [('almond', 12), ('cashew', 12), ('raisin', 15), ('choc', 10)]),
                 ('Pumpkin seeds and raisins', [('pumpkin', 20), ('raisin', 20)]), ('Sunflower seeds and apple', [('sunflower', 20), ('apple', 120)]),
                 ('Cottage cheese and cucumber', [('cottage', 120), ('cuke', 80)]), ('Turkey roll-ups', [('deli', 60), ('provolone', 20), ('cuke', 40)]),
                 ('Ham and cheese roll-ups', [('ham', 50), ('swiss', 25), ('mustard', 4)]), ('Guacamole and carrots', [('avocado', 60), ('salsa', 30), ('carrot', 100)]),
                 ('Avocado on rice cake', [('avocado', 60), ('ricecake', 18)]), ('Banana with peanut butter and chia', [('banana', 100), ('pb', 14), ('chia', 6)]),
                 ('Peanut butter celery', [('celery', 100), ('pb', 16), ('raisin', 10)]), ('Smoothie: banana and milk', [('banana', 100), ('milk', 200)]),
                 ('Smoothie: berries and yogurt', [('strawberry', 100), ('greek', 120), ('milk', 100)]), ('Cheese stick and grapes', [('mozz', 28), ('grapes', 100)]),
                 ('Tuna on cucumber', [('tuna', 70), ('cuke', 80), ('mayo', 6)]), ('Almond butter toast, half', [('bread', 30), ('ab', 14)]),
                 ('Bagel thin with cream cheese', [('bagel', 45), ('cream', 20)]), ('Fruit salad', [('melon', 100), ('pineapple', 80), ('strawberry', 70), ('grapes', 60)]),
                 ('Fruit and cottage cheese', [('cottage', 100), ('melon', 100)]), ('Roasted chickpeas, no oil', [('chickpea', 100)]), ('Hummus and pita', [('hummus', 50), ('pita', 30)]),
                 ('Chia pudding', [('chia', 20), ('milk', 150), ('maple', 8)]), ('Oat bites', [('oats', 30), ('pb', 14), ('honey', 8)])]:
    add('snacks', 'little' if any(w in n for w in ('Smoothie', 'pudding', 'bites', 'Roasted')) else 'instant', n, 5 if any(w in n for w in ('Smoothie', 'pudding', 'bites', 'Roasted')) else 3, ["Put it together and enjoy."] if 'roll-ups' not in n.lower() else ["Lay out the slices, add the cheese, roll up tightly."], parts)

# snacks that take real cooking, and no-cook dinners, so every mode has something for every meal
for n, parts, steps in [
 ('Baked sweet potato fries', [('sweetpot', 200), ('oil', 6), ('greek', 60)], ["Heat the oven to 425°F (220°C).", "Cut the sweet potato into sticks and toss with the oil.", "Roast 25–30 minutes, turning once, until crisp at the edges.", "Serve with the yogurt as a dip."]),
 ('Roasted chickpeas', [('chickpea', 130), ('oil', 5), ('parm', 6)], ["Heat the oven to 400°F (200°C).", "Drain, dry and toss the chickpeas with the oil.", "Roast 25–30 minutes, shaking the pan halfway, until crunchy.", "Toss with the parmesan."]),
 ('Baked apple with walnuts', [('apple', 180), ('walnut', 14), ('maple', 8), ('raisin', 10)], ["Heat the oven to 375°F (190°C).", "Core the apple and fill with the walnuts, raisins and maple syrup.", "Bake 30 minutes until soft."]),
 ('Egg muffins', [('egg', 100), ('spinach', 30), ('redpep', 30), ('cheddar', 15)], ["Heat the oven to 375°F (190°C).", "Whisk the eggs and stir in the chopped vegetables and cheese.", "Pour into a greased muffin tin and bake 18–20 minutes."]),
 ('Crispy kale chips', [('kale', 80), ('oil', 5), ('parm', 6)], ["Heat the oven to 300°F (150°C).", "Tear the kale, toss with the oil and spread on a tray.", "Bake 15–20 minutes until crisp, then sprinkle with the parmesan."]),
 ('Banana oat cookies', [('banana', 120), ('oats', 40), ('pb', 14), ('choc', 10)], ["Heat the oven to 350°F (175°C).", "Mash the banana and mix in the oats, peanut butter and chocolate.", "Scoop onto a tray and bake 12–15 minutes."]),
 ('Stovetop popcorn with parmesan', [('popcorn', 28), ('oil', 5), ('parm', 8)], ["Warm the oil in a lidded pot, add kernels and cover.", "Shake over medium heat until the popping slows.", "Toss with the parmesan."]),
 ('Roasted edamame', [('edamame', 150), ('oil', 4)], ["Heat the oven to 400°F (200°C).", "Toss the edamame with the oil and salt.", "Roast 15–20 minutes until lightly browned."]),
]:
    add('snacks', 'lots', n, 30, steps, parts)
for p, pg in [('chicken', 150), ('tuna', 140), ('shrimp', 150), ('deli', 120), ('hbegg', 150), ('salmon', 150), ('chickpea', 170), ('ham', 100)]:
    for base, bg in [('quinoa', 180), ('couscous', 180)]:
        add('dinner', 'instant', f"No-cook {nm(p)} and {nm(base)} bowl", 8,
            [f"Use {nm(base)} and {nm(p)} that are already cooked (leftovers or packaged).", "Chop the cucumber, tomato and pepper.", "Toss everything in a bowl with the oil, feta and olives."],
            [(p, pg), (base, bg), ('cuke', 80), ('tomato', 90), ('redpep', 50), ('feta', 30), ('olive', 20), ('oil', 10)])

# ------------------------------------------------------------------------------------------------
def main():
    db = sqlite3.connect('App/Resources/foods.sqlite') if len(sys.argv) < 2 else sqlite3.connect(sys.argv[1])
    missing = set(); kc = {}
    for r in R:
        total = 0.0
        for i in r['ingredients']:
            row = db.execute("select name,kcal from food where kind in (0,1,2) and lower(name) like ? order by prior desc limit 1", (i['prefix'].lower() + '%',)).fetchone()
            if not row: missing.add(i['prefix'])
            else: total += row[1] * i['grams'] / 100
        r['_kcal'] = round(total)
    if missing:
        print('MISSING ingredients:', sorted(missing)); sys.exit(1)
    titles = collections.Counter((r['meal'], r['title']) for r in R)
    dup = [t for t, c in titles.items() if c > 1]
    if dup: print('DUPLICATE titles:', dup); sys.exit(1)
    by = collections.defaultdict(list)
    for r in R: by[r['meal']].append(r)
    for meal, rs in by.items():
        ks = sorted(r['_kcal'] for r in rs)
        modes = collections.Counter(r['mode'] for r in rs)
        print(f"{meal}: {len(rs)} recipes, kcal {ks[0]}–{ks[-1]} (median {ks[len(ks)//2]}), modes {dict(modes)}")
    for r in R: r.pop('_kcal')
    out = {"note": "Meal ideas for the generator, built by tools/recipes/build_recipes.py. Every ingredient names the exact database entry it should resolve to (a prefix of the USDA food name); the numbers come from that entry, never from here. Grams are for one regular serving and are scaled to fit what's left of the day.", "recipes": R}
    json.dump(out, open('data/meal-recipes.json', 'w'), indent=1, ensure_ascii=False)
    print('wrote', len(R), 'recipes')
main()
