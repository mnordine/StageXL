import 'dart:js_interop';
import 'dart:math' as math;

import 'package:stagexl/stagexl.dart';
import 'package:web/web.dart' as web;

BitmapData medallion(int color, int bright, int pattern) {
  final art = Shape();
  final g = art.graphics;
  g.circle(38, 38, 36);
  g.fillColor(0xFF0D1724);
  g.beginPath();
  g.circle(38, 38, 34);
  g.fillColor(color);
  g.beginPath();
  g.circle(38, 38, 27);
  g.fillColor(0xFF152237);
  g.beginPath();
  g.circle(38, 38, 24);
  g.strokeColor(bright, 2);
  g.beginPath();
  if (pattern == 0) {
    for (var i = 0; i < 10; i++) {
      final angle = -math.pi / 2 + i * math.pi / 5;
      final r = i.isEven ? 21 : 8;
      final x = 38 + math.cos(angle) * r;
      final y = 38 + math.sin(angle) * r;
      if (i == 0) {
        g.moveTo(x, y);
      } else {
        g.lineTo(x, y);
      }
    }
    g.closePath();
    g.fillColor(bright);
  } else if (pattern == 1) {
    g.moveTo(38, 17);
    g.lineTo(54, 38);
    g.lineTo(38, 59);
    g.lineTo(22, 38);
    g.closePath();
    g.fillColor(bright);
  } else {
    g.circle(38, 38, 15);
    g.fillColor(bright);
    g.beginPath();
    g.circle(43, 34, 12);
    g.fillColor(0xFF152237);
  }
  return BitmapData(76, 76, Color.Transparent)..draw(art);
}

class Cabinet {
  final Stage stage;
  final strip = Sprite();
  final Bitmap winner;
  Cabinet(
    web.HTMLCanvasElement canvas,
    List<BitmapData> art,
    bool queue,
    RenderEngine engine,
  ) : stage = Stage(
        canvas,
        width: 462,
        height: 258,
        options: StageOptions()
          ..renderEngine = engine
          ..maxPixelRatio = 1
          ..backgroundColor = 0xFF091321,
      ),
      winner = Bitmap(art[0])
        ..x = 193
        ..y = 92 {
    final aperture = Sprite()
      ..x = 0
      ..mask = Mask.rectangle(38, 42, 386, 174);
    final backplate = Shape();
    backplate.graphics.rectRound(38, 42, 386, 174, 8, 8);
    backplate.graphics.fillColor(0xFF17283B);
    for (var i = 1; i < 3; i++) {
      backplate.graphics.beginPath();
      backplate.graphics.rect(38 + i * 129, 42, 1, 174);
      backplate.graphics.fillColor(0xFF405870);
    }
    aperture.addChild(strip);
    for (final x in [65, 193, 322]) {
      for (final y in [4, 92, 180]) {
        if (x == 193 && y == 92) continue;
        strip.addChild(
          Bitmap(art[1 + ((x + y) % 2)])
            ..x = x
            ..y = y,
        );
      }
    }
    strip.addChild(winner);
    final payline = Shape();
    payline.graphics.moveTo(38, 130);
    payline.graphics.lineTo(424, 130);
    payline.graphics.strokeColor(0xFFFF5994, 6);
    final bezel = Shape();
    bezel.graphics.rectRound(36, 40, 390, 178, 10, 10);
    bezel.graphics.strokeColor(0xFF89ACCA, 5);
    final slot = RenderLayer();
    if (queue) slot.attach(winner);
    aperture
      ..addChild(payline)
      ..addChild(slot);
    stage
      ..addChild(backplate)
      ..addChild(aperture)
      ..addChild(bezel);
  }
  void paint(double elapsed, double offset) {
    strip.y = offset;
    stage.materialize(elapsed, 16);
  }
}

void main() {
  final gl = web.window.location.search.contains('webgl');
  final requested = gl ? RenderEngine.WebGL2 : RenderEngine.Canvas2D;
  final art = [
    medallion(0xFF147F75, 0xFF8DFFE7, 0),
    medallion(0xFF79603B, 0xFFFDD796, 1),
    medallion(0xFF525B94, 0xFFBEC7FA, 2),
  ];
  final a = Cabinet(
    web.document.querySelector('#before') as web.HTMLCanvasElement,
    art,
    false,
    requested,
  );
  final b = Cabinet(
    web.document.querySelector('#after') as web.HTMLCanvasElement,
    art,
    true,
    requested,
  );
  final slider = web.document.querySelector('#offset') as web.HTMLInputElement;
  final play = web.document.querySelector('#animate') as web.HTMLButtonElement;
  final value = web.document.querySelector('#position')!;
  web.document.querySelector('#backend')!.textContent =
      'Active renderer: ${a.stage.renderEngine.name}';
  var playing = false;
  var run = 0;
  int? frameId;
  void paint(double time) {
    final y = slider.valueAsNumber;
    value.textContent = '${y.round()} px';
    a.paint(time, y);
    b.paint(time, y);
  }

  late void Function(double) step;
  step = (t) {
    if (!playing) return;
    slider.value = (math.sin((t - run) / 770) * 94).round().toString();
    paint(t);
    frameId = web.window.requestAnimationFrame(step.toJS);
  };
  void stop() {
    playing = false;
    final id = frameId;
    if (id != null) web.window.cancelAnimationFrame(id);
    frameId = null;
    play.textContent = 'Animate';
  }

  slider.onInput.listen((_) {
    stop();
    paint(0);
  });
  play.onClick.listen((_) {
    if (playing) {
      stop();
    } else {
      playing = true;
      play.textContent = 'Pause';
      run = web.window.performance.now().round();
      frameId = web.window.requestAnimationFrame(step.toJS);
    }
  });
  paint(0);
}
