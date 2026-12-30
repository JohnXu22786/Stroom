import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/pages/chat_page.dart';

const _fadeMaskKey = ValueKey<String>('chat-jump-summary-fade-mask');
const _earlyWrapKey = ValueKey<String>('early-wrap-summary');
const _plainTextKey = ValueKey<String>('plain-summary-baseline');
const _longUrlKey = ValueKey<String>('long-url-summary');
const _wideGlyphKey = ValueKey<String>('wide-glyph-summary');
const _rtlSummaryKey = ValueKey<String>('rtl-summary');
const _plainRtlKey = ValueKey<String>('plain-rtl-summary-baseline');
const _textOverridesKey = ValueKey<String>('text-overrides-summary');
const _heightBehaviorKey = ValueKey<String>('height-behavior-summary');
const _exactFitKey = ValueKey<String>('exact-fit-summary');
const _sceneBoundaryKey = ValueKey<String>('jump-summary-test-scene');
const _surfaceColor = Color(0xff20aa55);

void main() {
  testWidgets(
    'jump summaries fade the actual final line and leave exact fits alone',
    (tester) async {
      const earlyText =
          'first visible line\nshort final visible MMMM\ncontent past the limit';
      const exactText = 'this summary fits exactly';
      final longUrl = 'https://example.invalid/${List.filled(80, 'a').join()}';

      await tester.pumpWidget(
        RepaintBoundary(
          key: _sceneBoundaryKey,
          child: MaterialApp(
            home: Scaffold(
              backgroundColor: _surfaceColor,
              body: Builder(
                builder: (context) {
                  final exactPainter = TextPainter(
                    text: TextSpan(
                      text: exactText,
                      style: DefaultTextStyle.of(context).style,
                    ),
                    textDirection: Directionality.of(context),
                    textScaler: MediaQuery.textScalerOf(context),
                    locale: Localizations.maybeLocaleOf(context),
                  )..layout();
                  final exactWidth = exactPainter.width;
                  exactPainter.dispose();
                  final glyphPainter = TextPainter(
                    text: TextSpan(
                      text: 'W',
                      style: DefaultTextStyle.of(context).style,
                    ),
                    textDirection: Directionality.of(context),
                    textScaler: MediaQuery.textScalerOf(context),
                    locale: Localizations.maybeLocaleOf(context),
                  )..layout();
                  final glyphWidth = glyphPainter.width;
                  glyphPainter.dispose();
                  final overriddenMediaQuery = MediaQuery.of(context)
                      .copyWith(boldText: true)
                      .applyTextStyleOverrides(
                        lineHeightScaleFactorOverride: 1.2,
                        letterSpacingOverride: 1.1,
                        wordSpacingOverride: 2.2,
                        paragraphSpacingOverride: null,
                      );

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 240,
                        child: ChatJumpSummary(
                          earlyText,
                          key: _earlyWrapKey,
                          maxLines: 2,
                        ),
                      ),
                      SizedBox(
                        width: 240,
                        child: Text(
                          earlyText,
                          key: _plainTextKey,
                          maxLines: 2,
                          softWrap: true,
                          overflow: TextOverflow.clip,
                        ),
                      ),
                      Directionality(
                        textDirection: TextDirection.rtl,
                        child: SizedBox(
                          width: 240,
                          child: ChatJumpSummary(
                            earlyText,
                            key: _rtlSummaryKey,
                            maxLines: 2,
                          ),
                        ),
                      ),
                      Directionality(
                        textDirection: TextDirection.rtl,
                        child: SizedBox(
                          width: 240,
                          child: Text(
                            earlyText,
                            key: _plainRtlKey,
                            maxLines: 2,
                            softWrap: true,
                            overflow: TextOverflow.clip,
                          ),
                        ),
                      ),
                      MediaQuery(
                        data: overriddenMediaQuery,
                        child: SizedBox(
                          width: 240,
                          child: ChatJumpSummary(
                            earlyText,
                            key: _textOverridesKey,
                            maxLines: 2,
                          ),
                        ),
                      ),
                      DefaultTextHeightBehavior(
                        textHeightBehavior: const TextHeightBehavior(
                          applyHeightToFirstAscent: false,
                          applyHeightToLastDescent: false,
                        ),
                        child: SizedBox(
                          width: 240,
                          child: ChatJumpSummary(
                            earlyText,
                            key: _heightBehaviorKey,
                            maxLines: 2,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 240,
                        child: ChatJumpSummary(
                          longUrl,
                          key: _longUrlKey,
                          maxLines: 1,
                        ),
                      ),
                      SizedBox(
                        width: glyphWidth - 0.25,
                        child: ChatJumpSummary(
                          'W',
                          key: _wideGlyphKey,
                          maxLines: 1,
                        ),
                      ),
                      SizedBox(
                        width: exactWidth,
                        child: ChatJumpSummary(exactText, key: _exactFitKey),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );

      Rect fadeRectFor(Key summaryKey) {
        final mask = find.descendant(
          of: find.byKey(summaryKey),
          matching: find.byKey(_fadeMaskKey),
        );
        expect(mask, findsOneWidget);
        return tester.getRect(mask);
      }

      ({Rect textRect, LineMetrics lastLine, double width}) lineFor(
        Key summaryKey,
        String text,
      ) {
        final textFinder = find.descendant(
          of: find.byKey(summaryKey),
          matching: find.text(text),
        );
        final paragraph = tester.renderObject<RenderParagraph>(textFinder);
        final painter = TextPainter(
          text: paragraph.text,
          textDirection: paragraph.textDirection,
          textAlign: paragraph.textAlign,
          textScaler: paragraph.textScaler,
          locale: paragraph.locale,
          maxLines: paragraph.maxLines,
          textWidthBasis: paragraph.textWidthBasis,
          textHeightBehavior: paragraph.textHeightBehavior,
        )..layout(maxWidth: paragraph.size.width);
        final line = painter.computeLineMetrics().last;
        expect(
          paragraph.didExceedMaxLines || line.width > paragraph.size.width,
          isTrue,
        );
        final width = line.width.clamp(0.0, 30.0);
        final result = (
          textRect: tester.getRect(textFinder),
          lastLine: line,
          width: width,
        );
        painter.dispose();
        return result;
      }

      int surfaceContrast(Color color) {
        final value = color.toARGB32();
        final surface = _surfaceColor.toARGB32();
        return (((value >> 16) & 0xff) - ((surface >> 16) & 0xff)).abs() +
            (((value >> 8) & 0xff) - ((surface >> 8) & 0xff)).abs() +
            ((value & 0xff) - (surface & 0xff)).abs();
      }

      Color pixelAt(ui.Image image, ByteData pixels, Offset point) {
        final x = point.dx.floor();
        final y = point.dy.floor();
        final offset = (y * image.width + x) * 4;
        return Color.fromARGB(
          pixels.getUint8(offset + 3),
          pixels.getUint8(offset),
          pixels.getUint8(offset + 1),
          pixels.getUint8(offset + 2),
        );
      }

      ({Offset localPoint, int contrast}) strongestInkFor(
        Key textKey,
        double localLeft,
        double localRight,
        LineMetrics line,
        ui.Image image,
        ByteData pixels,
      ) {
        final textFinder = find.byKey(textKey);
        final textRect = tester.getRect(textFinder);
        var bestContrast = 0;
        var bestPoint = Offset.zero;
        final lineTop = line.baseline - line.ascent;
        final lineBottom = lineTop + line.height;
        for (var y = lineTop.floor(); y < lineBottom.ceil(); y++) {
          for (var x = localLeft.floor(); x < localRight.ceil(); x++) {
            final point = Offset(x + 0.5, y + 0.5);
            final contrast = surfaceContrast(
              pixelAt(image, pixels, textRect.topLeft + point),
            );
            if (contrast > bestContrast) {
              bestContrast = contrast;
              bestPoint = point;
            }
          }
        }
        return (localPoint: bestPoint, contrast: bestContrast);
      }

      int fadedContrastFor(
        Key summaryKey,
        Offset localPoint,
        ui.Image image,
        ByteData pixels,
      ) {
        final textFinder = find.descendant(
          of: find.byKey(summaryKey),
          matching: find.text(earlyText),
        );
        final textRect = tester.getRect(textFinder);
        return surfaceContrast(
          pixelAt(image, pixels, textRect.topLeft + localPoint),
        );
      }

      void expectFadeDirection({
        required Key baselineKey,
        required Key summaryKey,
        required Rect fadeRect,
        required LineMetrics line,
        required TextDirection direction,
        required ui.Image image,
        required ByteData pixels,
      }) {
        final baselineRect = tester.getRect(find.byKey(baselineKey));
        final fadeLeft = fadeRect.left - baselineRect.left;
        final fadeRight = fadeRect.right - baselineRect.left;
        final bandWidth = fadeRect.width * 0.35;
        final readableLeft = direction == TextDirection.ltr
            ? fadeLeft
            : fadeRight - bandWidth;
        final transparentLeft = direction == TextDirection.ltr
            ? fadeRight - bandWidth
            : fadeLeft;
        final readableInk = strongestInkFor(
          baselineKey,
          readableLeft,
          readableLeft + bandWidth,
          line,
          image,
          pixels,
        );
        final transparentInk = strongestInkFor(
          baselineKey,
          transparentLeft,
          transparentLeft + bandWidth,
          line,
          image,
          pixels,
        );
        expect(readableInk.contrast, greaterThan(0));
        expect(transparentInk.contrast, greaterThan(0));
        final fadedReadable = fadedContrastFor(
          summaryKey,
          readableInk.localPoint,
          image,
          pixels,
        );
        final fadedTransparent = fadedContrastFor(
          summaryKey,
          transparentInk.localPoint,
          image,
          pixels,
        );
        expect(
          fadedReadable * transparentInk.contrast,
          greaterThan(fadedTransparent * readableInk.contrast),
        );
      }

      final ltr = lineFor(_earlyWrapKey, earlyText);
      final ltrFade = fadeRectFor(_earlyWrapKey);
      expect(ltr.lastLine.width, lessThan(240));
      expect(ltrFade.width, closeTo(ltr.width, 0.5));
      expect(
        ltrFade.right,
        closeTo(
          ltr.textRect.left + ltr.lastLine.left + ltr.lastLine.width,
          0.5,
        ),
      );
      expect(
        ltrFade.top,
        closeTo(
          ltr.textRect.top + ltr.lastLine.baseline - ltr.lastLine.ascent,
          0.5,
        ),
      );
      expect(ltrFade.top, greaterThan(ltr.textRect.top));

      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(_sceneBoundaryKey),
      );
      final capture = await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 1);
        final pixels = await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        return (image, pixels!);
      });
      final (image, pixels) = capture!;
      final x = ltrFade.right.floor() - 1;
      final y = ltrFade.bottom.floor() - 1;
      final offset = (y * image.width + x) * 4;
      expect(
        Color.fromARGB(
          pixels.getUint8(offset + 3),
          pixels.getUint8(offset),
          pixels.getUint8(offset + 1),
          pixels.getUint8(offset + 2),
        ),
        _surfaceColor,
      );

      expectFadeDirection(
        baselineKey: _plainTextKey,
        summaryKey: _earlyWrapKey,
        fadeRect: ltrFade,
        line: ltr.lastLine,
        direction: TextDirection.ltr,
        image: image,
        pixels: pixels,
      );
      image.dispose();

      final long = lineFor(_longUrlKey, longUrl);
      final longFade = fadeRectFor(_longUrlKey);
      expect(long.lastLine.width, lessThan(long.textRect.width));
      expect(longFade.width, closeTo(long.width, 0.5));
      expect(
        longFade.right,
        closeTo(
          long.textRect.left + long.lastLine.left + long.lastLine.width,
          0.5,
        ),
      );

      final wideGlyph = lineFor(_wideGlyphKey, 'W');
      final wideGlyphFade = fadeRectFor(_wideGlyphKey);
      expect(wideGlyph.lastLine.width, greaterThan(wideGlyph.textRect.width));
      expect(
        wideGlyph.lastLine.width - wideGlyph.textRect.width,
        greaterThan(0),
      );
      expect(
        wideGlyph.lastLine.width - wideGlyph.textRect.width,
        lessThan(0.5),
      );
      expect(
        tester
            .renderObject<RenderParagraph>(
              find.descendant(
                of: find.byKey(_wideGlyphKey),
                matching: find.text('W'),
              ),
            )
            .didExceedMaxLines,
        isFalse,
      );
      expect(wideGlyphFade.width, closeTo(wideGlyph.textRect.width, 0.5));
      expect(wideGlyphFade.right, closeTo(wideGlyph.textRect.right, 0.5));

      final rtl = lineFor(_rtlSummaryKey, earlyText);
      final rtlFade = fadeRectFor(_rtlSummaryKey);
      expect(rtlFade.width, closeTo(rtl.width, 0.5));
      expect(rtlFade.left, closeTo(rtl.textRect.left + rtl.lastLine.left, 0.5));
      expectFadeDirection(
        baselineKey: _plainRtlKey,
        summaryKey: _rtlSummaryKey,
        fadeRect: rtlFade,
        line: rtl.lastLine,
        direction: TextDirection.rtl,
        image: image,
        pixels: pixels,
      );

      final overridden = lineFor(_textOverridesKey, earlyText);
      final overriddenFade = fadeRectFor(_textOverridesKey);
      final overriddenRight =
          (overridden.lastLine.left + overridden.lastLine.width)
              .clamp(0.0, overridden.textRect.width)
              .toDouble();
      expect(
        overriddenFade.right,
        closeTo(overridden.textRect.left + overriddenRight, 0.5),
      );
      expect(
        overriddenFade.top,
        closeTo(
          overridden.textRect.top +
              overridden.lastLine.baseline -
              overridden.lastLine.ascent,
          0.5,
        ),
      );

      final heightBehavior = lineFor(_heightBehaviorKey, earlyText);
      final heightBehaviorFade = fadeRectFor(_heightBehaviorKey);
      expect(
        heightBehaviorFade.top,
        closeTo(
          heightBehavior.textRect.top +
              heightBehavior.lastLine.baseline -
              heightBehavior.lastLine.ascent,
          0.5,
        ),
      );

      final exactFinder = find.descendant(
        of: find.byKey(_exactFitKey),
        matching: find.text(exactText),
      );
      final exactParagraph = tester.renderObject<RenderParagraph>(exactFinder);
      expect(exactParagraph.didExceedMaxLines, isFalse);
      expect(
        find.descendant(
          of: find.byKey(_exactFitKey),
          matching: find.byKey(_fadeMaskKey),
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
