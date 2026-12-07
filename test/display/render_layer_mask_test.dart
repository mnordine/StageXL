@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:stagexl/stagexl.dart';
import 'package:test/test.dart';
import 'package:web/web.dart' as web;

void main() {
  for (final backend in [RenderEngine.Canvas2D, RenderEngine.WebGL2]) {
    test('${backend.name}: reorder, preserve clip, leave siblings alone', () {
      final canvas = web.HTMLCanvasElement()
        ..width = 48
        ..height = 16;
      final stage = Stage(
        canvas,
        width: 48,
        height: 16,
        options: StageOptions()
          ..renderEngine = backend
          ..maxPixelRatio = 1
          ..backgroundColor = Color.Black,
      );
      expect(stage.renderEngine, backend, reason: 'Do not test a fallback');
      final window = Sprite()
        ..x = 4
        ..mask = Mask.rectangle(0, 0, 12, 16);
      final stripe = Sprite()..y = -2;
      final winner = Bitmap(BitmapData(16, 16, Color.Red));
      final payline = Bitmap(BitmapData(30, 2, Color.Green))..y = 7;
      final layer = RenderLayer();
      final sibling = Bitmap(BitmapData(3, 4, Color.Blue))..x = 36;
      window.addChild(stripe);
      stripe.addChild(winner);
      stage
        ..addChild(window)
        ..addChild(payline)
        ..addChild(layer)
        ..addChild(sibling);

      List<int> read(int x, int y) {
        final sample = web.HTMLCanvasElement()
          ..width = 1
          ..height = 1;
        final ctx = sample.getContext('2d') as web.CanvasRenderingContext2D;
        ctx.drawImage(canvas, x, y, 1, 1, 0, 0, 1, 1);
        return ctx.getImageData(0, 0, 1, 1).data.toDart.toList();
      }

      stage.materialize(0, 16);
      final green = read(9, 7);
      expect(green[1], greaterThan(80));
      expect(read(9, 4), [255, 0, 0, 255]);
      expect(read(17, 4), [0, 0, 0, 255]);
      expect(read(37, 1), [0, 0, 255, 255]);

      layer.attach(winner);
      stage.materialize(16, 16);
      expect(read(9, 7), [255, 0, 0, 255]);
      expect(read(17, 7), green);
      expect(read(17, 4), [0, 0, 0, 255]);
      expect(read(37, 1), [0, 0, 255, 255]);
      expect(winner.parent, same(stripe));

      // A slot earlier than the source is valid, because collection is first.
      stage.addChildAt(layer, 0);
      stage.materialize(32, 16);
      expect(read(9, 7), green);
      expect(read(9, 4), [255, 0, 0, 255]);

      // Moving the destination into the active mask gives the same result
      // without leaving and reopening the mask.
      payline.x = -4;
      window
        ..addChild(payline)
        ..addChild(layer);
      stage.materialize(48, 16);
      expect(read(9, 7), [255, 0, 0, 255]);
      expect(read(17, 7), [0, 0, 0, 255]);

      window
        ..removeChild(layer)
        ..removeChild(payline);
      stage.materialize(64, 16);
      expect(read(9, 4), [255, 0, 0, 255]);
      expect(read(17, 4), [0, 0, 0, 255]);
    });
  }

  test('unsupported second mask falls back to normal draw order', () {
    final canvas = web.HTMLCanvasElement()
      ..width = 24
      ..height = 16;
    final stage = Stage(
      canvas,
      width: 24,
      height: 16,
      options: StageOptions()
        ..renderEngine = .Canvas2D
        ..maxPixelRatio = 1,
    );
    final a = Sprite()..mask = Mask.rectangle(0, 0, 20, 16);
    final b = Sprite()..mask = Mask.rectangle(0, 0, 12, 16);
    final art = Bitmap(BitmapData(16, 16, Color.Red));
    final payline = Bitmap(BitmapData(16, 2, Color.Blue))..y = 7;
    final slot = RenderLayer()..attach(art);
    b.addChild(art);
    a.addChild(b);
    stage
      ..addChild(a)
      ..addChild(payline)
      ..addChild(slot);
    stage.materialize(0, 16);
    final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D;
    expect(ctx.getImageData(4, 7, 1, 1).data.toDart.toList(), [0, 0, 255, 255]);
    expect(ctx.getImageData(13, 4, 1, 1).data.toDart.toList(), [
      255,
      255,
      255,
      255,
    ]);
  });
  test('shared generic mask clips once; motion and lifecycle remain live', () {
    final canvas = web.HTMLCanvasElement()
      ..width = 32
      ..height = 24;
    final stage = Stage(
      canvas,
      width: 32,
      height: 24,
      options: StageOptions()
        ..renderEngine = .Canvas2D
        ..maxPixelRatio = 1
        ..backgroundColor = Color.Black,
    );
    final maskHost = Sprite()..mask = Mask.circle(9, 9, 8);
    final original = Sprite();
    final art = Shape();
    art.graphics.rect(0, 0, 18, 18);
    art.graphics.fillColor(Color.Red);
    final bar = Bitmap(BitmapData(25, 2, Color.Blue))..y = 8;
    final slot = RenderLayer()..attach(art);
    original.addChild(art);
    maskHost
      ..addChild(original)
      ..addChild(bar)
      ..addChild(slot);
    final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D;
    final nativeClip = ctx.getProperty<JSFunction>('clip'.toJS);
    var clips = 0;
    ctx.setProperty(
      'clip'.toJS,
      (() {
        clips++;
        nativeClip.callAsFunction(ctx);
      }).toJS,
    );
    List<int> px(int x, int y) =>
        ctx.getImageData(x, y, 1, 1).data.toDart.toList();

    // The layer, with a member already attached, enters via its ancestor.
    stage.addChild(maskHost);
    stage.materialize(0, 16);
    expect(clips, 1);
    expect(px(8, 8), [255, 0, 0, 255]);
    expect(px(20, 8), [0, 0, 0, 255]);
    expect(art.parent, same(original));

    // An unchanged frame does not add a second clip. Movement stays live.
    stage.materialize(16, 16);
    expect(clips, 2);
    original.x = 10;
    stage.materialize(32, 16);
    expect(clips, 3);
    expect(px(8, 8), [0, 0, 255, 255]);
    expect(px(12, 8), [255, 0, 0, 255]);

    maskHost.removeChild(slot);
    stage.materialize(48, 16);
    expect(px(12, 8), [0, 0, 255, 255]);

    maskHost.addChild(slot);
    stage.materialize(64, 16);
    expect(px(12, 8), [255, 0, 0, 255]);
    slot.detachAll();
    stage.materialize(80, 16);
    expect(px(12, 8), [0, 0, 255, 255]);
  });

  test(
    'reparenting rebuilds routes and distinct mask scopes are not conflated',
    () {
      final canvas = web.HTMLCanvasElement()
        ..width = 32
        ..height = 16;
      final stage = Stage(
        canvas,
        width: 32,
        height: 16,
        options: StageOptions()
          ..renderEngine = .Canvas2D
          ..maxPixelRatio = 1
          ..backgroundColor = Color.Black,
      );
      final sharedDefinition = Mask.rectangle(0, 0, 16, 16);
      final a = Sprite()..mask = sharedDefinition;
      final b = Sprite()
        ..mask = sharedDefinition
        ..x = 16;
      final unmasked = Sprite();
      final art = Bitmap(BitmapData(12, 12, Color.Red));
      final bar = Bitmap(BitmapData(32, 2, Color.Blue))..y = 5;
      final slot = RenderLayer()..attach(art);
      a
        ..addChild(art)
        ..addChild(bar)
        ..addChild(slot);
      stage
        ..addChild(a)
        ..addChild(b)
        ..addChild(unmasked);
      final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D;
      List<int> px(int x, int y) =>
          ctx.getImageData(x, y, 1, 1).data.toDart.toList();

      stage.materialize(0, 16);
      expect(px(3, 5), [255, 0, 0, 255]);
      b.addChild(art);
      stage.materialize(16, 16);
      expect(px(3, 5), [0, 0, 255, 255]);
      expect(px(19, 5), [255, 0, 0, 255]);

      // A different destination scope fails open to the original draw,
      // even though it happens to reuse the exact same Mask instance.
      a.addChildAt(art, 0);
      slot.attach(art);
      b.addChild(slot);
      stage.materialize(32, 16);
      expect(px(3, 5), [0, 0, 255, 255]);
      expect(px(3, 3), [255, 0, 0, 255]);

      // An unmasked destination still replays the supported source rectangle.
      unmasked.addChild(slot);
      stage.materialize(48, 16);
      expect(px(3, 5), [255, 0, 0, 255]);
    },
  );
}
