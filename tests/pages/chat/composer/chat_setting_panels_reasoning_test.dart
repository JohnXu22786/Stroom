import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:stroom/pages/chat/composer/chat_setting_panels.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/widgets/constrained_text.dart';

/// Helper to open a panel in a test environment.
Future<void> openPanel(WidgetTester tester) async {
  await tester.tap(find.text('Open'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  testWidgets(
    'localized reasoning sheet heading stays within its fixed icon row',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('de'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.8)),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return ElevatedButton(
                  onPressed: () {
                    showReasoningPanel(
                      context: context,
                      reasoningEnabled: false,
                      reasoningEffortEnabled: false,
                      reasoningParamSelections: const {},
                      reasoningParams: const [],
                      onReasoningToggle: (_) {},
                      onReasoningEffortToggle: (_) {},
                      onReasoningParamChanged: (_, _) {},
                    );
                  },
                  child: const Text('Open'),
                );
              },
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      final heading = find.byWidgetPredicate(
        (widget) =>
            widget is ConstrainedText &&
            widget.data == 'Einstellungen zum Denkprozess',
      );
      expect(heading, findsOneWidget);
      final headingWidget = tester.widget<ConstrainedText>(heading);
      final naturalText = TextPainter(
        text: TextSpan(text: headingWidget.data, style: headingWidget.style),
        textDirection: TextDirection.ltr,
        textScaler: const TextScaler.linear(1.8),
      )..layout();
      expect(naturalText.width, greaterThan(tester.getSize(heading).width));
      expect(tester.takeException(), isNull);
    },
  );

  group('ReasoningPanel with effort section', () {
    testWidgets(
      'reasoning panel shows effort section when effort param exists with isEffortParam=true',
      (tester) async {
        final reasoningParams = [
          ReasoningParam(
            paramName: 'reasoning_effort',
            isEffortParam: true,
            options: ['low', 'medium', 'high'],
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh', 'CN'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  return ElevatedButton(
                    onPressed: () {
                      showReasoningPanel(
                        context: context,
                        reasoningEnabled: true,
                        reasoningEffortEnabled: true,
                        reasoningParamSelections: {
                          'reasoning_effort': 'medium',
                        },
                        reasoningParams: reasoningParams,
                        onReasoningToggle: (_) {},
                        onReasoningEffortToggle: (_) {},
                        onReasoningParamChanged: (name, value) {},
                      );
                    },
                    child: const Text('Open'),
                  );
                },
              ),
            ),
          ),
        );

        await openPanel(tester);

        expect(find.text('推理设置'), findsOneWidget);
        expect(find.text('推理'), findsOneWidget);
        // Should show 推理力度 section
        expect(find.text('推理力度'), findsOneWidget);

        // Should show two Switches: one for 推理, one for 推理力度
        expect(find.byType(Switch), findsNWidgets(2));

        expect(find.byType(Slider), findsOneWidget);
        expect(find.text('medium'), findsOneWidget);
        expect(find.text('low'), findsNothing);
        expect(find.text('high'), findsNothing);
      },
    );

    testWidgets(
      'reasoning panel hides effort options when effort toggle is off',
      (tester) async {
        final reasoningParams = [
          ReasoningParam(
            paramName: 'reasoning_effort',
            isEffortParam: true,
            options: ['low', 'medium', 'high'],
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh', 'CN'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  return ElevatedButton(
                    onPressed: () {
                      showReasoningPanel(
                        context: context,
                        reasoningEnabled: true,
                        reasoningEffortEnabled: false,
                        reasoningParamSelections: {},
                        reasoningParams: reasoningParams,
                        onReasoningToggle: (_) {},
                        onReasoningEffortToggle: (_) {},
                        onReasoningParamChanged: (name, value) {},
                      );
                    },
                    child: const Text('Open'),
                  );
                },
              ),
            ),
          ),
        );

        await openPanel(tester);

        // Should still show the effort toggle
        expect(find.text('推理力度'), findsOneWidget);
        expect(find.byType(Switch), findsNWidgets(2));

        // But effort options should NOT be visible
        expect(find.text('low'), findsNothing);
        expect(find.text('medium'), findsNothing);
        expect(find.text('high'), findsNothing);

        final effortOptions = find.byKey(
          const ValueKey('reasoning-effort-options'),
        );
        await tester.tap(find.byType(Switch).last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        final expandingHeight = tester.getSize(effortOptions).height;
        expect(expandingHeight, greaterThan(0));
        await tester.pumpAndSettle();
        final expandedHeight = tester.getSize(effortOptions).height;
        expect(expandedHeight, greaterThan(expandingHeight));

        await tester.tap(find.byType(Switch).last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        final collapsingHeight = tester.getSize(effortOptions).height;
        expect(collapsingHeight, lessThan(expandedHeight));
        expect(collapsingHeight, greaterThan(0));
        await tester.pumpAndSettle();
        expect(tester.getSize(effortOptions).height, 0);
      },
    );

    testWidgets(
      'reasoning panel shows effort section disabled when no isEffortParam exists',
      (tester) async {
        final reasoningParams = [
          ReasoningParam(
            paramName: 'reasoning_effort',
            isEffortParam: false,
            options: ['low', 'medium', 'high'],
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh', 'CN'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  return ElevatedButton(
                    onPressed: () {
                      showReasoningPanel(
                        context: context,
                        reasoningEnabled: true,
                        reasoningEffortEnabled: false,
                        reasoningParamSelections: {
                          'reasoning_effort': 'medium',
                        },
                        reasoningParams: reasoningParams,
                        onReasoningToggle: (_) {},
                        onReasoningEffortToggle: (_) {},
                        onReasoningParamChanged: (name, value) {},
                      );
                    },
                    child: const Text('Open'),
                  );
                },
              ),
            ),
          ),
        );

        await openPanel(tester);

        expect(find.text('推理设置'), findsOneWidget);
        expect(find.text('推理'), findsOneWidget);
        // The extra parameter keeps its own switch beside the disabled effort
        // section.
        expect(find.byType(Switch), findsNWidgets(3));

        // The hint about no effort param should appear
        expect(find.textContaining('当前模型未配置推理力度参数'), findsOneWidget);
      },
    );

    testWidgets('tapping effort option calls onReasoningParamChanged', (
      tester,
    ) async {
      String? changedParamName;
      String? changedValue;
      final reasoningParams = [
        ReasoningParam(
          paramName: 'reasoning_effort',
          isEffortParam: true,
          options: ['low', 'medium', 'high'],
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return ElevatedButton(
                  onPressed: () {
                    showReasoningPanel(
                      context: context,
                      reasoningEnabled: true,
                      reasoningEffortEnabled: true,
                      reasoningParamSelections: {'reasoning_effort': 'low'},
                      reasoningParams: reasoningParams,
                      onReasoningToggle: (_) {},
                      onReasoningEffortToggle: (_) {},
                      onReasoningParamChanged: (name, value) {
                        changedParamName = name;
                        changedValue = value;
                      },
                    );
                  },
                  child: const Text('Open'),
                );
              },
            ),
          ),
        ),
      );

      await openPanel(tester);

      final slider = tester.widget<Slider>(find.byType(Slider));
      slider.onChanged!(2);
      await tester.pump();

      expect(changedParamName, 'reasoning_effort');
      expect(changedValue, 'high');
    });

    testWidgets('effort toggle callback fires when toggled', (tester) async {
      bool? toggledValue;
      final reasoningParams = [
        ReasoningParam(
          paramName: 'reasoning_effort',
          isEffortParam: true,
          options: ['low', 'medium', 'high'],
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return ElevatedButton(
                  onPressed: () {
                    showReasoningPanel(
                      context: context,
                      reasoningEnabled: true,
                      reasoningEffortEnabled: false,
                      reasoningParamSelections: {},
                      reasoningParams: reasoningParams,
                      onReasoningToggle: (_) {},
                      onReasoningEffortToggle: (value) {
                        toggledValue = value;
                      },
                      onReasoningParamChanged: (name, value) {},
                    );
                  },
                  child: const Text('Open'),
                );
              },
            ),
          ),
        ),
      );

      await openPanel(tester);

      // Find the second Switch (effort toggle) by locating them
      final switches = find.byType(Switch);
      expect(switches, findsNWidgets(2));

      // Tap the second toggle (effort toggle) — it's currently off, tap to turn on
      await tester.tap(switches.last);
      await tester.pump();

      expect(toggledValue, isTrue);
    });

    testWidgets('effort options hidden while both toggles are off', (
      tester,
    ) async {
      final reasoningParams = [
        ReasoningParam(
          paramName: 'reasoning_effort',
          isEffortParam: true,
          options: ['low', 'medium', 'high'],
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return ElevatedButton(
                  onPressed: () {
                    showReasoningPanel(
                      context: context,
                      reasoningEnabled: false,
                      reasoningEffortEnabled: false,
                      reasoningParamSelections: {},
                      reasoningParams: reasoningParams,
                      onReasoningToggle: (_) {},
                      onReasoningEffortToggle: (_) {},
                      onReasoningParamChanged: (name, value) {},
                    );
                  },
                  child: const Text('Open'),
                );
              },
            ),
          ),
        ),
      );

      await openPanel(tester);

      expect(find.text('推理设置'), findsOneWidget);
      expect(find.text('推理'), findsOneWidget);

      // The effort section is always visible (independent of the reasoning
      // toggle), but its options stay hidden while the effort toggle is off.
      expect(find.text('推理力度'), findsOneWidget);
      expect(find.text('low'), findsNothing);
      expect(find.text('medium'), findsNothing);
      expect(find.text('high'), findsNothing);
    });

    testWidgets(
      'reasoning panel shows disabled state when no reasoning params configured',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh', 'CN'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  return ElevatedButton(
                    onPressed: () {
                      showReasoningPanel(
                        context: context,
                        reasoningEnabled: true,
                        reasoningEffortEnabled: false,
                        reasoningParamSelections: {},
                        reasoningParams: const [],
                        onReasoningToggle: (_) {},
                        onReasoningEffortToggle: (_) {},
                        onReasoningParamChanged: (name, value) {},
                      );
                    },
                    child: const Text('Open'),
                  );
                },
              ),
            ),
          ),
        );

        await openPanel(tester);

        expect(find.text('推理设置'), findsOneWidget);

        // Both reasoning toggle (disabled) and effort section (disabled) switches exist
        expect(find.byType(Switch), findsNWidgets(2));

        // Should show some text indicating no params configured
        expect(find.textContaining('当前模型未配置推理参数'), findsOneWidget);
      },
    );

    testWidgets('slider preserves user-added effort order', (tester) async {
      final reasoningParams = [
        ReasoningParam(
          paramName: 'config.thinkingConfig.thinkingLevel',
          isEffortParam: true,
          options: ['max', 'medium', 'min'],
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return ElevatedButton(
                  onPressed: () {
                    showReasoningPanel(
                      context: context,
                      reasoningEnabled: true,
                      reasoningEffortEnabled: true,
                      reasoningParamSelections: {
                        'config.thinkingConfig.thinkingLevel': 'max',
                      },
                      reasoningParams: reasoningParams,
                      onReasoningToggle: (_) {},
                      onReasoningEffortToggle: (_) {},
                      onReasoningParamChanged: (name, value) {},
                    );
                  },
                  child: const Text('Open'),
                );
              },
            ),
          ),
        ),
      );

      await openPanel(tester);

      final slider = tester.widget<Slider>(find.byType(Slider));
      expect(slider.max, 2);
      final semantics = tester.widget<Semantics>(
        find.byWidgetPredicate(
          (widget) => widget is Semantics && widget.properties.slider == true,
        ),
      );
      // The endpoint ticks and thumb centers share one radius of inset.
      final control = find.byType(Slider);
      final theme = SliderTheme.of(tester.element(control));
      final box = tester.renderObject<RenderBox>(control);
      final travel = theme.trackShape!.getPreferredRect(
        parentBox: box,
        sliderTheme: theme.copyWith(
          padding: EdgeInsets.zero,
          overlayShape: const RoundSliderOverlayShape(),
        ),
      );
      expect(travel.left, 24);
      expect(travel.right, box.size.width - 24);
      expect(theme.trackShape!.isRounded, isFalse);
      expect(semantics.properties.value, 'max');
      expect(semantics.properties.increasedValue, 'medium');
      expect(semantics.properties.onIncrease, isNotNull);
    });

    testWidgets('effort label moves vertically with the selected option', (
      tester,
    ) async {
      final reasoningParams = [
        ReasoningParam(
          paramName: 'reasoning_effort',
          isEffortParam: true,
          options: ['low', 'medium', 'high'],
        ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showReasoningPanel(
                  context: context,
                  reasoningEnabled: true,
                  reasoningEffortEnabled: true,
                  reasoningParamSelections: const {
                    'reasoning_effort': 'medium',
                  },
                  reasoningParams: reasoningParams,
                  onReasoningToggle: (_) {},
                  onReasoningEffortToggle: (_) {},
                  onReasoningParamChanged: (_, _) {},
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await openPanel(tester);
      tester.widget<Slider>(find.byType(Slider)).onChanged!(2);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 105));

      final incoming = find.ancestor(
        of: find.text('high'),
        matching: find.byType(SlideTransition),
      );
      final outgoing = find.ancestor(
        of: find.text('medium'),
        matching: find.byType(SlideTransition),
      );
      expect(
        tester.getTopLeft(find.text('high')).dy,
        greaterThan(tester.getTopLeft(find.text('medium')).dy),
      );
      expect(
        tester.widget<SlideTransition>(incoming).position.value.dy,
        greaterThan(0),
      );
      expect(
        tester.widget<SlideTransition>(outgoing).position.value.dy,
        lessThan(0),
      );
      await tester.pumpAndSettle();
      final settled = find.ancestor(
        of: find.text('high'),
        matching: find.byType(SlideTransition),
      );
      expect(
        tester.widget<SlideTransition>(settled).position.value,
        Offset.zero,
      );
    });

    testWidgets('effort slider eases to a new option over 240ms', (
      tester,
    ) async {
      final reasoningParams = [
        ReasoningParam(
          paramName: 'reasoning_effort',
          isEffortParam: true,
          options: ['low', 'medium', 'high'],
        ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showReasoningPanel(
                  context: context,
                  reasoningEnabled: true,
                  reasoningEffortEnabled: true,
                  reasoningParamSelections: const {'reasoning_effort': 'low'},
                  reasoningParams: reasoningParams,
                  onReasoningToggle: (_) {},
                  onReasoningEffortToggle: (_) {},
                  onReasoningParamChanged: (_, _) {},
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await openPanel(tester);

      tester.widget<Slider>(find.byType(Slider)).onChanged!(2);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      final halfway = tester.widget<Slider>(find.byType(Slider)).value;
      expect(halfway, closeTo(1, .08));
      await tester.pump(const Duration(milliseconds: 120));
      expect(tester.widget<Slider>(find.byType(Slider)).value, 2);
    });

    testWidgets(
      'effort slider retargets a rapid reversal from its current position',
      (tester) async {
        final reasoningParams = [
          ReasoningParam(
            paramName: 'reasoning_effort',
            isEffortParam: true,
            options: ['low', 'medium', 'high'],
          ),
        ];
        await tester.pumpWidget(
          MaterialApp(
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => showReasoningPanel(
                    context: context,
                    reasoningEnabled: true,
                    reasoningEffortEnabled: true,
                    reasoningParamSelections: const {'reasoning_effort': 'low'},
                    reasoningParams: reasoningParams,
                    onReasoningToggle: (_) {},
                    onReasoningEffortToggle: (_) {},
                    onReasoningParamChanged: (_, _) {},
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await openPanel(tester);

        final slider = tester.widget<Slider>(find.byType(Slider));
        slider.onChanged!(2);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        final beforeReverse = tester.widget<Slider>(find.byType(Slider)).value;
        slider.onChanged!(0);
        await tester.pump();
        expect(
          tester.widget<Slider>(find.byType(Slider)).value,
          closeTo(beforeReverse, .01),
        );
      },
    );

    testWidgets('effort slider emits one selection change per ordinal', (
      tester,
    ) async {
      final changes = <String>[];
      final reasoningParams = [
        ReasoningParam(
          paramName: 'reasoning_effort',
          isEffortParam: true,
          options: ['low', 'medium', 'high'],
        ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showReasoningPanel(
                  context: context,
                  reasoningEnabled: true,
                  reasoningEffortEnabled: true,
                  reasoningParamSelections: const {'reasoning_effort': 'low'},
                  reasoningParams: reasoningParams,
                  onReasoningToggle: (_) {},
                  onReasoningEffortToggle: (_) {},
                  onReasoningParamChanged: (_, value) => changes.add(value),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await openPanel(tester);

      final slider = tester.widget<Slider>(find.byType(Slider));
      slider.onChanged!(.1);
      slider.onChanged!(.4);
      slider.onChanged!(.6);
      slider.onChanged!(.9);
      expect(changes, ['medium']);
    });

    testWidgets('effort slider tracks a pointer drag and snaps at release', (
      tester,
    ) async {
      final changes = <String>[];
      final reasoningParams = [
        ReasoningParam(
          paramName: 'reasoning_effort',
          isEffortParam: true,
          options: ['low', 'medium', 'high'],
        ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showReasoningPanel(
                  context: context,
                  reasoningEnabled: true,
                  reasoningEffortEnabled: true,
                  reasoningParamSelections: const {'reasoning_effort': 'low'},
                  reasoningParams: reasoningParams,
                  onReasoningToggle: (_) {},
                  onReasoningEffortToggle: (_) {},
                  onReasoningParamChanged: (_, value) => changes.add(value),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await openPanel(tester);

      final sliderRect = tester.getRect(find.byType(Slider));
      final centerY = sliderRect.center.dy;
      final gesture = await tester.startGesture(
        Offset(sliderRect.left + 24, centerY),
      );
      await gesture.moveTo(Offset(sliderRect.right - 24, centerY));
      await tester.pump();
      expect(
        tester.widget<Slider>(find.byType(Slider)).value,
        greaterThan(1.5),
      );
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.widget<Slider>(find.byType(Slider)).value, 2);
      expect(changes.last, 'high');
    });

    testWidgets('effort label changes immediately with reduced motion', (
      tester,
    ) async {
      final reasoningParams = [
        ReasoningParam(
          paramName: 'reasoning_effort',
          isEffortParam: true,
          options: ['low', 'medium', 'high'],
        ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showReasoningPanel(
                  context: context,
                  reasoningEnabled: true,
                  reasoningEffortEnabled: true,
                  reasoningParamSelections: const {
                    'reasoning_effort': 'medium',
                  },
                  reasoningParams: reasoningParams,
                  onReasoningToggle: (_) {},
                  onReasoningEffortToggle: (_) {},
                  onReasoningParamChanged: (_, _) {},
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await openPanel(tester);
      tester.widget<Slider>(find.byType(Slider)).onChanged!(2);
      await tester.pump();
      expect(tester.widget<Slider>(find.byType(Slider)).value, 2);
      expect(find.text('high'), findsOneWidget);
      expect(find.text('medium'), findsNothing);
      final transition = find.ancestor(
        of: find.text('high'),
        matching: find.byType(SlideTransition),
      );
      expect(
        tester.widget<SlideTransition>(transition).position.value,
        Offset.zero,
      );
    });

    testWidgets('shows non-effort params inline with reasoning settings', (
      tester,
    ) async {
      final reasoningParams = [
        ReasoningParam(
          paramName: 'thinking.type',
          isEffortParam: false,
          options: ['true', 'false'],
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return ElevatedButton(
                  onPressed: () {
                    showReasoningPanel(
                      context: context,
                      reasoningEnabled: true,
                      reasoningEffortEnabled: false,
                      reasoningParamSelections: {'thinking.type': 'true'},
                      reasoningParams: reasoningParams,
                      onReasoningToggle: (_) {},
                      onReasoningEffortToggle: (_) {},
                      onReasoningParamChanged: (name, value) {},
                    );
                  },
                  child: const Text('Open'),
                );
              },
            ),
          ),
        ),
      );

      await openPanel(tester);

      expect(find.text('thinking.type'), findsOneWidget);
      expect(find.text('true'), findsOneWidget);
      expect(find.text('false'), findsOneWidget);
      expect(find.text('自定义参数'), findsNothing);
    });
  });
}
