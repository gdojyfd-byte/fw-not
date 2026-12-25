part of 'editor.dart';

String? _freshGroup(Map<String, String> ids, String? source) => source == null
    ? null
    : ids.putIfAbsent(
        source,
        () => '${DateTime.now().microsecondsSinceEpoch}-${ids.length}',
      );

/// Keep detached samples and embedded assets, never callbacks into the old note.
class _SelectionClip {
  new(this.strokes, this.images, this.assets, this.center);
  final List<Stroke> strokes;
  final List<Map<String, dynamic>> images;
  final List<Uint8List> assets;
  final Offset center;

  static Future<_SelectionClip> copy(SelectResult result) async {
    final cache = OrderedAssetCache();
    final images = result.images.map((i) => i.toJson(cache)).toList();
    final strokes = result.strokes
        .map((s) => s.copy()..groupId = s.groupId)
        .toList();
    final center = result.bounds.center;
    return _SelectionClip(strokes, images, [
      for (var i = 0; i < cache.length; i++)
        Uint8List.fromList(await cache.getBytes(i)),
    ], center);
  }
}

extension _SelectionActions on EditorState {
  void _selectionAction(SelectionAction action, num? value) async {
    final select = Select.currentSelect;
    final s = select.selectResult;
    if (!select.doneSelecting || s.isEmpty || coreInfo.readOnly) return;
    if (s.locked && action != .lock && action != .copy) return;
    final page = coreInfo.pages[s.pageIndex];
    final before = SelectionSnapshot(s);
    switch (action) {
      case .color:
        final color = Color(value!.toInt());
        stows.recentColors.save(color);
        _colorSelection(s.strokes, color);
        _setState();
        return;
      case .width:
        for (final ink in s.strokes) {
          ink.options.size = value!.toDouble();
          ink.markPolygonNeedsUpdating();
        }
      case .angle:
        if (!s.canRotate) return;
        before.apply(
          SelectionTransform(s.bounds.center, angle: value! * math.pi / 180),
        );
      case .correct:
        final ink = s.strokes.single;
        final pts = ink.positions;
        if (pts.length < 2) return _message(t.editor.fwSelection.noShape);
        final geometry =
            HoldRecognizer(page.renderBox!.getTransformTo(null).approxScale)
                .recognize(pts) ??
            (Stroke.followsLine(pts, .08)
                ? HoldGeometry(.line, [pts.first, pts.last])
                : null);
        if (geometry == null) return _message(t.editor.fwSelection.noShape);
        ink.setGeometry(geometry);
      case .flipX:
      case .flipY:
        if (s.images.isNotEmpty) return;
        before.apply(
          SelectionTransform(
            s.bounds.center,
            dx: action == .flipX ? -1 : 1,
            dy: action == .flipY ? -1 : 1,
          ),
        );
      case .front:
      case .back:
        _order(page, s, action == .front);
        return;
      case .ratio:
        final old = _keepRatio;
        void apply(bool v) => _keepRatio = v;
        _keepRatio = !old;
        history.recordChange(
          HistoricSelection(
            restore: () => apply(old),
            replay: () => apply(!old),
          ),
        );
        _setState();
        return;
      case .copy:
      case .cut:
        try {
          final copy = await _SelectionClip.copy(s);
          if (!mounted || select.selectResult != s || !select.doneSelecting)
            return;
          EditorState._clip = copy;
          if (action == .cut) {
            _deleteSelection(s);
            _leaveOrbit();
            select.unselect();
            _setState();
          }
          _message(t.editor.fwSelection.copied);
        } catch (e) {
          _message(t.editor.fwSelection.failed);
        }
        return;
      case .lock:
        final locked = !s.locked;
        for (final ink in s.strokes) {
          ink.locked = locked;
        }
        for (final image in s.images) {
          image.locked = locked;
        }
      case .group:
        final id = s.commonGroup != null
            ? null
            : DateTime.now().microsecondsSinceEpoch.toString();
        for (final ink in s.strokes) {
          ink.groupId = id;
        }
        for (final image in s.images) {
          image.groupId = id;
        }
      case .share:
        await _imageAction(
          s.pageIndex,
          Path()..addRect(s.bounds.inflate(4)),
          items: s,
        );
        return;
      case .points:
        final ink = s.strokes.single;
        _leaveOrbit();
        select.unselect();
        _shape = ink;
        _setState();
        return;
    }
    s.path = Path()..addRect(s.bounds.inflate(4));
    _commitSelection(before);
  }

