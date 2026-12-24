part of '../display.dart';

/// The StageRenderMode defines how often the Stage is rendered by
/// the [RenderLoop] where the Stage is attached to.

enum StageRenderMode {
  /// Render the stage automatically on each frame.
  AUTO,

  /// Render the stage automatically after a stage invalidation.
  AUTO_INVALID,

  /// Render the stage once then change to ´STOP´.
  ONCE,

  /// Do not render the stage.
  STOP
}

/// The StageScaleMode defines how the Stage is scaled inside of the Canvas.

enum StageScaleMode { EXACT_FIT, NO_BORDER, NO_SCALE, SHOW_ALL }

/// The StageAlign defines how the content of the Stage is aligned inside
/// of the Canvas. The setting controls where the origin (point 0,0) of the
/// Stage will be placed on the Canvas.

enum StageAlign {
  TOP_LEFT,
  TOP,
  TOP_RIGHT,
  LEFT,
  NONE,
  RIGHT,
  BOTTOM_LEFT,
  BOTTOM,
  BOTTOM_RIGHT
}

/// The Stage is the drawing area where all display objects are rendered to.
/// Place a Canvas element to your HTML and use the Stage to wrap all the
/// rendering functions to this Canvas element.
///
/// Example HTML:
///
///     <canvas id="stage"></canvas>
///
/// Example Dart:
///
///     var canvas = querySelector('#stage');
///     var stage = Stage(canvas, width: 800, height: 600);

class Stage extends DisplayObjectContainer {
  static var defaultOptions = StageOptions();

  late HTMLCanvasElement _canvas;
  late final RenderContext _renderContext;
  RenderLoop? _renderLoop;
  StageConsole? _console;

  var _sourceWidth = 0;
  var _sourceHeight = 0;
  var _stageWidth = 0;
  var _stageHeight = 0;
  num _pixelRatio = 1.0;
  var _invalid = false;

  double _avgFrameTime = 0;
  double _avgDrawCalls = 0;
  double _avgVertexCount = 0;
  double _avgIdexCount = 0;

  final _contentRectangle = Rectangle<num>(0.0, 0.0, 0.0, 0.0);
  final _clientTransformation = Matrix.fromIdentity();
  final _stageTransformation = Matrix.fromIdentity();
  final _consoleTransformation = Matrix.fromIdentity();
  final _renderEvent = RenderEvent();

  late RenderState _renderState;
  InputEventMode _inputEventMode = .MouseOnly;
  var _renderContextLost = false;
  var _renderAfterContextRestore = false;

  /// Gets and sets the render mode of this Stage. You can choose between
  /// three different modes defined in [StageRenderMode].
  StageRenderMode renderMode = .AUTO;

  StageScaleMode _stageScaleMode = .SHOW_ALL;
  StageAlign _stageAlign = .NONE;

  String _mouseCursor = MouseCursor.DEFAULT;
  var _mousePosition = Point<num>(0.0, 0.0);
  InteractiveObject? _mouseTarget;

  final _drags = <_Drag>[];
  final Map<int, _TouchPoint> _touchPoints = {};
  final List<_MouseButton> _mouseButtons = _MouseButton.createDefaults();
  _PointerPress? _pointerPress;
  html.DOMRect? _pointerCanvasBounds;

  //----------------------------------------------------------------------------

  /// A dedicated [Juggler] for this Stage. This Juggler is driven by the
  /// [RenderLoop] where this Stage is added to. If this Stage is not added
  /// to a RenderLoop, the [Juggler] will not advance in time.

  final juggler = Juggler();

  /// The interactive object with keyboard focus or null if focus is not set.

  InteractiveObject? focus;

  /// Gets and sets the background color of this Stage.

  int backgroundColor = Color.White;

  /// Prevents the browser's default behavior for touch events.

  var preventDefaultOnTouch = true;

  /// Prevents the browser's default behavior for mouse events.

  var preventDefaultOnMouse = true;

  /// Prevents the browser's default behavior for wheel events.

  var preventDefaultOnWheel = false;

  /// Prevents the browser's default behavior for keyboard events.

  var preventDefaultOnKeyboard = false;

  //----------------------------------------------------------------------------

  static const resizeEvent = EventStreamProvider<Event>(Event.RESIZE);

  static const mouseLeaveEvent = EventStreamProvider<Event>(Event.MOUSE_LEAVE);

  EventStream<Event> get onResize => Stage.resizeEvent.forTarget(this);

  EventStream<Event> get onMouseLeave => Stage.mouseLeaveEvent.forTarget(this);

  //----------------------------------------------------------------------------

