#!/bin/sh
# Puts the newest app copy of the grocery database, built by the "food-database" GitHub Actions workflow, at
# App/Resources/grocery.sqlite (gitignored) so the next app build bundles it. Run xcodegen afterwards so the project picks it up.
#   tools/fooddb/get-app-db.sh [branch]
set -eu
cd "$(dirname "$0")/../.."
REPO=ag0nyy-ops/NutritionCoach
if [ $# -gt 0 ]; then BRANCH="--branch $1"; else BRANCH=""; fi
RUN=$(gh run list -R "$REPO" --workflow food-database.yml --status success $BRANCH --limit 1 --json databaseId -q '.[0].databaseId')
[ -n "$RUN" ] || { echo "no successful food-database run found" >&2; exit 1; }
TMP=$(mktemp -d)
gh run download "$RUN" -R "$REPO" -n grocery-app -D "$TMP"
mv "$TMP/grocery-app.sqlite" App/Resources/grocery.sqlite
rm -rf "$TMP"
ls -la App/Resources/grocery.sqlite
