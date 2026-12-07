part of '../display.dart';

/// Changes draw order without reparenting attached display objects.
///
/// Events, hit testing and ordinary ancestry stay logical. If the original
/// and destination masks are the same active scope, the draw reuses it. An
/// unmasked destination may replay one borderless rectangular source mask.
/// Routes through active viewports stay in normal order. Update inherited
/// render state, including opacity, transforms, and masks, before draw
/// traversal, for example from [Stage.onRender]. If a prepared route becomes
/// stale after the logical draw was skipped, the object draws on the next frame.
final class RenderLayer extends DisplayObject {
  final _children = <DisplayObject>[];
  final _entries = HashMap<DisplayObject, _QueueEntry>.identity();
  static final _proxyFrames = HashMap<RenderState, RenderState>.identity();
  // Keep draws for the whole stage frame, even if a layer is removed.
  static final _frameDraws = HashMap<RenderState, Set<DisplayObject>>.identity();
  _QueueNode? _slot;
  Stage? _registeredStage;
  RenderState? _sourceState;
  RenderState? _drawState;

  /// If true, sort by [sortFunction] before drawing.
  bool sortableChildren;

  /// Defaults to comparing [DisplayObject.zIndex].
  Comparator<DisplayObject> sortFunction;

  RenderLayer({
    this.sortableChildren = false,
    Comparator<DisplayObject>? sortFunction,
  }) : sortFunction = sortFunction ?? _compareZIndex {
    onAddedToStage.listen((_) => _syncRegistration());
    onRemovedFromStage.listen((_) => _syncRegistration(leaving: true));
  }

  List<DisplayObject> get renderLayerChildren => UnmodifiableListView(_children);

  T attach<T extends DisplayObject>(T child) {
    if (identical(child._renderLayer, this)) return child;

    if (child is Stage || _reachesLayer(child)) {
      throw ArgumentError('A render layer cannot form a draw cycle.');
    }

    child._renderLayer?._detachChild(child);
    _children.add(child);
    child._renderLayer = this;
    _syncRegistration();
    _registeredStage?._invalidateRenderLayerPlan();
    _registeredStage?.invalidate();
    return child;
  }

  /// Test the combined logical and attachment graph, not just attachment edges.
  bool _reachesLayer(DisplayObject child) {
    final todo = <DisplayObject>[child];
    final seen = HashSet<DisplayObject>.identity();
    while (todo.isNotEmpty) {
      final current = todo.removeLast();
      if (identical(current, this)) return true;
      if (!seen.add(current)) continue;

      if (current is DisplayObjectParent) todo.addAll(current.children);
      if (current is RenderLayer) todo.addAll(current._children);
    }
    return false;
  }

  T detach<T extends DisplayObject>(T child) {
    _detachChild(child);
    return child;
  }

  void _detachChild(DisplayObject child) {
    if (!identical(child._renderLayer, this)) return;

    _entries.remove(child);
    _children.remove(child);
    child._renderLayer = null;
    _membershipRemoved();
  }

  void detachAll() {
    if (_children.isEmpty) return;

    for (final child in _children) {
      child._renderLayer = null;
    }

    _entries.clear();
    _children.clear();
    _membershipRemoved();
  }

  void sortRenderLayerChildren() {
    _sort();
    _registeredStage?.invalidate();
  }

  void _sort() {
    final indexed = _children.indexed.toList();
    indexed.sort((a, b) {
      final order = sortFunction(a.$2, b.$2);
      return order != 0 ? order : a.$1.compareTo(b.$1);
    });

    for (var i = 0; i < indexed.length; i++) {
      _children[i] = indexed[i].$2;
    }
  }

  static int _compareZIndex(DisplayObject a, DisplayObject b) =>
      a.zIndex.compareTo(b.zIndex);

  void _membershipRemoved() {
    _syncRegistration();
    _registeredStage?._invalidateRenderLayerPlan();
    _registeredStage?.invalidate();
  }

  void _syncRegistration({bool leaving = false}) {
    final next = leaving || _children.isEmpty ? null : stage;
    if (identical(_registeredStage, next)) return;

    _registeredStage?._unregisterRenderLayer(this);
    _registeredStage = next;
    next?._registerRenderLayer(this);

    if (next == null) _drawState = null;
  }