  Stage(HTMLCanvasElement canvas,
      {int? width, int? height, StageOptions? options, bool console = false}) {
    if (canvas.tabIndex <= 0) canvas.tabIndex = 1;
    if (canvas.style.outline == '') canvas.style.outline = 'none';
    options ??= Stage.defaultOptions;
    width ??= canvas.width;
    height ??= canvas.height;

    backgroundColor = options.backgroundColor;
    preventDefaultOnTouch = options.preventDefaultOnTouch;
    preventDefaultOnMouse = options.preventDefaultOnMouse;
    preventDefaultOnWheel = options.preventDefaultOnWheel;
    preventDefaultOnKeyboard = options.preventDefaultOnKeyboard;

    _canvas = canvas;
    _stageAlign = options.stageAlign;
    _stageScaleMode = options.stageScaleMode;
    renderMode = options.stageRenderMode;
    _inputEventMode = options.inputEventMode;

    _sourceWidth = width;
    _sourceHeight = height;
    _pixelRatio = min(options.maxPixelRatio, env.devicePixelRatio);
    _renderContext = _createRenderContext(canvas, options);
    _renderState = RenderState(_renderContext);

    _renderContext.onContextLost.listen((_) {
      _renderContextLost = true;
      _renderAfterContextRestore = false;
      _invalid = true;
    });

    _renderContext.onContextRestored.listen((_) {
      _renderContextLost = false;
      _renderAfterContextRestore = true;
      _invalid = true;
    });

    if (console) _console = StageConsole()..visible = false;

    print('StageXL render engine : ${_renderContext.renderEngine.name}');

    canvas.onKeyDown.listen(_onKeyEvent);
    canvas.onKeyUp.listen(_onKeyEvent);
    canvas.onKeyPress.listen(_onKeyEvent);

    final listenToMouseEvents = _inputEventMode == .MouseOnly || _inputEventMode == .MouseAndTouch;

    if (listenToMouseEvents) {
      canvas.onMouseDown.listen(_onMouseEvent);
      canvas.onMouseUp.listen(_onMouseEvent);
      canvas.onMouseMove.listen(_onMouseEvent);
      canvas.onMouseOut.listen(_onMouseEvent);
    }

    final listenToPointerEvents = _inputEventMode == .Pointer;
    if (listenToPointerEvents) _listenToPointerEvents();

    if (listenToMouseEvents || listenToPointerEvents) {
      canvas.onContextMenu.listen(_onMouseEvent);
      canvas.onMouseWheel.listen(_onMouseWheelEvent);
    }

    final listenToTouchEvents = _inputEventMode == .TouchOnly || _inputEventMode == .MouseAndTouch;

    if (listenToTouchEvents && env.isTouchEventSupported) {
      canvas.onTouchStart.listen(_onTouchEvent);
      canvas.onTouchEnd.listen(_onTouchEvent);
      canvas.onTouchMove.listen(_onTouchEvent);
      canvas.onTouchEnter.listen(_onTouchEvent);
      canvas.onTouchLeave.listen(_onTouchEvent);
      canvas.onTouchCancel.listen(_onTouchEvent);
    }

    Mouse.onCursorChanged.listen((cursorName) => _updateMouseCursor());

    _updateMouseCursor();
    _updateCanvasSize();
    _renderContext.clear(backgroundColor);
  }

  //----------------------------------------------------------------------------
  //----------------------------------------------------------------------------

  /// Gets the underlying render engine used to draw the pixels to the screen.
  /// The returned string is defined in [RenderEngine] and is either "WebGL"
  /// or "Canvas2D".

  RenderEngine get renderEngine => _renderContext.renderEngine;

  RenderContext get renderContext => _renderContext;

  /// Gets the [RenderLoop] where this Stage was added to, or
  /// NULL in case this Stage is not added to a [RenderLoop].

  RenderLoop? get renderLoop => _renderLoop;

  /// Gets the [StageConsole] to show render information about the previous
  /// frame as well as other custom information.

  StageConsole? get console => _console;

  /// Gets the last known mouse position in Stage coordinates.

  @override
  Point<num> get mousePosition => _mousePosition;

  /// Gets the available content area on the stage. The value of this rectangle
  /// changes with the scaleMode and the alignment of the stage, as well as the
  /// size of the underlying Canvas element.

  Rectangle<num> get contentRectangle => _contentRectangle.clone();

  /// Gets the width of the Stage in screen coordinates/pixels.

  int get stageWidth => _stageWidth;

  /// Gets the height of the Stage in screen coordinates/pixels.

  int get stageHeight => _stageHeight;

  /// Gets and sets the width of the Stage in world coordinates.
  /// The initial value of [sourceWidth] is the width of the canvas
  /// element or the width provided in the constructor of the Stage.

  int get sourceWidth => _sourceWidth;

  set sourceWidth(int value) {
    _sourceWidth = value;
    _updateCanvasSize();
  }

  /// Get the max texture size from the current WebGL canvas.
  /// Will return null if called on Canvas2D
  int? get maxTextureSize => _renderContext.maxTextureSize;

  /// Access WebGL parameters, you need to get the int's for access through
  /// dart:web_gl. Will return null if called on Canvas2D
  Object? getParameter(int parameter) => _renderContext.getParameter(parameter);

  /// Gets and sets the height of the Stage in world coordinates.
  /// The initial value of [sourceHeight] is the height of the canvas
  /// element or the height provided in the constructor of the Stage.

  int get sourceHeight => _sourceHeight;

  set sourceHeight(int value) {
    _sourceHeight = value;
    _updateCanvasSize();
  }

  /// Gets and sets the pixel ratio of the Stage.

  num get pixelRatio => _pixelRatio;

