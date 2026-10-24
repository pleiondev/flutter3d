/// Models read once and shared by every widget that shows them.
library;

import 'package:flutter3d/flutter3d.dart';

/// The models a [GraphicsDevice] holds, each read and uploaded once and
/// handed to everyone who asks for it by its source path: what a page of
/// product cards showing one chair needs, so twelve cards are one decoded
/// chair rather than twelve.
///
/// **Reference-counted over [ResourceCache]**, through its public API and
/// with its rules: [acquire] or [request] hands back a [ResourceHandle] the
/// caller releases when it stops showing the model; a model nobody holds
/// stays loaded until the [budget] needs its room or [evictUnused] drops
/// it, so a card scrolled away and back does not read its file again. An
/// asset leaving the cache is disposed. Two asks for one source while it
/// loads share the one load.
///
/// **One device's.** Every asset is uploaded on [device]; a model shown on
/// another device is another cache's. `Flutter3dScope` keeps one over the
/// device its views share (`Flutter3dScopeData.assets`).
///
/// **Instances are the caller's.** `ModelAsset.instantiate` puts nodes that
/// share the asset's meshes and textures into a scene; they go with the
/// scene or the caller, and the asset outlives them while it is held.
final class ModelAssetCache {
  /// A cache of models on [device], read as `loadModelAsset` reads a path
  /// with [decoders] and [lightingModels], or by [load] when given; charged
  /// to [budget] by [sizeOf], with at most [maxConcurrentLoads] reads at a
  /// time when it is given.
  ModelAssetCache({
    required this.device,
    ModelDecoders? decoders,
    LightingModels? lightingModels,
    Future<ModelAsset> Function(String source)? load,
    this.budget,
    int Function(ModelAsset asset)? sizeOf,
    int? maxConcurrentLoads,
  }) : _cache = ResourceCache<String, ModelAsset>(
         load:
             load ??
             (String source) async => ModelAsset.fromDocument(
               await loadModelAsset(
                 source,
                 decoders: decoders,
                 lightingModels: lightingModels,
               ),
               device: device,
               codecs: decoders?.textureCodecs,
             ),
         dispose: (ModelAsset asset) => asset.dispose(),
         budget: budget,
         sizeOf: sizeOf,
         categoryOf: (_) => MemoryCategory.meshes,
         maxConcurrentLoads: maxConcurrentLoads,
       );

  /// The device every asset here is uploaded on.
  final GraphicsDevice device;

  /// The account the assets are charged to, under `MemoryCategory.meshes`,
  /// or null for none; over it, the assets nobody holds go first.
  final MemoryBudget? budget;

  final ResourceCache<String, ModelAsset> _cache;

  bool _disposed = false;

  /// Asks for the model at [source] at [priority], reading it if no one has,
  /// and hands back the request: its handle to await, and the means to
  /// raise its priority or call it off while it waits.
  ResourceRequest<String, ModelAsset> request(
    String source, {
    ResourcePriority priority = ResourcePriority.normal,
  }) {
    _checkLive();
    return _cache.request(source, priority: priority);
  }

  /// Borrows the model at [source], reading it if no one has: a handle to
  /// release when it is no longer shown. A source that will not read throws
  /// here, and the next ask reads it again.
  Future<ResourceHandle<ModelAsset>> acquire(
    String source, {
    ResourcePriority priority = ResourcePriority.normal,
  }) => request(source, priority: priority).handle;

  /// How many handles and waiting requests hold [source].
  int referenceCount(String source) => _cache.referenceCount(source);

  /// Whether the model at [source] has been read and uploaded.
  bool isLoaded(String source) => _cache.isLoaded(source);

  /// Whether [source] is held, loaded, loading or waiting to.
  bool contains(String source) => _cache.contains(source);

  /// The sources held, loaded, loading or waiting to.
  Iterable<String> get sources => _cache.keys;

  /// Disposes every model nobody holds, and answers how many.
  int evictUnused() => _cache.evictUnused();

  /// Whether [dispose] has been called.
  bool get isDisposed => _disposed;

  /// Disposes every model nobody holds and refuses asks from now on. A
  /// model still held is its holder's to release; the device it is on going
  /// takes it with it.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _cache.evictUnused();
  }

  void _checkLive() {
    if (_disposed) {
      throw StateError('this ModelAssetCache was disposed with its scope');
    }
  }
}
