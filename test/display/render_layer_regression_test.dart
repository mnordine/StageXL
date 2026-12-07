@TestOn('browser')
library;

import 'dart:js_interop';

import 'package:stagexl/stagexl.dart';
import 'package:test/test.dart';
import 'package:web/web.dart' as web;

void main() {
  for (final engine in [RenderEngine.Canvas2D, RenderEngine.WebGL2]) {
    group(engine.name, () {
      late Stage stage;
      late web.HTMLCanvasElement canvas;

      setUp(() {
        canvas = web.HTMLCanvasElement()
          ..width = 24
          ..height = 16;
        stage = Stage(
          canvas,
          width: canvas.width,
          height: canvas.height,
          options: StageOptions()
            ..renderEngine = engine
            ..maxPixelRatio = 1
            ..backgroundColor = Color.Black,
        );
        expect(stage.renderEngine, engine);
      });

      List<int> pixel(int x, [int y = 4]) {
        final sample = web.HTMLCanvasElement()..width = 1..height = 1;
        final context = sample.getContext('2d') as web.CanvasRenderingContext2D;
        context.drawImage(canvas, x, y, 1, 1, 0, 0, 1, 1);
        return context.getImageData(0, 0, 1, 1).data.toDart.toList();
      }

      test('sharing the stage mask preserves draw order and both clips', () {
        final red = Bitmap(BitmapData(24, 16, Color.Red));
        final blue = Bitmap(BitmapData(24, 16, Color.Blue));
        final sibling = Bitmap(BitmapData(24, 4, Color.Green))..y = 8;
        final source = Sprite()..addChild(red);
        final layer = RenderLayer()..attach(red);
        stage
          ..mask = Mask.rectangle(0, 0, 16, 16)
          ..addChild(source)
          ..addChild(blue)
          ..addChild(layer)
          ..addChild(sibling);

        stage.materialize(0, 16);
        expect(pixel(12), [255, 0, 0, 255]);
        expect(pixel(18), [0, 0, 0, 255]);

        source.mask = Mask.rectangle(0, 0, 8, 16);
        stage.materialize(16, 16);
        expect(pixel(4), [255, 0, 0, 255]);
        expect(pixel(12), [0, 0, 255, 255]);
        expect(pixel(18), [0, 0, 0, 255]);
        expect(pixel(12, 9)[1], greaterThan(0));
        expect(pixel(18, 9), [0, 0, 0, 255]);
      });

      final adoptionMethods = <String, void Function(BitmapContainer, Bitmap)>{
        'addChild': (holder, bitmap) => holder.addChild(bitmap),
        'addChildAt': (holder, bitmap) => holder.addChildAt(bitmap, 0),
        'replaceChildAt': (holder, bitmap) => holder.replaceChildAt(bitmap, 0),
      };
      for (final MapEntry(key: method, value: adopt) in adoptionMethods.entries) {
        test('$method activates a preattached bitmap after the plan is built', () {
          final holder = BitmapContainer()..addChild(Bitmap());
          final red = Bitmap(BitmapData(24, 16, Color.Red));
          final blue = Bitmap(BitmapData(24, 16, Color.Blue));
          final layer = RenderLayer()..attach(red);
          stage
            ..renderMode = .AUTO_INVALID
            ..addChild(holder)
            ..addChild(blue)
            ..addChild(layer);

          stage.materialize(0, 16);
          expect(pixel(4), [0, 0, 255, 255]);

          adopt(holder, red);
          expect(red.parent, same(holder));
          expect(red.renderLayer, same(layer));
          stage.materialize(16, 16);
          expect(pixel(4), [255, 0, 0, 255]);
        });
      }

      test('keeps the source viewport clip and scroll offset', () {
        final art = Bitmap(BitmapData(24, 16, Color.Red))..x = 6;
        final viewport = ViewportContainer()
          ..viewport = Rectangle(6, 0, 8, 16)
          ..addChild(art);
        final layer = RenderLayer()..attach(art);
        stage..addChild(viewport)..addChild(layer);

        stage.materialize(0, 16);
        expect(pixel(2), [255, 0, 0, 255]);
        expect(pixel(10), [0, 0, 0, 255]);
      });

      test('keeps an unmasked member outside the destination viewport', () {
        final viewport = ViewportContainer()..viewport = Rectangle(6, 0, 8, 16);
        final art = Bitmap(BitmapData(24, 16, Color.Red));
        final blue = Bitmap(BitmapData(8, 16, Color.Blue));
        viewport.addChild(RenderLayer()..attach(art));
        stage..addChild(art)..addChild(blue)..addChild(viewport);

        stage.materialize(0, 16);
        expect(pixel(4), [0, 0, 255, 255]);
        expect(pixel(12), [255, 0, 0, 255]);
      });

      test('uses logical draw order if a source mask changes before traversal', () {
        final art = Bitmap(BitmapData(24, 16, Color.Red));
        final source = Sprite()..addChild(art);
        final blue = Bitmap(BitmapData(24, 4, Color.Blue))..y = 8;
        final layer = RenderLayer()..attach(art);
        final callback = _RenderCallback()..onDraw = () => source.mask = Mask.rectangle(0, 0, 8, 16);
        stage..addChild(callback)..addChild(source)..addChild(blue)..addChild(layer);

        stage.materialize(0, 16);
        expect(pixel(4), [255, 0, 0, 255]);
        expect(pixel(12), [0, 0, 0, 255]);
        expect(pixel(4, 9), [0, 0, 255, 255]);
      });

      test('skips a stale draw and retries when a source mask changes after traversal', () {
        final art = Bitmap(BitmapData(24, 16, Color.Red));
        final source = Sprite()..addChild(art);
        final layer = RenderLayer()..attach(art);
        final callback = _RenderCallback();
        callback.onDraw = () {
          source.mask = Mask.rectangle(0, 0, 8, 16);
          callback.onDraw = null;
        };
        stage..renderMode = .AUTO_INVALID..addChild(source)..addChild(callback)..addChild(layer);

        stage.materialize(0, 16);
        expect(pixel(12), [0, 0, 0, 255]);
        stage.materialize(16, 16);
        expect(pixel(4), [255, 0, 0, 255]);
        expect(pixel(12), [0, 0, 0, 255]);
      });

      test('a self-detaching member draws once and leaves later members intact', () {
        final art = _RenderCallback()..addChild(Bitmap(BitmapData(8, 16, Color.Red)));
        final blue = Bitmap(BitmapData(8, 16, Color.Blue))..x = 8;
        final layer = RenderLayer()..attach(art)..attach(blue);
        var draws = 0;
        art.onDraw = () {
          draws++;
          layer.detach(art);
        };
        stage..renderMode = .AUTO_INVALID..addChild(layer)..addChild(art)..addChild(blue);

        stage.materialize(0, 16);
        expect(draws, 1);
        expect(art.renderLayer, isNull);
        expect(pixel(4), [255, 0, 0, 255]);
        expect(pixel(12), [0, 0, 255, 255]);
        stage.materialize(16, 16);
        expect(draws, 2);
      });

      test('reattachment after reparenting falls back to the new logical route', () {
        final art = Bitmap(BitmapData(24, 16, Color.Red));
        final source = Sprite()..addChild(art);
        final destination = Sprite()
          ..x = 12
          ..mask = Mask.rectangle(0, 0, 8, 16);
        final layer = RenderLayer()..attach(art);
        final other = Bitmap();
        final callback = _RenderCallback();
        callback.onDraw = () {
          destination.addChild(art);
          layer.attach(art);
          callback.onDraw = null;
        };
        // Keep the layer registered while art moves to another parent.
        layer.attach(other);
        stage..addChild(source)..addChild(other)..addChild(callback)..addChild(destination)..addChild(layer);

        stage.materialize(0, 16);
        expect(pixel(4), [0, 0, 0, 255]);
        expect(pixel(16), [255, 0, 0, 255]);
        expect(pixel(22), [0, 0, 0, 255]);
        stage.materialize(16, 16);
        expect(pixel(16), [255, 0, 0, 255]);
      });

      test('unregistering a layer preserves the record of members already drawn', () {
        var draws = 0;
        final art = _RenderCallback()..addChild(Bitmap(BitmapData(8, 16, Color.Red)));
        art.onDraw = () => draws++;
        final layer = RenderLayer()..attach(art);
        final callback = _RenderCallback()..onDraw = layer.removeFromParent;
        stage..addChild(Sprite()..addChild(layer))..addChild(callback)..addChild(art);

        stage.materialize(0, 16);
        expect(draws, 1);
        expect(pixel(4), [255, 0, 0, 255]);
        stage.materialize(16, 16);
        expect(draws, 2);
      });

      test('moving a member after it draws does not draw it again that frame', () {
        var draws = 0;
        final art = _RenderCallback()..onDraw = () => draws++;
        final layer = RenderLayer()..attach(art);
        final source = Sprite()..addChild(art);
        final destination = Sprite();
        final callback = _RenderCallback();
        callback.onDraw = () {
          layer.removeFromParent();
          destination.addChild(art);
          layer.attach(art);
          stage.addChild(layer);
          callback.onDraw = null;
        };
        stage..addChild(layer)..addChild(callback)..addChild(source)..addChild(destination);

        stage.materialize(0, 16);
        expect(draws, 1);
        expect(art.parent, same(destination));
      });

      test('an ancestor transform changed during drawing uses the logical route', () {
        final art = Bitmap(BitmapData(8, 16, Color.Red));
        final source = Sprite()..addChild(art);
        final layer = RenderLayer()..attach(art);
        final callback = _RenderCallback()..onDraw = () => source.x = 12;
        stage..addChild(callback)..addChild(source)..addChild(layer);

        stage.materialize(0, 16);
        expect(pixel(4), [0, 0, 0, 255]);
        expect(pixel(16), [255, 0, 0, 255]);
      });

      test('an ancestor made transparent before traversal uses the logical opacity', () {
        final art = Bitmap(BitmapData(8, 16, Color.Red));
        final source = Sprite()..addChild(Sprite()..addChild(art));
        final layer = RenderLayer()..attach(art);
        final callback = _RenderCallback()..onDraw = () => source.alpha = 0;
        stage..addChild(callback)..addChild(source)..addChild(layer);

        stage.materialize(0, 16);
        expect(pixel(4), [0, 0, 0, 255]);
      });

      test('an opacity change after traversal retries with the new value', () {
        final art = Bitmap(BitmapData(8, 16, Color.Red));
        final source = Sprite()..addChild(art);
        final layer = RenderLayer()..attach(art);
        final callback = _RenderCallback()..onDraw = () => source.alpha = .5;
        stage..renderMode = .AUTO_INVALID..addChild(source)..addChild(callback)..addChild(layer);

        stage.materialize(0, 16);
        expect(pixel(4), [0, 0, 0, 255]);
        stage.materialize(16, 16);
        expect(pixel(4)[0], closeTo(128, 1));
      });

      test('changing zIndex invalidates an automatically sorted layer', () {
        final red = Bitmap(BitmapData(8, 16, Color.Red));
        final blue = Bitmap(BitmapData(8, 16, Color.Blue));
        final layer = RenderLayer(sortableChildren: true)..attach(red)..attach(blue);
        stage..renderMode = .AUTO_INVALID..addChild(red)..addChild(blue)..addChild(layer);

        stage.materialize(0, 16);
        expect(pixel(4), [0, 0, 255, 255]);
        red.zIndex = 1;
        stage.materialize(16, 16);
        expect(pixel(4), [255, 0, 0, 255]);
      });

      test('rechecks member and ancestor visibility during drawing', () {
        final red = Bitmap(BitmapData(24, 16, Color.Red));
        final blue = Bitmap(BitmapData(24, 16, Color.Blue));
        final source = Sprite()..addChild(Sprite()..addChild(red));
        final layer = RenderLayer()..attach(red);
        final callback = _RenderCallback();
        stage
          ..addChild(source)
          ..addChild(blue)
          ..addChild(callback)
          ..addChild(layer);

        stage.materialize(0, 16);
        expect(pixel(4), [255, 0, 0, 255]);

        callback.onDraw = () => source.visible = false;
        stage.materialize(16, 16);
        expect(pixel(4), [0, 0, 255, 255]);

        source.visible = true;
        callback.onDraw = () => red.off = true;
        stage.materialize(32, 16);
        expect(pixel(4), [0, 0, 255, 255]);

        red.off = false;
        callback.onDraw = null;
        stage.materialize(48, 16);
        expect(pixel(4), [255, 0, 0, 255]);
      });
    });
  }
}

final class _RenderCallback extends Sprite {
  void Function()? onDraw;

  @override
  void render(RenderState renderState) {
    onDraw?.call();
    super.render(renderState);
  }
}