  set pixelRatio(num value) {
    _pixelRatio = value;
    _updateCanvasSize();
  }

  /// Gets and sets the scale mode of this Stage. You can choose between
  /// four different modes defined in [StageScaleMode].

  StageScaleMode get scaleMode => _stageScaleMode;

  set scaleMode(StageScaleMode value) {
    _stageScaleMode = value;
    _updateCanvasSize();
  }

  /// Gets and sets the alignment of this Stage inside of the Canvas element.
  /// You can choose between nine different align modes defined in [StageAlign].

  StageAlign get align => _stageAlign;

  set align(StageAlign value) {
    _stageAlign = value;
    _updateCanvasSize();
  }

  //----------------------------------------------------------------------------

  void _throwStageException() {
    throw UnsupportedError(
        'The Stage class does not implement this property or method.');
  }

  @override
  set x(num value) {
    _throwStageException();
  }

  @override
  set y(num value) {
    _throwStageException();
  }

  @override
  set pivotX(num value) {
    _throwStageException();
  }

  @override
  set pivotY(num value) {
    _throwStageException();
  }

  @override
  set scaleX(num value) {
    _throwStageException();
  }

  @override
  set scaleY(num value) {
    _throwStageException();
  }

  @override
  set skewX(num value) {
    _throwStageException();
  }

  @override
  set skewY(num value) {
    _throwStageException();
  }

  @override
  set rotation(num value) {
    _throwStageException();
  }

  @override
  set alpha(num value) {
    _throwStageException();
  }

  @override
  set width(num value) {
    _throwStageException();
  }

  @override
  set height(num value) {
    _throwStageException();
  }

  //----------------------------------------------------------------------------
  //----------------------------------------------------------------------------

  @override
  DisplayObject hitTestInput(num localX, num localY) {
    final target = super.hitTestInput(localX, localY);
    return target ?? this;
  }

  //----------------------------------------------------------------------------

  /// Invalidate the content of the [Stage]. This will render the stage on the
  /// next frame if the [renderMode] is set to [StageRenderMode.AUTO_INVALID].

  void invalidate() {
    _invalid = true;
  }

  //----------------------------------------------------------------------------

  Set<RenderLayer>? _renderLayers;
  var _renderLayerPlanDirty = false;
  var _renderLayerFrame = 0;

  void _invalidateRenderLayerPlan() {
    if (_renderLayers != null) _renderLayerPlanDirty = true;
  }

  void _registerRenderLayer(RenderLayer layer) {
    (_renderLayers ??= LinkedHashSet<RenderLayer>.identity()).add(layer);
    _renderLayerPlanDirty = true;
    invalidate();
  }

  void _unregisterRenderLayer(RenderLayer layer) {
    final layers = _renderLayers;
    if (layers == null || !layers.remove(layer)) return;

    layer._clearPlan();
    if (layers.isEmpty) {
      _renderLayers = null;
      _renderLayerPlanDirty = false;
    } else {
      _renderLayerPlanDirty = true;
    }
    invalidate();
  }

  void _renderWithLayers() {
    final layers = _renderLayers!;
    if (_renderLayerPlanDirty) {
      final plan = _RenderLayerPlan(this);
      for (final layer in layers) {
        layer._buildPlan(plan);
      }
      _renderLayerPlanDirty = false;
    }

    final frame = ++_renderLayerFrame;
    try {
      for (final layer in layers) {
        layer._prepareFrame(_renderState, frame);
      }
      _renderState.renderObject(this);
      _renderState.flush();
    } finally {
      RenderLayer._frameDraws.remove(_renderState);
      for (final layer in layers) {
        layer._finishFrame();
      }
    }
  }

  /// This method is called by the [RenderLoop] where this Stage is added to.
  /// If this Stage is not added to a [RenderLoop] you could call this method
  /// on your own and therefore get full control of the rendering of this Stage.

  void materialize(num currentTime, num deltaTime) {
    final context = _renderContext;
    if (_renderContextLost || context is RenderContextWebGL && !context.contextValid) return;
    if (renderMode == .STOP) {
      _renderAfterContextRestore = false;
      return;
    }

    final shouldRender = _renderAfterContextRestore ||
        renderMode == .AUTO ||
        renderMode == .AUTO_INVALID && _invalid ||
        renderMode == .ONCE;

    if (shouldRender) {
      final stopwatch = Stopwatch()..start();

      _updateCanvasSize();
      _renderEvent.dispatch();
      // Keep invalidations requested during drawing for the next frame.
      _invalid = false;
      _renderContext.reset();
      _renderContext.renderStatistics.reset();
      _renderContext.clear(backgroundColor);
      _renderState.reset(_stageTransformation);
      _renderState.currentTime = currentTime;
      _renderState.deltaTime = deltaTime;
      try {
        if (_renderLayers == null) {
          _renderState.renderObject(this);
          _renderState.flush();
        } else {
          _renderWithLayers();
        }
      } on RenderTexturePendingException {
        _renderAfterContextRestore = true;
        return;
      }
      _renderAfterContextRestore = false;

      final stats = _renderContext.renderStatistics;
      final frameTime = stopwatch.elapsedMilliseconds;
      _avgDrawCalls = _avgDrawCalls * 0.75 + stats.drawCount * 0.25;
      _avgVertexCount = _avgVertexCount * 0.75 + stats.vertexCount * 0.25;
      _avgIdexCount = _avgIdexCount * 0.75 + stats.indexCount * 0.25;
      _avgFrameTime = _avgFrameTime * 0.95 + frameTime * 0.05;

      if (_console != null) {
        final console = _console!;

        if (console.visible && console.off == false) {
          console.clear();
          console
              .print('FRAMETIME${_avgFrameTime.round().toString().padLeft(6)}');
          console
              .print('DRAWCALLS${_avgDrawCalls.round().toString().padLeft(6)}');
          console
              .print('VERTICES${_avgVertexCount.round().toString().padLeft(7)}');
          console.print('INDICES${_avgIdexCount.round().toString().padLeft(8)}');
          _renderState.reset(_consoleTransformation);
          _renderState.renderObject(console);
          _renderState.flush();
        }
      }
    }

    if (renderMode == .ONCE) {
      renderMode = .STOP;
    }
  }

