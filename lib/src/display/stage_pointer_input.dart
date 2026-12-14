part of '../display.dart';

class _PointerPress {
  _PointerPress(this.lastEvent)
      : id = lastEvent.pointerId,
        start = _pointerClientPoint(lastEvent) {
    position = start;
  }

  // Measure movement in CSS pixels so stage scaling and render resolution don't change the threshold.
  static const _tapMovementTolerance = 8;

  final int id;
  final Point<num> start;
  late Point<num> position;
  html.PointerEvent lastEvent;
  var dragged = false;
  final _interruptions = <StreamSubscription<html.Event>>[];

  void dispose() {
    for (final sub in _interruptions) {
      unawaited(sub.cancel());
    }
    _interruptions.clear();
  }

  void update(html.PointerEvent event) {
    lastEvent = event;
    position = _pointerClientPoint(event);
    if (dragged) return;

    final dx = position.x - start.x;
    final dy = position.y - start.y;
    dragged = dx * dx + dy * dy > _tapMovementTolerance * _tapMovementTolerance;
  }
}

extension on Stage {
  void _listenToPointerEvents() {
    void listen(String type, void Function(html.PointerEvent) handler) {
      html.EventStreamProvider<html.PointerEvent>(type).forTarget(_canvas).listen(handler);
    }

    listen('pointerdown', _onPointerDown);
    listen('pointermove', _onPointerMove);
    listen('pointerup', _onPointerUp);
    listen('pointercancel', _onPointerCancel);
    listen('lostpointercapture', _onPointerCancel);
    listen('pointerleave', (event) {
      if (event.isPrimary && event.pointerType != 'touch' && _pointerPress == null) {
        _dispatchMouseEvent(event, 'mouseout', 0);
      }
    });
    _canvas.onBlur.listen((_) => cancelPointerPress());
  }

  void _onPointerDown(html.PointerEvent event) {
    if (!event.isPrimary || _pointerPress != null || event.button < 0 || event.button >= _mouseButtons.length) {
      return;
    }

    final press = _pointerPress = _PointerPress(event);
    if (event.isTrusted) _canvas.setPointerCapture(press.id);
    press._interruptions.addAll([
      html.EventStreamProviders.blurEvent.forTarget(html.window).listen((_) => cancelPointerPress()),
      const html.EventStreamProvider<html.Event>('visibilitychange').forTarget(html.document).listen((_) {
        if (html.document.hidden) cancelPointerPress();
      }),
      html.EventStreamProviders.contextMenuEvent.forTarget(html.window).listen((_) => cancelPointerPress()),
      _canvas.onContextMenu.listen((_) => cancelPointerPress()),
      html.EventStreamProviders.selectionChangeEvent.forTarget(html.document).listen((_) {
        if (html.document.getSelection()?.isCollapsed == false) cancelPointerPress();
      }),
      const html.EventStreamProvider<html.PointerEvent>('pointerup').forTarget(html.window).listen((up) {
        if (identical(_pointerPress, press) && up.pointerId == press.id) _onPointerUp(up);
      }),
    ]);
    _dispatchPointerButton(event, 'mousedown', press);
  }

  void _onPointerMove(html.PointerEvent event) {
    final press = _pointerPress;
    if (!event.isPrimary || (press != null && event.pointerId != press.id)) return;

    if (press == null) {
      if (event.pointerType != 'touch') _dispatchMouseEvent(event, 'mousemove', 0);
      return;
    }

    press.update(event);
    final button = event.button;
    // Pointer Events report mouse button changes during a chord as moves.
    if (button >= 0 && button < _mouseButtons.length) {
      const masks = [1, 4, 2];
      final isDown = event.buttons & masks[button] != 0;
      if (_mouseButtons[button].buttonDown != isDown) {
        _dispatchPointerButton(event, isDown ? 'mousedown' : 'mouseup', press);
      }
    } else {
      _dispatchMouseEvent(event, 'mousemove', 0, press: press, trackHover: event.pointerType != 'touch');
    }
  }

  void _onPointerUp(html.PointerEvent event) {
    final press = _pointerPress;
    if (press == null || event.pointerId != press.id) return;

    press.update(event);
    press.dispose();
    _dispatchPointerButton(event, 'mouseup', press);
    if (identical(_pointerPress, press)) _pointerPress = null;
  }

  void _onPointerCancel(html.PointerEvent event) {
    if (_pointerPress?.id == event.pointerId) cancelPointerPress();
  }

  void _dispatchPointerButton(html.PointerEvent event, String type, _PointerPress press) {
    final trackHover = event.pointerType != 'touch';
    final preventDefault = trackHover ? preventDefaultOnMouse : preventDefaultOnTouch;
    if (preventDefault && event.cancelable) event.preventDefault();
    _dispatchMouseEvent(event, type, event.button, press: press, trackHover: trackHover);
  }

  bool _containsClientPoint(Point<num> position) {
    final bounds = _pointerCanvasBounds;
    return bounds != null && position.x >= bounds.left && position.x < bounds.right &&
        position.y >= bounds.top && position.y < bounds.bottom;
  }
}

// Safari supplies fractional pointer coordinates, even where MouseEvent is bound as int.
Point<num> _pointerClientPoint(html.MouseEvent event) => Point(
      event.getProperty<JSNumber>('clientX'.toJS).toDartDouble,
      event.getProperty<JSNumber>('clientY'.toJS).toDartDouble,
    );
