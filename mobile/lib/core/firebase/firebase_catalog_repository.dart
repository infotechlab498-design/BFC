import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import 'catalog_codec.dart';
import 'firebase_bootstrap.dart';

class FirebaseCatalogRepository {
  FirebaseCatalogRepository({this._firestore});

  final FirebaseFirestore? _firestore;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  DocumentReference<Map<String, dynamic>> get _catalogDoc =>
      _db.collection('public_catalog').doc('current');

  Future<bool> _ensureReady() async {
    if (FirebaseBootstrap.isReady) return true;
    return FirebaseBootstrap.start();
  }

  Future<Map<String, dynamic>?> fetchCatalogDocument() async {
    if (!await _ensureReady()) return null;
    try {
      final snap = await _catalogDoc.get(
        const GetOptions(source: Source.serverAndCache),
      );
      final data = snap.data();
      if (data != null && data.isNotEmpty) return data;
    } catch (error) {
      debugPrint('Firebase catalog server read failed: $error');
    }
    try {
      final cached = await _catalogDoc.get(
        const GetOptions(source: Source.cache),
      );
      final data = cached.data();
      if (data == null || data.isEmpty) return null;
      return data;
    } catch (error) {
      debugPrint('Firebase catalog cache read failed: $error');
      return null;
    }
  }

  Future<FastCatalog?> fetchCatalog() async {
    try {
      final data = await fetchCatalogDocument();
      if (data == null) return null;
      final catalog = CatalogCodec.decode(data);
      return catalog.isEmpty ? null : catalog;
    } catch (error) {
      debugPrint('Firebase catalog decode failed: $error');
      return null;
    }
  }

  Stream<FastCatalog> watchCatalog() {
    late final StreamController<FastCatalog> controller;
    StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? sub;

    Future<void> start() async {
      if (!await _ensureReady()) {
        await controller.close();
        return;
      }
      sub = _catalogDoc.snapshots().listen(
        (snap) {
          try {
            final data = snap.data();
            if (data == null || data.isEmpty) return;
            final catalog = CatalogCodec.decode(data);
            if (!catalog.isEmpty && !controller.isClosed) {
              controller.add(catalog);
            }
          } catch (error) {
            debugPrint('Firebase catalog watch decode failed: $error');
          }
        },
        onError: (Object error) {
          debugPrint('Firebase catalog watch failed: $error');
        },
      );
    }

    controller = StreamController<FastCatalog>(
      onListen: () {
        unawaited(start());
      },
      onCancel: () async {
        await sub?.cancel();
      },
    );
    return controller.stream;
  }

  Future<Map<String, dynamic>?> fetchHealth() async {
    if (!await _ensureReady()) return null;
    try {
      final snap = await _db.collection('public_health').doc('status').get();
      return snap.data();
    } catch (error) {
      debugPrint('Firebase health read failed: $error');
      return null;
    }
  }
}