  //----------------------------------------------------------------------------
  //----------------------------------------------------------------------------

  RenderContext _createRenderContext(
      HTMLCanvasElement canvas, StageOptions options) {
    switch (options.renderEngine) {
      case .WebGL || .WebGL2:
        final RenderContextWebGL context;

        try {
          context = RenderContextWebGL(
            canvas,
            alpha: options.transparent, 
            antialias: options.antialias, 
            forceWebGL1: options.renderEngine == .WebGL,
            powerPreference: options.powerPreference,
            resetScissorTest: options.resetScissorTestOnRenderStart,
            resetStencilTest: options.resetScissorTestOnRenderStart,
            resetColor: options.resetColorOnRenderStart,
          );
        } on StateError catch (e) { // ignore: avoid_catching_errors
          if (e.message == 'Failed to get WebGL context.') {
            return RenderContextCanvas(canvas);
          } 

          rethrow;
        }

        // Override to medium precision if high is not supported
        if (options.shaderPrecision == .high) {
          try {
            final gl = context.rawContext;
            final high = gl.getShaderPrecisionFormat(WebGL.FRAGMENT_SHADER, WebGL.HIGH_FLOAT);
            if (high!.precision <= 0) options.shaderPrecision = .medium;
          } catch (e) {
            options.shaderPrecision = .medium;
          }
        }

        return context;

      case .Canvas2D:
        return RenderContextCanvas(canvas);
    }
  }

  //----------------------------------------------------------------------------

  void _startDrag(Sprite sprite, Point<num> globalPoint, Point<num> anchorPoint,
      Rectangle<num>? bounds, int touchPointID) {
    final drag = _Drag(this, sprite, anchorPoint, bounds, touchPointID);
    drag.update(touchPointID, globalPoint);

    _drags.removeWhere(
        (d) => d.touchPointID == touchPointID || d.sprite == sprite);
    _drags.add(drag);
  }

  void _stopDrag(Sprite sprite) {
    _drags.removeWhere((d) => d.sprite == sprite);
  }

  //----------------------------------------------------------------------------

  void _updateCanvasSize() {
    var clientLeft = 0, clientTop = 0;
    var clientWidth = 0, clientHeight = 0;
    final sourceWidth = _sourceWidth;
    final sourceHeight = _sourceHeight;

    final clientRectangle = _canvas.getBoundingClientRect();
    if (_inputEventMode == .Pointer) _pointerCanvasBounds = clientRectangle;
    clientLeft = _canvas.clientLeft + clientRectangle.left.round();
    clientTop = _canvas.clientTop + clientRectangle.top.round();
    clientWidth = _canvas.clientWidth;
    clientHeight = _canvas.clientHeight;

    if (clientWidth == 0 || clientHeight == 0) return;

    //----------------------------

    var scaleX = 1.0;
    var scaleY = 1.0;
    var pivotX = 0.0;
    var pivotY = 0.0;
    final ratioWidth = clientWidth / sourceWidth;
    final ratioHeight = clientHeight / sourceHeight;

    switch (_stageScaleMode) {
      case .EXACT_FIT:
        scaleX = ratioWidth;
        scaleY = ratioHeight;
      case .NO_BORDER:
        scaleX = scaleY = (ratioWidth > ratioHeight) ? ratioWidth : ratioHeight;
      case .NO_SCALE:
        scaleX = scaleY = 1.0;
      case .SHOW_ALL:
        scaleX = scaleY = (ratioWidth < ratioHeight) ? ratioWidth : ratioHeight;
    }

    switch (_stageAlign) {
      case .LEFT:
      case .BOTTOM_LEFT:
      case .TOP_LEFT:
        pivotX = 0.0;
      case .TOP:
      case .NONE:
      case .BOTTOM:
        pivotX = (clientWidth - sourceWidth * scaleX) / 2;
      case .TOP_RIGHT:
      case .RIGHT:
      case .BOTTOM_RIGHT:
        pivotX = clientWidth - sourceWidth * scaleX;
    }

    switch (_stageAlign) {
      case .TOP_LEFT:
      case .TOP:
      case .TOP_RIGHT:
        pivotY = 0.0;
      case .LEFT:
      case .NONE:
      case .RIGHT:
        pivotY = (clientHeight - sourceHeight * scaleY) / 2;
      case .BOTTOM_LEFT:
      case .BOTTOM:
      case .BOTTOM_RIGHT:
        pivotY = clientHeight - sourceHeight * scaleY;
    }

    //----------------------------

    _contentRectangle.left = -pivotX / scaleX;
    _contentRectangle.top = -pivotY / scaleY;
    _contentRectangle.width = clientWidth / scaleX;
    _contentRectangle.height = clientHeight / scaleY;

    // stage to canvas coordinate transformation
    _stageTransformation.setTo(scaleX, 0.0, 0.0, scaleY, pivotX, pivotY);
    _stageTransformation.scale(pixelRatio, pixelRatio);

    // client to stage coordinate transformation
    _clientTransformation.setTo(
        1.0, 0.0, 0.0, 1.0, -clientLeft - pivotX, -clientTop - pivotY);
    _clientTransformation.scale(1.0 / scaleX, 1.0 / scaleY);

    _consoleTransformation.identity();
    _consoleTransformation.scale(pixelRatio, pixelRatio);

    //----------------------------

    if (_stageWidth != clientWidth || _stageHeight != clientHeight) {
      _stageWidth = clientWidth;
      _stageHeight = clientHeight;
      _canvas.width = (clientWidth * pixelRatio).round();
      _canvas.height = (clientHeight * pixelRatio).round();

      // update hi-dpi canvas style size if client size has changed

      if (_canvas.clientWidth != clientWidth ||
          _canvas.clientHeight != clientHeight) {
        _canvas.style.width = '${clientWidth}px';
        _canvas.style.height = '${clientHeight}px';
      }

      dispatchEvent(Event(Event.RESIZE));
    }
  }

