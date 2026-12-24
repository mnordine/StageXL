@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:stagexl/stagexl.dart';
import 'package:test/test.dart';
import 'package:web/web.dart' as web;

void main() {
  late Stage stage;
  late web.HTMLCanvasElement canvas;
  late Sprite first;
  late Sprite second;
  late List<(String, Object?)> events;

  setUp(() {
    canvas = web.HTMLCanvasElement()..width = 200..height = 100;
    web.document.body!.appendChild(canvas);
    stage = Stage(canvas, width: 200, height: 100,
        options: StageOptions()..renderEngine = .Canvas2D..inputEventMode = .Pointer);
    first = Sprite()..addTo(stage);
    first.graphics..rect(0, 0, 80, 80)..fillColor(Color.Black);
    second = Sprite()..x = 100..addTo(stage);
    second.graphics..rect(0, 0, 80, 80)..fillColor(Color.Black);
    events = [];
    for (final type in [MouseEvent.MOUSE_DOWN, MouseEvent.MOUSE_UP, MouseEvent.CLICK, MouseEvent.RIGHT_CLICK]) {
      stage.addEventListener<MouseEvent>(type, (event) => events.add((type, event.target)));
    }
    addTearDown(() {
      stage.cancelPointerPress();
      canvas.remove();
    });
  });

  void pointer(String type, int x, {int id = 1, bool primary = true, String pointerType = 'touch',
      int button = 0, int buttons = 0, bool fractional = false}) {
    final origin = canvas.getBoundingClientRect();
    final event = web.PointerEvent(type, web.PointerEventInit(
      pointerId: id,
      pointerType: pointerType,
      isPrimary: primary,
      clientX: origin.left.toInt() + x,
      clientY: origin.top.toInt() + 20,
      button: button,
      buttons: buttons,
      bubbles: true,
      cancelable: true,
    ));
    if (fractional) {
      final object = globalContext.getProperty<JSObject>('Object'.toJS);
      object.callMethod<JSObject>('defineProperty'.toJS, event, 'clientX'.toJS, {'value': origin.left + x + .5}.jsify());
    }
    canvas.dispatchEvent(event);
  }

  test('one tap dispatches one press, release and click despite compatibility mouse events', () {
    pointer('pointerdown', 20, buttons: 1);
    pointer('pointerup', 20);
    final bounds = canvas.getBoundingClientRect();
    for (final type in ['mousedown', 'mouseup', 'click']) {
      canvas.dispatchEvent(web.MouseEvent(type, web.MouseEventInit(
        clientX: bounds.left.toInt() + 20, clientY: bounds.top.toInt() + 20,
      )));
    }

    expect(events, [(MouseEvent.MOUSE_DOWN, first), (MouseEvent.MOUSE_UP, first), (MouseEvent.CLICK, first)]);
  });

  test('fractional CSS coordinates still hit the same object', () {
    pointer('pointerdown', 20, buttons: 1, fractional: true);
    pointer('pointerup', 20, fractional: true);

    expect(events, [(MouseEvent.MOUSE_DOWN, first), (MouseEvent.MOUSE_UP, first), (MouseEvent.CLICK, first)]);
  });

  test('mouse and pen movement emit hover events without touch hover', () {
    final hovered = <Object?>[];
    stage.onMouseOver.listen((event) => hovered.add(event.target));

    pointer('pointermove', 20, pointerType: 'mouse', button: -1);
    pointer('pointermove', 120, pointerType: 'pen', button: -1);
    pointer('pointerdown', 20, buttons: 1);
    pointer('pointermove', 30, button: -1, buttons: 1);
    pointer('pointerup', 30);

    expect(hovered, [first, second]);
  });

  test('tap activation is synchronous on release and allows small finger movement', () {
    final clicks = <Object?>[];
    stage.onMouseClick.listen((event) => clicks.add(event.target));

    pointer('pointerdown', 20, buttons: 1);
    pointer('pointermove', 27, button: -1, buttons: 1);
    expect(clicks, isEmpty);
    pointer('pointerup', 27);
    expect(clicks, [first]);
  });

  test('reports drag state before move dispatch and resets on release or cancel', () {
    final states = <bool>[];
    stage.onMouseMove.listen((_) => states.add(stage.isPointerDragging));

    expect(stage.isPointerDragging, isFalse);
    pointer('pointerdown', 20, buttons: 1);
    pointer('pointermove', 28, button: -1, buttons: 1);
    pointer('pointermove', 29, button: -1, buttons: 1);
    pointer('pointermove', 20, button: -1, buttons: 1);
    expect(states, [false, true, true]);
    pointer('pointerup', 20);
    expect(stage.isPointerDragging, isFalse);

    pointer('pointerdown', 20, buttons: 1);
    pointer('pointermove', 29, button: -1, buttons: 1);
    expect(stage.isPointerDragging, isTrue);
    pointer('pointercancel', 29);
    expect(stage.isPointerDragging, isFalse);
  });

  test('a touch click can set focus without the stage taking it back', () {
    final previouslyFocused = web.HTMLButtonElement();
    final nextFocus = web.HTMLButtonElement();
    web.document.body!..appendChild(previouslyFocused)..appendChild(nextFocus);
    addTearDown(() {
      previouslyFocused.remove();
      nextFocus.remove();
    });
    previouslyFocused.focus();
    first.onMouseClick.listen((_) {
      expect(web.document.activeElement, previouslyFocused);
      nextFocus.focus();
    });

    pointer('pointerdown', 20, buttons: 1);
    pointer('pointerup', 20);

    expect(web.document.activeElement, nextFocus);
  });

  test('a captured release outside the canvas cannot click an oversized target', () {
    first.graphics..rect(-20, 0, 20, 80)..fillColor(Color.Black);
    pointer('pointerdown', 1, buttons: 1);
    pointer('pointerup', -1);

    expect(events, [(MouseEvent.MOUSE_DOWN, first), (MouseEvent.MOUSE_UP, first)]);
  });

  test('dragging away and back releases the pressed object without clicking it', () {
    pointer('pointerdown', 20, buttons: 1);
    pointer('pointermove', 120, button: -1, buttons: 1);
    pointer('pointerup', 20);

    expect(events, [(MouseEvent.MOUSE_DOWN, first), (MouseEvent.MOUSE_UP, first)]);
  });

  test('release over a new target still clears the original press', () {
    pointer('pointerdown', 20, buttons: 1);
    pointer('pointerup', 120);

    expect(events, [(MouseEvent.MOUSE_DOWN, first), (MouseEvent.MOUSE_UP, first)]);
  });

  test('cancellation clears the press and the eventual release cannot click', () {
    pointer('pointerdown', 20, buttons: 1);
    stage.cancelPointerPress();
    pointer('lostpointercapture', 20);
    pointer('pointerup', 20);
    pointer('pointerdown', 120, id: 2, buttons: 1);
    pointer('pointerup', 120, id: 2);

    expect(events, [
      (MouseEvent.MOUSE_DOWN, first), (MouseEvent.MOUSE_UP, first),
      (MouseEvent.MOUSE_DOWN, second), (MouseEvent.MOUSE_UP, second), (MouseEvent.CLICK, second),
    ]);
  });

  test('a second contact cannot take over an active press', () {
    pointer('pointerdown', 20, buttons: 1);
    pointer('pointerdown', 120, id: 2, primary: false, buttons: 1);
    pointer('pointercancel', 120, id: 2, primary: false);
    pointer('pointerup', 20);

    expect(events, [(MouseEvent.MOUSE_DOWN, first), (MouseEvent.MOUSE_UP, first), (MouseEvent.CLICK, first)]);
  });

  test('mouse primary and secondary buttons both activate through Pointer Events', () {
    pointer('pointerdown', 20, pointerType: 'mouse', buttons: 1);
    pointer('pointermove', 20, pointerType: 'mouse', button: 2, buttons: 3);
    pointer('pointermove', 20, pointerType: 'mouse', button: 2, buttons: 1);
    pointer('pointerup', 20, pointerType: 'mouse');

    expect(events, [
      (MouseEvent.MOUSE_DOWN, first), (MouseEvent.RIGHT_CLICK, first),
      (MouseEvent.MOUSE_UP, first), (MouseEvent.CLICK, first),
    ]);
  });

  test('touch press cancels on window blur, visibilitychange, contextmenu, and selectionchange', () {
    final other = web.HTMLButtonElement();
    final text = web.HTMLSpanElement()..textContent = 'Text';
    web.document.body!..appendChild(other)..appendChild(text);
    final selection = web.document.getSelection()!;
    final object = globalContext.getProperty<JSObject>('Object'.toJS);
    final reflect = globalContext.getProperty<JSObject>('Reflect'.toJS);
    addTearDown(() {
      reflect.callMethod<JSBoolean>('deleteProperty'.toJS, web.document, 'hidden'.toJS);
      selection.removeAllRanges();
      other.remove();
      text.remove();
    });
    other.focus();

    pointer('pointerdown', 20, buttons: 1);
    web.window.dispatchEvent(web.Event('blur'));
    pointer('pointerdown', 120, id: 2, buttons: 1);
    pointer('pointerup', 120, id: 2);

    pointer('pointerdown', 20, id: 3, buttons: 1);
    object.callMethod<JSObject>(
        'defineProperty'.toJS, web.document, 'hidden'.toJS, {'configurable': true, 'value': true}.jsify());
    web.document.dispatchEvent(web.Event('visibilitychange'));
    reflect.callMethod<JSBoolean>('deleteProperty'.toJS, web.document, 'hidden'.toJS);

    pointer('pointerdown', 20, id: 4, buttons: 1);
    canvas.dispatchEvent(web.MouseEvent('contextmenu', web.MouseEventInit(bubbles: true, cancelable: true)));

    pointer('pointerdown', 20, id: 5, buttons: 1);
    selection.removeAllRanges();
    web.document.dispatchEvent(web.Event('selectionchange'));
    selection.selectAllChildren(text);
    web.document.dispatchEvent(web.Event('selectionchange'));
    pointer('pointerup', 20, id: 5);

    expect(events, [
      (MouseEvent.MOUSE_DOWN, first), (MouseEvent.MOUSE_UP, first),
      (MouseEvent.MOUSE_DOWN, second), (MouseEvent.MOUSE_UP, second), (MouseEvent.CLICK, second),
      (MouseEvent.MOUSE_DOWN, first), (MouseEvent.MOUSE_UP, first),
      (MouseEvent.MOUSE_DOWN, first), (MouseEvent.MOUSE_UP, first),
      (MouseEvent.MOUSE_DOWN, first), (MouseEvent.MOUSE_UP, first),
    ]);
  });

  test('window pointerup fallback releases an uncaptured press outside the canvas', () {
    final origin = canvas.getBoundingClientRect();
    pointer('pointerdown', 20, buttons: 1);
    web.window.dispatchEvent(web.PointerEvent('pointerup', web.PointerEventInit(
      pointerId: 1,
      pointerType: 'touch',
      isPrimary: true,
      clientX: origin.left.toInt() - 10,
      clientY: origin.top.toInt() + 20,
      bubbles: true,
      cancelable: true,
    )));
    pointer('pointerdown', 120, id: 2, buttons: 1);
    pointer('pointerup', 120, id: 2);

    expect(events, [
      (MouseEvent.MOUSE_DOWN, first), (MouseEvent.MOUSE_UP, first),
      (MouseEvent.MOUSE_DOWN, second), (MouseEvent.MOUSE_UP, second), (MouseEvent.CLICK, second),
    ]);
  });

  test('mouse right-click completes when contextmenu is prevented and cancels when allowed', () {
    final rightEvents = <(String, Object?)>[];
    for (final type in [
      MouseEvent.RIGHT_MOUSE_DOWN,
      MouseEvent.CONTEXT_MENU,
      MouseEvent.RIGHT_MOUSE_UP,
      MouseEvent.RIGHT_CLICK,
    ]) {
      stage.addEventListener<MouseEvent>(type, (event) => rightEvents.add((type, event.target)));
    }

    final origin = canvas.getBoundingClientRect();
    web.MouseEvent contextMenu() => web.MouseEvent('contextmenu', web.MouseEventInit(
      bubbles: true,
      cancelable: true,
      clientX: origin.left.toInt() + 20,
      clientY: origin.top.toInt() + 20,
    ));

    stage.preventDefaultOnMouse = true;
    pointer('pointerdown', 20, pointerType: 'mouse', button: 2, buttons: 2);
    canvas.dispatchEvent(contextMenu());
    pointer('pointerup', 20, pointerType: 'mouse', button: 2);

    expect(rightEvents, [
      (MouseEvent.RIGHT_MOUSE_DOWN, first),
      (MouseEvent.CONTEXT_MENU, first),
      (MouseEvent.RIGHT_MOUSE_UP, first),
      (MouseEvent.RIGHT_CLICK, first),
    ]);

    rightEvents.clear();
    stage.preventDefaultOnMouse = false;
    pointer('pointerdown', 20, id: 2, pointerType: 'mouse', button: 2, buttons: 2);
    canvas.dispatchEvent(contextMenu());
    pointer('pointerup', 20, id: 2, pointerType: 'mouse', button: 2);

    expect(rightEvents, [
      (MouseEvent.RIGHT_MOUSE_DOWN, first),
      (MouseEvent.CONTEXT_MENU, first),
      (MouseEvent.RIGHT_MOUSE_UP, first),
    ]);
  });

  test('releasing or cancelling a mouse drag outside the canvas fires mouse leave once', () {
    final leaves = <(String, Object?)>[];
    stage.onMouseLeave.listen((event) => leaves.add((Event.MOUSE_LEAVE, event.target)));
    stage.addEventListener<MouseEvent>(MouseEvent.MOUSE_OUT, (event) => leaves.add((MouseEvent.MOUSE_OUT, event.target)));

    pointer('pointerdown', 20, pointerType: 'mouse', buttons: 1);
    pointer('pointermove', -10, pointerType: 'mouse', button: -1, buttons: 1);
    expect(leaves, [(MouseEvent.MOUSE_OUT, first)]);

    pointer('pointerup', -10, pointerType: 'mouse');
    pointer('pointerleave', -10, pointerType: 'mouse');
    expect(leaves, [(MouseEvent.MOUSE_OUT, first), (Event.MOUSE_LEAVE, stage), (MouseEvent.MOUSE_OUT, stage)]);

    leaves.clear();
    pointer('pointerdown', 20, id: 2, pointerType: 'mouse', buttons: 1);
    pointer('pointermove', -10, id: 2, pointerType: 'mouse', button: -1, buttons: 1);
    expect(leaves, [(MouseEvent.MOUSE_OUT, first)]);

    stage.cancelPointerPress();
    pointer('pointerleave', -10, id: 2, pointerType: 'mouse');
    expect(leaves, [(MouseEvent.MOUSE_OUT, first), (Event.MOUSE_LEAVE, stage), (MouseEvent.MOUSE_OUT, stage)]);
  });

  test('chorded move dispatches movement and pointerup releases any remaining held button', () {
    final chordEvents = <(String, num)>[];
    stage.addEventListener<MouseEvent>(MouseEvent.MOUSE_MOVE, (event) => chordEvents.add((event.type, event.stageX)));
    stage.addEventListener<MouseEvent>(
        MouseEvent.RIGHT_MOUSE_DOWN, (event) => chordEvents.add((event.type, event.stageX)));
    stage.addEventListener<MouseEvent>(
        MouseEvent.RIGHT_MOUSE_UP, (event) => chordEvents.add((event.type, event.stageX)));
    stage.addEventListener<MouseEvent>(MouseEvent.RIGHT_CLICK, (event) => chordEvents.add((event.type, event.stageX)));

    pointer('pointerdown', 20, pointerType: 'mouse', buttons: 1);
    pointer('pointermove', 40, pointerType: 'mouse', button: 2, buttons: 3);
    pointer('pointerup', 40, pointerType: 'mouse', buttons: 2);

    expect(chordEvents, [
      (MouseEvent.MOUSE_MOVE, 40),
      (MouseEvent.RIGHT_MOUSE_DOWN, 40),
      (MouseEvent.RIGHT_MOUSE_UP, 40),
    ]);
  });

  test('pointer capture errors do not wedge subsequent pointer input', () {
    final object = globalContext.getProperty<JSObject>('Object'.toJS);
    final reflect = globalContext.getProperty<JSObject>('Reflect'.toJS);
    addTearDown(() {
      reflect.callMethod<JSBoolean>('deleteProperty'.toJS, canvas, 'hasPointerCapture'.toJS);
      reflect.callMethod<JSBoolean>('deleteProperty'.toJS, canvas, 'releasePointerCapture'.toJS);
    });
    void failRelease(int _) => throw StateError('release failed');
    object.callMethod<JSObject>('defineProperty'.toJS, canvas, 'hasPointerCapture'.toJS,
        {'configurable': true, 'value': ((int _) => true).toJS}.jsify());
    object.callMethod<JSObject>('defineProperty'.toJS, canvas, 'releasePointerCapture'.toJS,
        {'configurable': true, 'value': failRelease.toJS}.jsify());

    pointer('pointerdown', 20, buttons: 1);
    stage.cancelPointerPress();
    pointer('pointerdown', 120, id: 2, buttons: 1);
    pointer('pointerup', 120, id: 2);

    expect(events, [
      (MouseEvent.MOUSE_DOWN, first), (MouseEvent.MOUSE_UP, first),
      (MouseEvent.MOUSE_DOWN, second), (MouseEvent.MOUSE_UP, second), (MouseEvent.CLICK, second),
    ]);
  });

  test('uncaptured pointer cancelled outside releases and permits a new primary pointer', () {
    final origin = canvas.getBoundingClientRect();
    pointer('pointerdown', 20, pointerType: 'mouse', buttons: 1);
    pointer('pointerleave', -10, pointerType: 'mouse', button: -1, buttons: 1);
    web.document.body!.dispatchEvent(web.PointerEvent('pointercancel', web.PointerEventInit(
      pointerId: 1,
      pointerType: 'mouse',
      isPrimary: true,
      clientX: origin.left.toInt() - 10,
      clientY: origin.top.toInt() + 20,
      bubbles: true,
    )));
    pointer('pointerdown', 120, id: 2, buttons: 1);
    pointer('pointerup', 120, id: 2);
    expect(events, [
      (MouseEvent.MOUSE_DOWN, first), (MouseEvent.MOUSE_UP, first),
      (MouseEvent.MOUSE_DOWN, second), (MouseEvent.MOUSE_UP, second), (MouseEvent.CLICK, second),
    ]);
  });

  test('cancelling during a chord move must not issue a right press after cancellation', () {
    final sequence = <String>[];
    stage.onMouseMove.listen((_) {
      sequence.add('move');
      stage.cancelPointerPress();
    });
    stage.onMouseUp.listen((_) => sequence.add('up'));
    stage.addEventListener<MouseEvent>(MouseEvent.RIGHT_MOUSE_DOWN, (_) => sequence.add('right down'));
    stage.addEventListener<MouseEvent>(MouseEvent.RIGHT_MOUSE_UP, (_) => sequence.add('right up'));

    pointer('pointerdown', 20, pointerType: 'mouse', buttons: 1);
    pointer('pointermove', 40, pointerType: 'mouse', button: 2, buttons: 3);
    pointer('pointermove', 40, pointerType: 'mouse', button: 2, buttons: 1);
    pointer('pointerup', 40, pointerType: 'mouse');
    expect(sequence, ['move', 'up']);
  });

  test('touch long press context menu cannot leave mouse hover on canvas', () {
    final hover = <String>[];
    stage.onMouseOver.listen((_) => hover.add('over'));
    stage.onMouseOut.listen((_) => hover.add('out'));
    final origin = canvas.getBoundingClientRect();
    pointer('pointerdown', 20, buttons: 1);
    canvas.dispatchEvent(web.PointerEvent('contextmenu', web.PointerEventInit(
      pointerId: 1,
      pointerType: 'touch',
      isPrimary: true,
      bubbles: true,
      cancelable: true,
      clientX: origin.left.toInt() + 20,
      clientY: origin.top.toInt() + 20,
    )));
    pointer('pointerup', 20);
    pointer('pointerleave', 20);
    expect(hover, isEmpty);
  });

  test('uncaptured mouse leaves and receives window blur before release', () {
    var leaves = 0;
    stage.onMouseLeave.listen((_) => leaves++);
    pointer('pointerdown', 20, pointerType: 'mouse', buttons: 1);
    pointer('pointerleave', -10, pointerType: 'mouse', button: -1, buttons: 1);
    web.window.dispatchEvent(web.Event('blur'));
    expect(leaves, 1);
  });
}
