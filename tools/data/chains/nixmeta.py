"""Write meta/<key>.json for a chain sourced from its official Nutritionix menu. Usage:
nixmeta.py key "Chain" site_url nix_slug generated_at "extra note" """
import json, sys
key, chain, site, slug, gen, extra = sys.argv[1:7]
m = {"chain": chain, "country": "US", "retrieved": "2026-12-24",
 "sources": [{"url": site, "what": f"{chain}'s nutrition page, which links its interactive nutrition menu", "used_for": "finding the official menu"},
             {"url": f"https://restaurant.nutritionix.com/{slug}/landing", "what": f"{chain}'s interactive nutrition and allergen menu run by Nutritionix for the chain (its data file, generated {gen}): calories, fat, saturated fat, trans fat, cholesterol, sodium, carbohydrates, fiber, sugars and protein per item.", "used_for": "every row"}],
 "extraction_note": "Every active item in every category of the interactive menu was copied from its data file. Items listed in more than one category are kept once. Sizes and counts that are part of an item's name (like '10 oz', '6 Count' or 'To-Go Cup') are moved into the serving. Names and values are as published, typos included. " + extra,
 "ordering_model": {"type": "fixed_menu_with_sizes", "component_sections": [], "note": "Each dish is listed whole. Add-ons, sauces and dressings are separate rows marked as components."},
 "modifier_vocabulary": {"confirmed": [], "note": "No official receipt code glossary found."},
 "default_kind": "item"}
json.dump(m, open(f'meta/{key}.json', 'w'), indent=1, ensure_ascii=False)