  //----------------------------------------------------------------------------
  //----------------------------------------------------------------------------

  void _updateMouseCursor() {
    final mouseTarget = _mouseTarget;
    var mouseCursor = Mouse.cursor;

    if (mouseTarget != null && mouseCursor == MouseCursor.AUTO) {
      final mc = mouseTarget.mouseCursor;
      if (mc != MouseCursor.AUTO) mouseCursor = mc;
    }

    if (mouseCursor == MouseCursor.AUTO) {
      mouseCursor = MouseCursor.DEFAULT;
    }

    if (_mouseCursor != mouseCursor) {
      _mouseCursor = mouseCursor;
      _canvas.style.cursor = Mouse.getCursorStyle(mouseCursor);
    }
  }

  Point<num> transformPoint(math.Point<num> pt, [Point<num>? returnPoint]) =>
      _clientTransformation.transformPoint(pt, returnPoint);

  //----------------------------------------------------------------------------

  /// Whether the active Pointer Events press has moved beyond the tap
  /// tolerance. This stays true if the pointer returns to where it started.
  bool get isPointerDragging => _pointerPress?.dragged ?? false;

  /// Releases any active pointer press without clicking its target.
  ///
  /// Call this before moving or replacing interactive content during a press.
  void cancelPointerPress() {
    final press = _pointerPress;
    if (press == null) return;

    _pointerPress = null;
    press.dispose();
    _tryReleasePointerCapture(press.id);
    for (var button = 0; button < _mouseButtons.length; button++) {
      if (!_mouseButtons[button].buttonDown) continue;

      _dispatchMouseEvent(press.lastEvent, 'mouseup', button, press: press, cancelled: true, trackHover: false);
    }
    _drags.removeWhere((drag) => drag.touchPointID == 0);
    _dispatchPointerLeaveIfOutside(press.lastEvent, press.position);
  }

  void _onMouseEvent(html.MouseEvent event) {
    if (preventDefaultOnMouse) event.preventDefault();
    final touchMenu = _inputEventMode == .Pointer && event.type == 'contextmenu' &&
        (event.isA<html.PointerEvent>() ? (event as html.PointerEvent).pointerType == 'touch'
            : _pointerPress?.lastEvent.pointerType == 'touch');
    _dispatchMouseEvent(event, event.type, event.button, trackHover: !touchMenu);
  }

