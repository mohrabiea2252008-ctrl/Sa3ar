///made by rabiea and jo ///
// Per-user cloud data in Supabase (tables in supabase/migrations). Every call is a
// no-op for guests or when Supabase is off; Row Level Security limits each user to
// their own rows.
import '../core/cloud.dart';

class Sa3arRepository {
  String? get _uid => cloudUser?.id;

  Future<void> watch(String id, String name, double price) async {
    final uid = _uid;
    if (uid == null) return;
    await cloud!.from('watchlist').upsert({
      'user_id': uid,
      'product_id': id,
      'name': name,
      'price': price,
    });
  }

  Future<void> unwatch(String id) async {
    final uid = _uid;
    if (uid == null) return;
    await cloud!
        .from('watchlist')
        .delete()
        .eq('user_id', uid)
        .eq('product_id', id);
  }

  /// Uploads the guest's local watchlist to the account, then returns every
  /// product id the account tracks (cloud + local). Empty for guests.
  Future<Set<String>> mergeWatchlist(
    Map<String, ({String name, double price})> local,
  ) async {
    final uid = _uid;
    if (uid == null) return {};
    final rows = await cloud!
        .from('watchlist')
        .select('product_id')
        .eq('user_id', uid);
    final remote = {for (final r in rows) r['product_id'] as String};
    final missing = [
      for (final e in local.entries)
        if (!remote.contains(e.key))
          {
            'user_id': uid,
            'product_id': e.key,
            'name': e.value.name,
            'price': e.value.price,
          },
    ];
    if (missing.isNotEmpty) await cloud!.from('watchlist').upsert(missing);
    return {...remote, ...local.keys};
  }

  /// One row per product whose best price changed.
  Future<void> saveHistory(Map<String, double> prices) async {
    final uid = _uid;
    if (uid == null || prices.isEmpty) return;
    final rows = [
      for (final e in prices.entries)
        {'user_id': uid, 'product_id': e.key, 'egp': e.value},
    ];
    for (var i = 0; i < rows.length; i += 500) {
      await cloud!.from('price_points').insert(rows.skip(i).take(500).toList());
    }
  }

  /// Scanner result, so the user's scan history follows the account.
  Future<void> saveScan({
    required String detected,
    String? productId,
    double? price,
  }) async {
    final uid = _uid;
    if (uid == null) return;
    await cloud!.from('scans').insert({
      'user_id': uid,
      'detected': detected,
      'product_id': productId,
      'price': price,
    });
  }

  Future<List<Map<String, dynamic>>> recentScans() async {
    final uid = _uid;
    if (uid == null) return const [];
    return await cloud!
        .from('scans')
        .select()
        .eq('user_id', uid)
        .order('created_at', ascending: false)
        .limit(20);
  }
}