  void _clearPlan() {
    _slot = null;
    _entries.clear();
    _sourceState = null;
  }

  void _buildPlan(_RenderLayerPlan plan) {
    _clearPlan();
    _slot = plan.nodeFor(this);
    if (_slot == null) return;
    for (final object in _children) {
      final parent = object.parent;
      final node = parent == null ? null : plan.nodeFor(parent);
      if (node != null) _entries[object] = _QueueEntry(object, node);
    }
  }

  static RenderState _frameRoot(RenderState state) =>
      _proxyFrames[state] ?? state;

  static bool _wasDrawn(DisplayObject object, RenderState state) =>
      _frameDraws.isNotEmpty && (_frameDraws[_frameRoot(state)]?.contains(object) ?? false);

  static bool _handlesDraw(DisplayObject object, RenderState state) =>
      _wasDrawn(object, state) ||
      (object._renderLayer?._hasEntry(object, state) ?? false);

  bool _hasEntry(DisplayObject object, RenderState state) {
    if (_sourceState == null || !identical(_sourceState, _frameRoot(state))) return false;

    final entry = _entries[object];
    return entry != null && _canReplay(entry);
  }

  bool _canReplay(_QueueEntry entry) {
    if (!entry.ready) return false;

    if (alpha > 0 && _slot!.isCurrent && entry.parent.isCurrent) return true;

    // The logical traversal can still draw this member if it has not passed it.
    entry.ready = false;
    _registeredStage?.invalidate();
    return false;
  }

  void _prepareFrame(RenderState state, int frame) {
    final slot = _slot;
    if (slot == null ||
        mask != null ||
        alpha <= 0 ||
        !slot.refresh(state, frame)) {
      return;
    }
    // A slot under a moved logical ancestor could otherwise enter a different
    // mask/projection or re-enter its own drawing. Keep those routes logical.
    for (
      var ancestor = slot.parent;
      ancestor != null;
      ancestor = ancestor.parent
    ) {
      if (ancestor.object._renderLayer != null) return;
    }
    if (sortableChildren) _sort();
    final destination = slot.clip;
    _sourceState = state;
    for (final entry in _entries.values) {
      final object = entry.object;
      final node = entry.parent;
      entry.ready = false;
      entry.replay = null;
      if (!object.visible || object.off || !node.refresh(state, frame)) {
        continue;
      }
      final source = node.clip;
      if (identical(source, destination)) {
        entry.ready = true;
      } else if (destination == null &&
          source != null &&
          source.parent == null &&
          source.mask is _RectangleMask &&
          !source.mask.border) {
        entry.ready = true;
        entry.replay = source;
      }
    }
  }

  void _finishFrame() => _sourceState = null;

  @override
  void render(RenderState renderState) {
    final root = _sourceState;
    if (root == null || !identical(root, _frameRoot(renderState))) return;

    var draw = _drawState;
    final context = renderState.renderContext;
    if (draw == null || !identical(draw.renderContext, context)) {
      _drawState = draw = RenderState(context);
    }

    draw.currentTime = renderState.currentTime;
    draw.deltaTime = renderState.deltaTime;
    _proxyFrames[draw] = root;
    _QueueClip? active;
    try {
      // A custom renderer can detach itself or other members.
      for (final child in _children.toList(growable: false)) {
        if (!identical(child._renderLayer, this) ||
            !child.visible ||
            child.off ||
            _wasDrawn(child, root)) {
          continue;
        }

        final entry = _entries[child];
        if (entry == null || !_canReplay(entry)) continue;

        final clip = entry.replay;
        if (!identical(active, clip)) {
          if (active != null) {
            draw.reset(active.world);
            context.endRenderMask(draw, active.mask);
            active = null;
          }
          if (clip != null) {
            draw.reset(clip.world);
            context.beginRenderMask(draw, clip.mask);
            active = clip;
          }
        }
        final parent = entry.parent;
        draw.reset(parent.world, parent.alpha, parent.blend);
        (_frameDraws[root] ??= HashSet<DisplayObject>.identity()).add(child);
        draw.renderObject(child);
      }
    } finally {
      _proxyFrames.remove(draw);
      if (active != null) {
        draw.reset(active.world);
        context.endRenderMask(draw, active.mask);
      }
    }
  }
}