  void _dispatchMouseEvent(
    html.MouseEvent event,
    String type,
    int button, {
    _PointerPress? press,
    bool cancelled = false,
    bool trackHover = true,
  }) {
    InteractiveObject? target;
    final clientPoint = press?.position ??
        (_inputEventMode == .Pointer ? _pointerClientPoint(event) : Point(event.clientX, event.clientY));
    final stagePoint = _clientTransformation.transformPoint(clientPoint);
    final localPoint = Point<num>(0.0, 0.0);

    if (button < 0 || button > 2) return;
    if (type == 'mousemove' && _mousePosition == stagePoint) return;

    final mouseButton = _mouseButtons[button];
    _mousePosition = stagePoint;
    if (!cancelled) _drags.forEach((d) => d.update(0, stagePoint));

    if (type != 'mouseout') {
      target = hitTestInput(stagePoint.x, stagePoint.y) as InteractiveObject;
    } else {
      dispatchEvent(Event(Event.MOUSE_LEAVE));
    }

    //-----------------------------------------------------------------
    // MOUSE_OUT, ROLL_OUT, ROLL_OVER, MOUSE_OVER

    if (trackHover && _mouseTarget != target) {
      final oldTarget = _mouseTarget;
      final newTarget = target;
      final oldTargetList = <DisplayObject>[];
      final newTargetList = <DisplayObject>[];
      var commonCount = 0;

      for (DisplayObject? p = oldTarget; p != null; p = p.parent) {
        oldTargetList.add(p);
      }

      for (DisplayObject? p = newTarget; p != null; p = p.parent) {
        newTargetList.add(p);
      }

      for (;; commonCount++) {
        if (commonCount == oldTargetList.length) break;
        if (commonCount == newTargetList.length) break;
        final ot = oldTargetList[oldTargetList.length - commonCount - 1];
        final nt = newTargetList[newTargetList.length - commonCount - 1];
        if (ot != nt) break;
      }

      if (oldTarget != null) {
        oldTarget.globalToLocal(stagePoint, localPoint);
        oldTarget.dispatchEvent(MouseEvent(
            MouseEvent.MOUSE_OUT,
            true,
            localPoint.x,
            localPoint.y,
            stagePoint.x,
            stagePoint.y,
            event.altKey,
            event.ctrlKey,
            event.shiftKey,
            0.0,
            0.0,
            mouseButton.buttonDown,
            0));
      }

      for (var i = 0; i < oldTargetList.length - commonCount; i++) {
        final target = oldTargetList[i];
        target.globalToLocal(stagePoint, localPoint);
        target.dispatchEvent(MouseEvent(
            MouseEvent.ROLL_OUT,
            false,
            localPoint.x,
            localPoint.y,
            stagePoint.x,
            stagePoint.y,
            event.altKey,
            event.ctrlKey,
            event.shiftKey,
            0.0,
            0.0,
            mouseButton.buttonDown,
            0));
      }

      for (var i = newTargetList.length - commonCount - 1; i >= 0; i--) {
        final target = newTargetList[i];
        target.globalToLocal(stagePoint, localPoint);
        target.dispatchEvent(MouseEvent(
            MouseEvent.ROLL_OVER,
            false,
            localPoint.x,
            localPoint.y,
            stagePoint.x,
            stagePoint.y,
            event.altKey,
            event.ctrlKey,
            event.shiftKey,
            0.0,
            0.0,
            mouseButton.buttonDown,
            0));
      }

      if (newTarget != null) {
        newTarget.globalToLocal(stagePoint, localPoint);
        newTarget.dispatchEvent(MouseEvent(
            MouseEvent.MOUSE_OVER,
            true,
            localPoint.x,
            localPoint.y,
            stagePoint.x,
            stagePoint.y,
            event.altKey,
            event.ctrlKey,
            event.shiftKey,
            0.0,
            0.0,
            mouseButton.buttonDown,
            0));
      }

      _mouseTarget = newTarget;
    }

    if (trackHover) _updateMouseCursor();

    //-----------------------------------------------------------------
    // MOUSE_DOWN, MOUSE_MOVE, MOUSE_UP, CLICK, DOUBLE_CLICK

    String? mouseEventType;
    var isClick = false;
    var isDoubleClick = false;

    if (type == 'mousedown') {
      final time = DateTime.now().millisecondsSinceEpoch;
      if (press?.lastEvent.pointerType != 'touch') _canvas.focus();
      mouseEventType = mouseButton.mouseDownEventType;

      if (target != mouseButton.target || time > mouseButton.clickTime + 500) {
        mouseButton.clickCount = 0;
      }

      mouseButton.buttonDown = true;
      mouseButton.target = target;
      mouseButton.clickTime = time;
      mouseButton.clickCount++;
    }

    if (type == 'mouseup') {
      if (press != null && !mouseButton.buttonDown) return;

      mouseEventType = mouseButton.mouseUpEventType;
      mouseButton.buttonDown = false;
      final pressedTarget = mouseButton.target;
      isClick = pressedTarget == target;
      if (press != null) {
        isClick = isClick && !cancelled && !press.dragged && _containsClientPoint(clientPoint);
        // The original target needs the release to clear its pressed state, even after a drag.
        target = pressedTarget != null && pressedTarget.stage == this ? pressedTarget : this;
        if (!isClick) mouseButton.target = null;
      }
      isDoubleClick = isClick &&
          mouseButton.clickCount.isEven &&
          (DateTime.now().millisecondsSinceEpoch < mouseButton.clickTime + 500);
    }

    if (type == 'mousemove') {
      mouseEventType = MouseEvent.MOUSE_MOVE;
    }

    if (type == 'contextmenu') {
      mouseEventType = MouseEvent.CONTEXT_MENU;
    }

    //-----------------------------------------------------------------

    if (mouseEventType != null && target != null) {
      target.globalToLocal(stagePoint, localPoint);
      target.dispatchEvent(MouseEvent(
          mouseEventType,
          true,
          localPoint.x,
          localPoint.y,
          stagePoint.x,
          stagePoint.y,
          event.altKey,
          event.ctrlKey,
          event.shiftKey,
          0.0,
          0.0,
          mouseButton.buttonDown,
          mouseButton.clickCount));

      if (isClick && (press == null || identical(_pointerPress, press) && target.stage == this)) {
        final focusDocument = press?.lastEvent.pointerType == 'touch' ? _canvas.ownerDocument : null;
        final previousFocus = focusDocument?.activeElement;
        mouseEventType = isDoubleClick && target.doubleClickEnabled
            ? mouseButton.mouseDoubleClickEventType
            : mouseButton.mouseClickEventType;

        target.dispatchEvent(MouseEvent(
            mouseEventType,
            true,
            localPoint.x,
            localPoint.y,
            stagePoint.x,
            stagePoint.y,
            event.altKey,
            event.ctrlKey,
            event.shiftKey,
            0.0,
            0.0,
            mouseButton.buttonDown,
            0));
        // Let the action run immediately and preserve any focus it set.
        if (focusDocument != null && previousFocus != _canvas &&
            focusDocument.activeElement == previousFocus && identical(_pointerPress, press)) {
          _canvas.focus(html.FocusOptions(preventScroll: true));
        }
      }
    }
  }

