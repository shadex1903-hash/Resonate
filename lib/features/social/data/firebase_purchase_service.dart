import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import 'package:resonate/core/providers/firebase_providers.dart';
import 'package:resonate/features/social/data/firebase_social_repository.dart';

final firebasePurchaseServiceProvider = Provider<FirebasePurchaseService>((ref) {
  final service = FirebasePurchaseService(
    billing: InAppPurchase.instance,
    auth: ref.watch(firebaseAuthProvider),
    social: ref.watch(firebaseSocialRepositoryProvider),
  );
  ref.onDispose(service.dispose);
  service.initialize();
  return service;
});

class PurchaseOutcome {
  const PurchaseOutcome({
    required this.productId,
    required this.success,
    this.message,
    this.walletResult,
  });

  final String productId;
  final bool success;
  final String? message;
  final Map<String, dynamic>? walletResult;
}

/// Google Play purchase bridge. The Play token is never trusted locally:
/// every purchase is verified and credited by Firebase callable Functions.
class FirebasePurchaseService {
  FirebasePurchaseService({
    required InAppPurchase billing,
    required FirebaseAuth auth,
    required FirebaseSocialRepository social,
  }) : _billing = billing, _auth = auth, _social = social;

  final InAppPurchase _billing;
  final FirebaseAuth _auth;
  final FirebaseSocialRepository _social;
  final StreamController<PurchaseOutcome> _outcomes =
      StreamController<PurchaseOutcome>.broadcast();
  StreamSubscription<List<PurchaseDetails>>? _purchaseSubscription;
  bool _initialized = false;

  static const plusProducts = {
    'alpha_plus_monthly',
    'alpha_plus_yearly',
  };
  static const currencyProducts = {
    'alpha_gold_100',
    'alpha_gold_500',
    'alpha_gold_1200',
    'alpha_crystal_50',
    'alpha_crystal_250',
  };
  static const allProductIds = {...plusProducts, ...currencyProducts};

  Stream<PurchaseOutcome> get outcomes => _outcomes.stream;

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    _purchaseSubscription = _billing.purchaseStream.listen(
      _handlePurchases,
      onError: (Object error, StackTrace stack) {
        _outcomes.add(PurchaseOutcome(
          productId: '',
          success: false,
          message: error.toString(),
        ));
      },
    );
  }

  Future<ProductDetailsResponse> loadProducts() async {
    if (!await _billing.isAvailable()) {
      throw StateError('Google Play faturalandırması şu anda kullanılamıyor.');
    }
    final response = await _billing.queryProductDetails(allProductIds);
    if (response.error != null) {
      throw StateError(response.error!.message);
    }
    return response;
  }

  Future<bool> buy(String productId, ProductDetails product) async {
    if (!allProductIds.contains(productId) || product.id != productId) {
      throw ArgumentError.value(productId, 'productId');
    }
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw StateError('Firebase oturumu bulunamadı.');
    final accountId = sha256.convert(utf8.encode(uid)).toString();
    final param = PurchaseParam(
      productDetails: product,
      applicationUserName: accountId,
    );
    if (plusProducts.contains(productId)) {
      return _billing.buyNonConsumable(purchaseParam: param);
    }
    return _billing.buyConsumable(purchaseParam: param, autoConsume: false);
  }

  Future<void> restore() => _billing.restorePurchases();

  Future<void> _handlePurchases(List<PurchaseDetails> purchases) async {
    for (final purchase in purchases) {
      if (purchase.status == PurchaseStatus.pending) continue;
      if (purchase.status == PurchaseStatus.error ||
          purchase.status == PurchaseStatus.canceled) {
        _outcomes.add(PurchaseOutcome(
          productId: purchase.productID,
          success: false,
          message: purchase.error?.message ?? 'Satın alma tamamlanmadı.',
        ));
        if (purchase.pendingCompletePurchase) {
          await _billing.completePurchase(purchase);
        }
        continue;
      }
      if (purchase.status != PurchaseStatus.purchased &&
          purchase.status != PurchaseStatus.restored) {
        continue;
      }

      var serverVerified = false;
      try {
        final token = purchase.verificationData.serverVerificationData;
        if (token.isEmpty) throw StateError('Google Play satın alma doğrulama anahtarı boş.');
        Map<String, dynamic>? result;
        if (plusProducts.contains(purchase.productID)) {
          result = await _social.verifyPlusPurchase(
            productId: purchase.productID,
            purchaseToken: token,
          );
        } else if (currencyProducts.contains(purchase.productID)) {
          result = await _social.purchaseCurrencyPack(
            productId: purchase.productID,
            purchaseToken: token,
          );
        } else {
          throw StateError('Tanınmayan satın alma ürünü: ' + purchase.productID);
        }
        serverVerified = true;
        _outcomes.add(PurchaseOutcome(
          productId: purchase.productID,
          success: true,
          walletResult: result,
        ));
      } catch (error) {
        _outcomes.add(PurchaseOutcome(
          productId: purchase.productID,
          success: false,
          message: error.toString(),
        ));
      }

      // Never acknowledge a successful Play transaction until the server has
      // verified and credited it. Keeping it pending allows retry/restore after
      // a temporary network or backend failure; server receipt IDs are idempotent.
      if (serverVerified && purchase.pendingCompletePurchase) {
        try {
          await _billing.completePurchase(purchase);
        } catch (error) {
          _outcomes.add(PurchaseOutcome(
            productId: purchase.productID,
            success: true,
            message: 'Ödeme doğrulandı; mağaza onayı tekrar denenecek: $error',
          ));
        }
      }
    }
  }

  Future<void> dispose() async {
    await _purchaseSubscription?.cancel();
    await _outcomes.close();
  }
}
