///made by rabiea and jo ///
import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';


class Sa3arRepository {
  FirebaseFirestore get _db => FirebaseFirestore.instance;

  String? get _uid =>
      Firebase.apps.isEmpty ? null : FirebaseAuth.instance.currentUser?.uid;

  CollectionReference<Map<String, dynamic>>? _col(String name) {
    final uid = _uid;
    return uid == null
        ? null
        : _db.collection('users').doc(uid).collection(name);
  }

  // Firestore document ids cannot contain '/'.
  static String _doc(String id) => id.replaceAll('/', '_');

  Future<void> watch(String id, String name, double price) async {
    await _col('watchlist')?.doc(_doc(id)).set({
      'id': id,
      'name': name,
      'price': price,
      'addedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> unwatch(String id) async {
    await _col('watchlist')?.doc(_doc(id)).delete();
  }

  /// Uploads the guest's local watchlist to the account, then returns every
  /// product id the account tracks (cloud + local). Empty for guests.
  Future<Set<String>> mergeWatchlist(
    Map<String, ({String name, double price})> local,
  ) async {
    final col = _col('watchlist');
    if (col == null) return {};
    final snap = await col.get();
    final remote = {
      for (final d in snap.docs) (d.data()['id'] as String?) ?? d.id,
    };
    final batch = _db.batch();
    var writes = 0;
    for (final e in local.entries) {
      if (remote.contains(e.key)) continue;
      batch.set(col.doc(_doc(e.key)), {
        'id': e.key,
        'name': e.value.name,
        'price': e.value.price,
        'addedAt': FieldValue.serverTimestamp(),
      });
      writes++;
    }
    if (writes > 0) await batch.commit();
    return {...remote, ...local.keys};
  }

  /// Appends one {egp, at} point per product to users/{uid}/price_history/{productId}.
  // shortcut: points array grows without a cap, switch to a subcollection if docs near 1 MB.
  Future<void> saveHistory(Map<String, double> prices) async {
    final col = _col('price_history');
    if (col == null || prices.isEmpty) return;
    final at = Timestamp.now();
    final entries = prices.entries.toList();
    for (var i = 0; i < entries.length; i += 400) {
      final batch = _db.batch(); // Firestore allows 500 writes per batch
      for (final e in entries.skip(i).take(400)) {
        batch.set(col.doc(_doc(e.key)), {
          'points': FieldValue.arrayUnion([
            {'egp': e.value, 'at': at},
          ]),
        }, SetOptions(merge: true));
      }
      await batch.commit();
    }
  }
}
