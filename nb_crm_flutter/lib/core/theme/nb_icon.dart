import 'package:flutter/material.dart';

/// Material icon painted from the full bundled `CRMIcons` font.
///
/// Flutter web subsets the built-in `MaterialIcons` family, so Chat/Meet and
/// other glyphs become missing characters (Noto fallback errors). `CRMIcons`
/// is the same official Material icon file, registered as a normal asset
/// font that is not tree-shaken.
///
/// Glyphs are painted as text. Constructing a new [IconData] at runtime
/// blocks release icon tree-shaking.
class NbIcon extends StatelessWidget {
  const NbIcon(
    this.icon, {
    super.key,
    this.size,
    this.color,
    this.semanticLabel,
    this.textDirection,
    this.shadows,
    this.applyTextScaling,
  });

  static const fontFamily = 'CRMIcons';

  final IconData icon;
  final double? size;
  final Color? color;
  final String? semanticLabel;
  final TextDirection? textDirection;
  final List<Shadow>? shadows;
  final bool? applyTextScaling;

  bool get _usesMaterialFont {
    final family = icon.fontFamily;
    return family == null || family == 'MaterialIcons' || family == fontFamily;
  }

  @override
  Widget build(BuildContext context) {
    if (!_usesMaterialFont) {
      return Icon(
        icon,
        size: size,
        color: color,
        semanticLabel: semanticLabel,
        textDirection: textDirection,
        shadows: shadows,
        applyTextScaling: applyTextScaling,
      );
    }

    assert(textDirection != null || debugCheckHasDirectionality(context));
    final resolvedDirection = textDirection ?? Directionality.of(context);
    final iconTheme = IconTheme.of(context);
    final scaleText = applyTextScaling ?? iconTheme.applyTextScaling ?? false;
    final tentativeIconSize = size ?? iconTheme.size ?? kDefaultFontSize;
    final iconSize = scaleText
        ? MediaQuery.textScalerOf(context).scale(tentativeIconSize)
        : tentativeIconSize;

    final iconOpacity = iconTheme.opacity ?? 1.0;
    var iconColor = color ?? iconTheme.color ?? const Color(0xFF000000);
    if (iconOpacity != 1.0) {
      iconColor = iconColor.withValues(alpha: iconColor.a * iconOpacity);
    }

    Widget glyph = RichText(
      overflow: TextOverflow.visible,
      textDirection: resolvedDirection,
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          inherit: false,
          color: iconColor,
          fontSize: iconSize,
          fontFamily: fontFamily,
          shadows: shadows ?? iconTheme.shadows,
          height: 1.0,
          leadingDistribution: TextLeadingDistribution.even,
        ),
      ),
    );

    if (icon.matchTextDirection && resolvedDirection == TextDirection.rtl) {
      glyph = Transform(
        transform: Matrix4.identity()..scaleByDouble(-1.0, 1.0, 1.0, 1),
        alignment: Alignment.center,
        transformHitTests: false,
        child: glyph,
      );
    }

    return Semantics(
      label: semanticLabel,
      child: ExcludeSemantics(
        child: SizedBox(
          width: iconSize,
          height: iconSize,
          child: Center(child: glyph),
        ),
      ),
    );
  }
}