  void _order(EditorPage page, SelectResult s, bool front) {
    final old = [...page.strokes], pictures = [...page.images];
    final layers = {for (final ink in old) ink: ink.layer};
    List<T> order<T>(List<T> all, List<T> chosen) {
      final selected = chosen.toSet();
      final rest = all.where((e) => !selected.contains(e));
      final moving = all.where(selected.contains);
      return front ? [...rest, ...moving] : [...moving, ...rest];
    }

    final next = order(old, s.strokes), photos = order(pictures, s.images);
    void apply(bool forward) {
      page.strokes
        ..clear()
        ..addAll(forward ? next : old);
      page.images
        ..clear()
        ..addAll(forward ? photos : pictures);
      if (s.strokes.isNotEmpty) {
        for (final (i, ink) in page.strokes.indexed) {
          ink.layer = forward ? i + 1 : layers[ink];
        }
      }
      page.redrawStrokes();
    }

    apply(true);
    history.recordChange(
      HistoricSelection(restore: () => apply(false), replay: () => apply(true)),
    );
    autosaveAfterDelay();
    _setState();
  }

  bool _offerPaste(PointerDownEvent event) {
    if (EditorState._clip == null ||
        coreInfo.readOnly ||
        _selectionPointer != null ||
        _shape != null ||
        (currentTool is! Pen && currentTool is! Select) ||
        Pen.currentStroke != null)
      return false;
    final index = onWhichPageIsFocalPoint(event.position);
    if (index == null) return false;
    final page = coreInfo.pages[index], box = page.renderBox!;
    final local = box.globalToLocal(event.position);
    final tolerance = 16 / box.getTransformTo(null).approxScale;
    if (page.strokes.any(
          (s) =>
              s.hitsInk(local, tolerance) || s.lowQualityPath.contains(local),
        ) ||
        page.images.any((i) => i.dstRect.contains(local)))
      return false;
    _selectionStart = event.position;
    _selectionPointer = event.pointer;
    _selectionStylus = event.kind == .stylus;
    // Do not hide the pen preview while waiting for a paste hold.
    _pasteTimer = Timer(kLongPressTimeout, () {
      _stopSelectionTimer();
      if (!mounted || !box.attached) return;
      _holdLine?.cancel();
      _consumedHold = Pen.currentStroke != null || currentTool is Select;
      Pen.currentStroke = null;
      DrawingRecorder.instance.cancel();
      _pasteAt = (index, local);
      page.redrawStrokes();
      _setState();
    });
    return true;
  }

  void _pasteSelection(int index, Offset at) {
    final clip = EditorState._clip;
    if (clip == null || coreInfo.readOnly || index >= coreInfo.pages.length)
      return;
    final page = coreInfo.pages[index];
    final delta = at - clip.center;
    final groups = <String, String>{};
    final strokes = [
      for (final ink in clip.strokes)
        ink.copy()
          ..page = page
          ..pageIndex = index
          ..groupId = _freshGroup(groups, ink.groupId)
          ..shift(delta),
    ];
    final images = [
      for (final data in clip.images)
        EditorImage.fromJson(
            data,
            inlineAssets: clip.assets,
            sbnPath: coreInfo.filePath,
            assetCache: coreInfo.assetCache,
          )
          ..id = coreInfo.nextImageId++
          ..pageIndex = index
          ..locked = false
          ..onDeleteImage = onDeleteImage
          ..onMoveImage = onMoveImage
          ..onMiscChange = autosaveAfterDelay,
    ];
    for (final image in images) {
      image.groupId = _freshGroup(groups, image.groupId);
      image.dstRect = image.dstRect.shift(delta);
    }
    _pasteAt = null;
    createPage(index);
    page.strokes.addAll(strokes);
    page.images.addAll(images);
    history.recordChange(HistoricAdd(strokes: strokes, images: images));
    currentTool = Select.currentSelect;
    final result = SelectResult(
      pageIndex: index,
      pageIndexStart: index,
      strokes: strokes,
      images: images,
      path: Path(),
    );
    result.path.addRect(result.bounds.inflate(4));
    Select.currentSelect
      ..selectResult = result
      ..doneSelecting = true;
    page.redrawStrokes();
    autosaveAfterDelay();
    _setState();
  }
}
