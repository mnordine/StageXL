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
}
