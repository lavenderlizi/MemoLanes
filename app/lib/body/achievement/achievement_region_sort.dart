double regionUnlockFraction(double visited, double total) =>
    total > 0 ? (visited / total).clamp(0.0, 1.0).toDouble() : 0;

enum AchievementRegionSort {
  area,
  coverage;

  int compare({
    required double aVisited,
    required double aTotal,
    required String aSortKey,
    required double bVisited,
    required double bTotal,
    required String bSortKey,
  }) {
    final order = switch (this) {
      area => bVisited.compareTo(aVisited),
      coverage => regionUnlockFraction(
        bVisited,
        bTotal,
      ).compareTo(regionUnlockFraction(aVisited, aTotal)),
    };
    return order != 0 ? order : aSortKey.compareTo(bSortKey);
  }
}
