#!/usr/bin/env python3
"""Writes the tiny grocery database the app's Swift tests open (Packages/NutritionCore/Tests/NutritionCoreTests/Golden/grocery-fixture.sqlite),
from the same made-up products the Python tests use. Rerun after changing the file format."""
import os, shutil, sys, tempfile
here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)
from tests.test_fooddb import build
dest = os.path.join(here, "..", "..", "Packages", "NutritionCore", "Tests", "NutritionCoreTests", "Golden", "grocery-fixture.sqlite")
shutil.copy(build(tempfile.mkdtemp()), dest)
print("wrote", os.path.normpath(dest), os.path.getsize(dest), "bytes")
