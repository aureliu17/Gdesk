import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Docked screen edge for [LinkDeskAnimatedToolbarDock].
enum LinkDeskDockEdge { top, bottom, left, right }

/// Computes the exact edge-anchored [Alignment] matching `remote_toolbar.dart`'s
/// outer `Align` so collapsing or expanding at ANY drag `fraction` (`0.0..1.0`)
/// produces `0.0px` snap/jump when the expanded pill leaves layout at `t == 1`.
Alignment dockAlignmentForEdge(LinkDeskDockEdge edge, double fraction) {
  final f = (fraction.clamp(0.0, 1.0) * 2.0) - 1.0;
  switch (edge) {
    case LinkDeskDockEdge.top:
      return Alignment(f, -1.0);
    case LinkDeskDockEdge.bottom:
      return Alignment(f, 1.0);
    case LinkDeskDockEdge.left:
      return Alignment(-1.0, f);
    case LinkDeskDockEdge.right:
      return Alignment(1.0, f);
  }
}

/// Apple macOS Dock / Trash Genie-inspired fluid suction transition between
/// the expanded floating glass toolbar pill and the slim edge indicator notch.
///
/// Key UX properties:
/// - **Exact fraction-synced anchor (`0.0px` snap)**: internal `Stack` and
///   suction transforms share `dockAlignmentForEdge(edge, fraction)` with the
///   outer `Align`. Dragging to far-left (`0.0`), far-right (`1.0`), or any
///   arbitrary offset collapses directly into that exact spot with zero flash.
/// - **Genie / Trash-suction feel**: elements inside the toolbar smoothly scale
///   down non-uniformly into the docked notch (`1.0 -> 0.18` along the bar
///   axis, `1.0 -> 0.34` into the bezel) with subtle 3D perspective tilt,
///   while the collapsed notch morphs seamlessly from the shrinking silhouette.
/// - **Zero idle GPU/hit-test bloat**: when settled expanded (`t == 0`), the
///   collapsed notch is `Offstage`; when settled collapsed (`t == 1`), the
///   expanded glass pill (and its `BackdropFilter`) is `Offstage`.
class LinkDeskAnimatedToolbarDock extends StatefulWidget {
  const LinkDeskAnimatedToolbarDock({
    super.key,
    required this.collapsed,
    required this.edge,
    required this.expandedChild,
    required this.collapsedChild,
    this.fraction = 0.5,
    this.expandDuration = const Duration(milliseconds: 360),
    this.collapseDuration = const Duration(milliseconds: 300),
    this.onAnimationSettled,
  });

  final bool collapsed;
  final LinkDeskDockEdge edge;
  final double fraction;
  final Widget expandedChild;
  final Widget collapsedChild;
  final Duration expandDuration;
  final Duration collapseDuration;
  final VoidCallback? onAnimationSettled;

  /// Apple fluid spring-out deceleration (lively takeoff, silky velvet settle).
  static const Curve expandCurve = Cubic(0.16, 1.0, 0.28, 1.0);

  /// Apple Genie / Trash suction curve (smooth anticipation -> swift tuck-in).
  static const Curve collapseCurve = Cubic(0.36, 0.0, 0.16, 1.0);

  @override
  State<LinkDeskAnimatedToolbarDock> createState() =>
      _LinkDeskAnimatedToolbarDockState();
}

