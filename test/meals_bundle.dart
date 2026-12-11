import 'dart:io';

import 'package:flutter/services.dart';

/// Where [MealsBundle] serves the meal files from (the unpublished `meals/`
/// package's assets, read from disk).
const String testMeals = 'test-meals';

/// The test asset bundle plus the meals in `meals/assets/meals`, so the tests
/// can load the text with its meals as the apps do.
class MealsBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    if (!key.startsWith('$testMeals/')) return rootBundle.load(key);
    final bytes = await File(
      'meals/assets/meals/${key.substring(testMeals.length + 1)}',
    ).readAsBytes();
    return ByteData.sublistView(Uint8List.fromList(bytes));
  }
}
