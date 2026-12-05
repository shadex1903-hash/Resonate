// GENERATED CODE - DO NOT MODIFY BY HAND

part of '../push_target_repository.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(pushTargetRepository)
final pushTargetRepositoryProvider = PushTargetRepositoryProvider._();

final class PushTargetRepositoryProvider
    extends
        $FunctionalProvider<
          PushTargetRepository,
          PushTargetRepository,
          PushTargetRepository
        >
    with $Provider<PushTargetRepository> {
  PushTargetRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'pushTargetRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$pushTargetRepositoryHash();

  @$internal
  @override
  $ProviderElement<PushTargetRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  PushTargetRepository create(Ref ref) {
    return pushTargetRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PushTargetRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PushTargetRepository>(value),
    );
  }
}

String _$pushTargetRepositoryHash() =>
    r'0c87b9558b722dffe7df9c18f3e513fb05da8e4e';