/// Retains the resolved route graph. Display-list/attachment edits replace it;
/// transform, opacity, mask, and visibility changes update live node state.
final class _RenderLayerPlan {
  final Stage stage;
  final _nodes = HashMap<DisplayObject, _QueueNode?>.identity();
  _RenderLayerPlan(this.stage);

  _QueueNode? nodeFor(DisplayObject object) {
    final cachedNode = _nodes[object];
    if (cachedNode != null || _nodes.containsKey(object)) return cachedNode;

    if (identical(object, stage)) {
      return _nodes[object] = _QueueNode(object, null);
    }

    final parent = object.parent;
    if (parent == null || parent is RenderObject3D) {
      _nodes[object] = null;
      return null;
    }

    final ancestor = nodeFor(parent);
    return _nodes[object] = ancestor == null
        ? null
        : _QueueNode(object, ancestor);
  }
}

final class _QueueNode {
  final DisplayObject object;
  final _QueueNode? parent;
  final world = Matrix.fromIdentity();
  final _local = Matrix.fromIdentity();
  final _localClip = _QueueClip();
  var _frame = -1;
  var _valid = false;
  num _localAlpha = 1;
  num alpha = 1;
  BlendMode blend = .NORMAL;
  _QueueClip? clip;

  _QueueNode(this.object, this.parent);

  bool get _canDescribeRenderState {
    final current = object;
    return current.visible &&
        !current.off &&
        current.cache == null &&
        current.filters.isEmpty &&
        (current is! ViewportContainer || !current.hasViewport);
  }

  bool get isCurrent {
    for (_QueueNode? node = this; node != null; node = node.parent) {
      if (!node._canDescribeRenderState || node.object.alpha != node._localAlpha) return false;
      final parent = node.parent;
      if (parent == null) continue; // The stage mask surrounds both routes.

      if (!identical(node.object.parent, parent.object) || !node._hasCurrentTransform) return false;

      final mask = node.object.mask;
      final clip = identical(node.clip, node._localClip) ? node._localClip : null;
      if (!identical(mask, clip?.mask) ||
          (mask != null && (mask.relativeToParent != clip!.relativeToParent || mask.border != clip.border))) {
        return false;
      }
    }
    return true;
  }

  bool get _hasCurrentTransform {
    final matrix = object.transformationMatrix;
    return _local.a == matrix.a &&
        _local.b == matrix.b &&
        _local.c == matrix.c &&
        _local.d == matrix.d &&
        _local.tx == matrix.tx &&
        _local.ty == matrix.ty;
  }

  bool refresh(RenderState state, int frame) {
    if (_frame == frame) return _valid;

    _frame = frame;
    final ancestor = parent;
    if (!_canDescribeRenderState ||
        (ancestor != null && object is RenderObject3D) ||
        (ancestor != null && !ancestor.refresh(state, frame))) {
      return _valid = false;
    }

    final base = ancestor?.world ?? state.globalMatrix;
    _local.copyFrom(object.transformationMatrix);
    world.copyFromAndConcat(_local, base);
    _localAlpha = object.alpha;
    alpha = _localAlpha * (ancestor?.alpha ?? state.globalAlpha);
    blend = object.blendMode ?? ancestor?.blend ?? state.globalBlendMode;
    clip = ancestor?.clip;
    final mask = object.mask;
    // The stage mask is already active for both the source and the layer.
    if (mask != null && ancestor != null) {
      _localClip
        ..mask = mask
        ..relativeToParent = mask.relativeToParent
        ..border = mask.border
        ..parent = clip
        ..world = mask.relativeToParent ? base : world;
      clip = _localClip;
    }
    return _valid = true;
  }
}

final class _QueueClip {
  late Mask mask;
  late bool relativeToParent;
  late bool border;
  late Matrix world;
  _QueueClip? parent;
}

final class _QueueEntry {
  final DisplayObject object;
  final _QueueNode parent;
  var ready = false;
  _QueueClip? replay;
  _QueueEntry(this.object, this.parent);
}
