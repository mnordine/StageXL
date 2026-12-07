@TestOn('browser')
library;

import 'dart:js_interop';
import 'package:stagexl/stagexl.dart';
import 'package:test/test.dart';
import 'package:web/web.dart' as web;

void main() {
  test(
    'PR API stays typed; attached sprites, children and zIndex still draw',
    () {
      final canvas = web.HTMLCanvasElement()
        ..width = 48
        ..height = 16;
      final stage = Stage(
        canvas,
        width: 48,
        height: 16,
        options: StageOptions()
          ..renderEngine = .Canvas2D
          ..maxPixelRatio = 1
          ..backgroundColor = Color.Black,
      );
      final host = Sprite()..x = 2;
      final a = Sprite()..zIndex = 2;
      final b = Sprite()..zIndex = 3;
      final red = Bitmap(BitmapData(16, 12, Color.Red));
      final blue = Bitmap(BitmapData(16, 12, Color.Blue));
      final stripe = Bitmap(BitmapData(25, 2, Color.Green))..y = 5;
      final overlay = RenderLayer(
        sortableChildren: true,
        sortFunction: (left, right) => left.zIndex.compareTo(right.zIndex),
      );
      a.addChild(red);
      b.addChild(blue);
      host
        ..addChild(a)
        ..addChild(b);
      stage
        ..addChild(host)
        ..addChild(stripe)
        ..addChild(overlay);
      final typed = overlay.attach<Sprite>(a);
      overlay.attach(b);
      expect(typed, same(a));
      expect(a.parent, same(host));
      expect(a.renderLayer, same(overlay));
      expect(overlay.renderLayerChildren, [a, b]);
      final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D;
      List<int> probe() => ctx.getImageData(8, 5, 1, 1).data.toDart.toList();

      stage.materialize(0, 16);
      expect(probe(), [0, 0, 255, 255]);
      a.zIndex = 4;
      stage.materialize(16, 16);
      expect(probe(), [255, 0, 0, 255]);
      overlay.sortableChildren = false;
      a.zIndex = 1;
      overlay.sortRenderLayerChildren();
      stage.materialize(32, 16);
      expect(probe(), [0, 0, 255, 255]);

      // The child has its own slot; do not draw it twice inside the moved Sprite.
      final top = RenderLayer()..attach(red);
      stage.addChild(top);
      stage.materialize(48, 16);
      expect(probe(), [255, 0, 0, 255]);
      final detached = overlay.detach<Sprite>(a);
      expect(detached, same(a));
      expect(a.renderLayer, isNull);
      expect(red.parent, same(a));
    },
  );

  test(
    'a direct attached mask stays on the object, and attachment cycles fail',
    () {
      final canvas = web.HTMLCanvasElement()
        ..width = 24
        ..height = 16;
      final stage = Stage(
        canvas,
        width: 24,
        height: 16,
        options: StageOptions()
          ..renderEngine = .Canvas2D
          ..maxPixelRatio = 1
          ..backgroundColor = Color.Black,
      );
      final parent = Sprite();
      final layer = RenderLayer();
      final art = Sprite()..mask = Mask.circle(5, 5, 4);
      final red = Bitmap(BitmapData(15, 12, Color.Red));
      final line = Bitmap(BitmapData(24, 1, Color.Blue))..y = 5;
      art.addChild(red);
      parent.addChild(art);
      stage
        ..addChild(parent)
        ..addChild(line)
        ..addChild(layer);
      layer.attach(art);
      stage.materialize(0, 16);
      final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D;
      expect(ctx.getImageData(5, 5, 1, 1).data.toDart.toList(), [
        255,
        0,
        0,
        255,
      ]);
      expect(ctx.getImageData(11, 5, 1, 1).data.toDart.toList(), [
        0,
        0,
        255,
        255,
      ]);
      parent.addChild(layer);
      expect(() => layer.attach(parent), throwsArgumentError);
    },
  );
}