  //----------------------------------------------------------------------------

  void _onMouseWheelEvent(html.WheelEvent event) {
    if (preventDefaultOnWheel) event.preventDefault();

    final stagePoint = _clientTransformation.transformPoint(Point(event.clientX, event.clientY));
    final localPoint = Point<num>(0.0, 0.0);

    final target =
        hitTestInput(stagePoint.x, stagePoint.y) as InteractiveObject;
    target.globalToLocal(stagePoint, localPoint);

    final mouseEvent = MouseEvent(
        MouseEvent.MOUSE_WHEEL,
        true,
        localPoint.x,
        localPoint.y,
        stagePoint.x,
        stagePoint.y,
        event.altKey,
        event.ctrlKey,
        event.shiftKey,
        event.deltaX,
        event.deltaY,
        false,
        0);

    target.dispatchEvent(mouseEvent);

    if (mouseEvent.isImmediatePropagationStopped) {
      event.stopImmediatePropagation();
    }
    if (mouseEvent.isPropagationStopped) {
      event.stopPropagation();
    }
    if (mouseEvent.isDefaultPrevented) {
      event.preventDefault();
    }
  }

  //----------------------------------------------------------------------------
  //----------------------------------------------------------------------------

  void _onTouchEvent(html.TouchEvent event) {
    if (preventDefaultOnTouch) event.preventDefault();

    final eventType = event.type;
    final altKey = event.altKey;
    final ctrlKey = event.ctrlKey;
    final shiftKey = event.shiftKey;

    final touches = event.changedTouches;
    for (var i = 0; i < touches.length; i++) {
      final changedTouch = touches.item(i);
      if (changedTouch == null) continue;

      final identifier = changedTouch.identifier;

      final clientPoint = Point(changedTouch.clientX, changedTouch.clientY);
      final stagePoint = _clientTransformation.transformPoint(clientPoint);
      final localPoint = Point<num>(0.0, 0.0);
      final target =
          hitTestInput(stagePoint.x, stagePoint.y) as InteractiveObject;

      final touchPoint = _touchPoints.putIfAbsent(
          identifier, () => _TouchPoint(target, _touchPoints.isEmpty));

      final touchPointID = touchPoint.touchPointID;
      final primaryTouchPoint = touchPoint.primaryTouchPoint;

      _drags.forEach((d) => d.update(touchPointID, stagePoint));

      //---------------------------------------------------------------
      // TOUCH_OUT, TOUCH_ROLL_OUT, TOUCH_ROLL_OVER, TOUCH_OVER

      if (touchPoint.currentTarget != target) {
        final oldTarget = touchPoint.currentTarget;
        final newTarget = target;
        final oldTargetList = <DisplayObject>[];
        final newTargetList = <DisplayObject>[];
        var commonCount = 0;

        for (DisplayObject? p = oldTarget; p != null; p = p.parent) {
          oldTargetList.add(p);
        }

        for (DisplayObject? p = newTarget; p != null; p = p.parent) {
          newTargetList.add(p);
        }

        for (;; commonCount++) {
          if (commonCount == oldTargetList.length) break;
          if (commonCount == newTargetList.length) break;
          final ot = oldTargetList[oldTargetList.length - commonCount - 1];
          final nt = newTargetList[newTargetList.length - commonCount - 1];
          if (ot != nt) break;
        }

        oldTarget.globalToLocal(stagePoint, localPoint);
        oldTarget.dispatchEvent(TouchEvent(
            TouchEvent.TOUCH_OUT,
            true,
            localPoint.x,
            localPoint.y,
            stagePoint.x,
            stagePoint.y,
            altKey,
            ctrlKey,
            shiftKey,
            touchPointID,
            primaryTouchPoint));

        for (var i = 0; i < oldTargetList.length - commonCount; i++) {
          final target = oldTargetList[i];
          target.globalToLocal(stagePoint, localPoint);
          target.dispatchEvent(TouchEvent(
              TouchEvent.TOUCH_ROLL_OUT,
              false,
              localPoint.x,
              localPoint.y,
              stagePoint.x,
              stagePoint.y,
              altKey,
              ctrlKey,
              shiftKey,
              touchPointID,
              primaryTouchPoint));
        }

        for (var i = newTargetList.length - commonCount - 1; i >= 0; i--) {
          final target = newTargetList[i];
          target.globalToLocal(stagePoint, localPoint);
          target.dispatchEvent(TouchEvent(
              TouchEvent.TOUCH_ROLL_OVER,
              false,
              localPoint.x,
              localPoint.y,
              stagePoint.x,
              stagePoint.y,
              altKey,
              ctrlKey,
              shiftKey,
              touchPointID,
              primaryTouchPoint));
        }

        newTarget.globalToLocal(stagePoint, localPoint);
        newTarget.dispatchEvent(TouchEvent(
            TouchEvent.TOUCH_OVER,
            true,
            localPoint.x,
            localPoint.y,
            stagePoint.x,
            stagePoint.y,
            altKey,
            ctrlKey,
            shiftKey,
            touchPointID,
            primaryTouchPoint));

        touchPoint.currentTarget = newTarget;
      }

      //---------------------------------------------------------------
      // TOUCH_BEGIN, TOUCH_MOVE, TOUCH_END, TOUCH_CANCEL, TOUCH_TAP

      String? touchEventType;
      var isTap = false;

      if (eventType == 'touchstart') {
        _canvas.focus();
        _touchPoints[identifier] = touchPoint;
        touchEventType = TouchEvent.TOUCH_BEGIN;
      }

      if (eventType == 'touchend') {
        _touchPoints.remove(identifier);
        touchEventType = TouchEvent.TOUCH_END;
        isTap = touchPoint.target == target;
      }

      if (eventType == 'touchcancel') {
        _touchPoints.remove(identifier);
        touchEventType = TouchEvent.TOUCH_CANCEL;
      }

      if (eventType == 'touchmove') {
        touchEventType = TouchEvent.TOUCH_MOVE;
      }

      if (touchEventType != null) {
        target.globalToLocal(stagePoint, localPoint);
        target.dispatchEvent(TouchEvent(
            touchEventType,
            true,
            localPoint.x,
            localPoint.y,
            stagePoint.x,
            stagePoint.y,
            altKey,
            ctrlKey,
            shiftKey,
            touchPointID,
            primaryTouchPoint));

        if (isTap) {
          target.dispatchEvent(TouchEvent(
              TouchEvent.TOUCH_TAP,
              true,
              localPoint.x,
              localPoint.y,
              stagePoint.x,
              stagePoint.y,
              altKey,
              ctrlKey,
              shiftKey,
              touchPointID,
              primaryTouchPoint));
        }
      }
    }
  }