class _LinkDeskAnimatedToolbarDockState
    extends State<LinkDeskAnimatedToolbarDock>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      value: widget.collapsed ? 1.0 : 0.0,
    )..addStatusListener(_handleStatus);
  }

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed ||
        status == AnimationStatus.dismissed) {
      widget.onAnimationSettled?.call();
    }
  }

  @override
  void didUpdateWidget(covariant LinkDeskAnimatedToolbarDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.collapsed != oldWidget.collapsed) {
      if (widget.collapsed) {
        _controller.animateTo(
          1.0,
          duration: widget.collapseDuration,
          curve: LinkDeskAnimatedToolbarDock.collapseCurve,
        );
      } else {
        _controller.animateTo(
          0.0,
          duration: widget.expandDuration,
          curve: LinkDeskAnimatedToolbarDock.expandCurve,
        );
      }
    }
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_handleStatus);
    _controller.dispose();
    super.dispose();
  }

  bool get _isHorizontal =>
      widget.edge == LinkDeskDockEdge.top ||
      widget.edge == LinkDeskDockEdge.bottom;

  /// Builds the Genie-inspired suction matrix: smooth non-uniform compression
  /// toward the edge notch + subtle 3D perspective fold into the screen bezel.
  Matrix4 _buildSuctionMatrix(double t) {
    final longScale = ui.lerpDouble(1.0, 0.18, t)!;
    final crossScale = ui.lerpDouble(1.0, 0.34, t)!;
    final scaleX = _isHorizontal ? longScale : crossScale;
    final scaleY = _isHorizontal ? crossScale : longScale;
    final tiltRad = 0.22 * t;

    final m = Matrix4.identity()..setEntry(3, 2, 0.0014);
    switch (widget.edge) {
      case LinkDeskDockEdge.top:
        m.translate(0.0, -6.0 * t);
        m.rotateX(-tiltRad);
        break;
      case LinkDeskDockEdge.bottom:
        m.translate(0.0, 6.0 * t);
        m.rotateX(tiltRad);
        break;
      case LinkDeskDockEdge.left:
        m.translate(-6.0 * t, 0.0);
        m.rotateY(tiltRad);
        break;
      case LinkDeskDockEdge.right:
        m.translate(6.0 * t, 0.0);
        m.rotateY(-tiltRad);
        break;
    }
    m.scale(scaleX, scaleY, 1.0);
    return m;
  }

  /// Builds the collapsed notch morph matrix: receives the shrinking pill
  /// silhouette from slightly wider (`1.55 -> 1.0`) and tucks cleanly into the
  /// bezel with zero lateral drift at `t == 1.0`.
  Matrix4 _buildNotchMorphMatrix(double handleT) {
    final easeOut = Curves.easeOutCubic.transform(handleT);
    final longScale = ui.lerpDouble(1.55, 1.0, easeOut)!;
    final crossScale = ui.lerpDouble(0.62, 1.0, easeOut)!;
    final scaleX = _isHorizontal ? longScale : crossScale;
    final scaleY = _isHorizontal ? crossScale : longScale;

    final m = Matrix4.identity();
    final bezelPull = 3.0 * (1.0 - easeOut);
    switch (widget.edge) {
      case LinkDeskDockEdge.top:
        m.translate(0.0, -bezelPull);
        break;
      case LinkDeskDockEdge.bottom:
        m.translate(0.0, bezelPull);
        break;
      case LinkDeskDockEdge.left:
        m.translate(-bezelPull, 0.0);
        break;
      case LinkDeskDockEdge.right:
        m.translate(bezelPull, 0.0);
        break;
    }
    m.scale(scaleX, scaleY, 1.0);
    return m;
  }

  @override
  Widget build(BuildContext context) {
    final anchor = dockAlignmentForEdge(widget.edge, widget.fraction);
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value.clamp(0.0, 1.0);

        // Keep toolbar elements crisp through the first half of shrinking so
        // the user genuinely sees every icon scale smoothly into the notch,
        // then dissolve seamlessly in the tail half (`0.52 -> 0.94`).
        final double expandedOpacity;
        if (t <= 0.52) {
          expandedOpacity = ui.lerpDouble(1.0, 0.86, t / 0.52)!;
        } else {
          final fadeT = ((t - 0.52) / 0.42).clamp(0.0, 1.0);
          expandedOpacity =
              ui.lerpDouble(0.86, 0.0, Curves.easeInQuad.transform(fadeT))!;
        }

        // Collapsed slim notch morphs smoothly in during the second half of
        // collapse (`0.46 -> 1.0`) directly at the exact `anchor` coordinates.
        final handleT = ((t - 0.46) / 0.54).clamp(0.0, 1.0);
        final handleOpacity = Curves.easeOutCubic.transform(handleT);

        return Stack(
          alignment: anchor,
          clipBehavior: Clip.none,
          children: [
            Offstage(
              offstage: t >= 1.0,
              child: IgnorePointer(
                ignoring: t > 0.15,
                child: Transform(
                  alignment: anchor,
                  transform: _buildSuctionMatrix(t),
                  child: Opacity(
                    opacity: expandedOpacity.clamp(0.0, 1.0),
                    child: widget.expandedChild,
                  ),
                ),
              ),
            ),
            Offstage(
              offstage: t <= 0.0,
              child: IgnorePointer(
                ignoring: t < 0.72,
                child: Transform(
                  alignment: anchor,
                  transform: _buildNotchMorphMatrix(handleT),
                  child: Opacity(
                    opacity: handleOpacity.clamp(0.0, 1.0),
                    child: widget.collapsedChild,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