  //----------------------------------------------------------------------------
  //----------------------------------------------------------------------------

  void _onKeyEvent(html.KeyboardEvent event) {
    if (preventDefaultOnKeyboard) event.preventDefault();
    if (focus == null) return;

    if (event.type == 'keypress') {
      var charCode = event.charCode;
      final keyCode = event.keyCode;
      if (keyCode == 13) charCode = 13;
      if (charCode == 0) return;

      final text = String.fromCharCodes([charCode]);
      final textEvent = TextEvent(TextEvent.TEXT_INPUT, true, text);

      focus!.dispatchEvent(textEvent);

      if (textEvent.isImmediatePropagationStopped) {
        event.stopImmediatePropagation();
      }
      if (textEvent.isPropagationStopped) {
        event.stopPropagation();
      }
      if (textEvent.isDefaultPrevented) {
        event.preventDefault();
      }
    } else {
      var keyLocation = KeyLocation.STANDARD;
      var keyboardEventType = '';

      if (event.type == 'keyup') {
        keyboardEventType = KeyboardEvent.KEY_UP;
      }
      if (event.type == 'keydown') {
        keyboardEventType = KeyboardEvent.KEY_DOWN;
      }
      if (event.location == html.KeyLocation.LEFT) {
        keyLocation = .LEFT;
      }
      if (event.location == html.KeyLocation.RIGHT) {
        keyLocation = .RIGHT;
      }
      if (event.location == html.KeyLocation.NUMPAD) {
        keyLocation = .NUM_PAD;
      }
      if (event.location == html.KeyLocation.JOYSTICK) {
        keyLocation = .D_PAD;
      }
      if (event.location == html.KeyLocation.MOBILE) {
        keyLocation = .D_PAD;
      }

      final keyboardEvent = KeyboardEvent(
          keyboardEventType,
          true,
          event.keyCode,
          keyLocation,
          event.altKey,
          event.ctrlKey,
          event.shiftKey);

      focus!.dispatchEvent(keyboardEvent);

      if (keyboardEvent.isImmediatePropagationStopped) {
        event.stopImmediatePropagation();
      }
      if (keyboardEvent.isPropagationStopped) {
        event.stopPropagation();
      }
      if (keyboardEvent.isDefaultPrevented) {
        event.preventDefault();
      }
    }
  }
}
