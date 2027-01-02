import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cleaning_tracker/main.dart';
import 'package:cleaning_tracker/database_service.dart';
import 'package:cleaning_tracker/log_history_page.dart';
import 'package:cleaning_tracker/models.dart';
import 'package:cleaning_tracker/privacy_policy_page.dart';
import 'package:cleaning_tracker/settings_tab.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    DashboardScreen.testingMode = true;
    DatabaseService.testingMode = true;
    LogHistoryPage.testingMode = true;
    PrivacyPolicyPage.testingMode = true;
    final now = DateTime.now();
    DatabaseService.mockTasks = [
      Task(
        id: 1,
        title: 'WASH DISHES',
        interval: 'DAILY',
        lastCompleted: now.subtract(const Duration(hours: 4)),
        category: 'KITCHEN',
      ),
      Task(
        id: 2,
        title: 'CLEAN SHOWER',
        interval: 'WEEKLY',
        lastCompleted: now.subtract(const Duration(days: 8)),
        category: 'BATHROOM',
      ),
      Task(
        id: 3,
        title: 'WASH BED SHEETS',
        interval: '2 WEEKS',
        lastCompleted: now.subtract(const Duration(days: 3)),
        category: 'BEDROOM',
      ),
    ];
  });

  tearDown(() {
    DatabaseService.mockTasks = null;
    themeNotifier.value = ThemeMode.light;
  });

  /// Runs [body] with the semantics tree enabled and guarantees the handle is
  /// released. The handle is disposed in `finally` because flutter_test
  /// verifies outstanding handles before `addTearDown` callbacks run; the
  /// teardown registration remains as an idempotent safety net.
  Future<void> withSemantics(
    WidgetTester tester,
    Future<void> Function() body,
  ) async {
    final handle = tester.ensureSemantics();
    var disposed = false;
    void disposeHandle() {
      if (disposed) return;
      disposed = true;
      handle.dispose();
    }

    addTearDown(disposeHandle);
    try {
      await body();
    } finally {
      disposeHandle();
    }
  }

  /// Applies the requested viewport/text-scale for one test and registers a
  /// teardown that restores the binding defaults.
  void configureView(
    WidgetTester tester, {
    required Size size,
    required double textScale,
  }) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
  }

  /// Captures the golden (only while `--update-goldens` is active), then runs
  /// the overflow and accessibility guidelines for the current screen.
  Future<void> captureAndAudit(
    WidgetTester tester, {
    required String name,
  }) async {
    await tester.pumpAndSettle();

    // Goldens are captured before guideline assertions so a failing guideline
    // still leaves a rendered image behind for review.
    if (autoUpdateGoldenFiles) {
      await expectLater(
        find.byType(CleaningTrackerApp),
        matchesGoldenFile('goldens/ui_ux_audit_$name.png'),
      );
    }

    expect(tester.takeException(), isNull);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
  }

  /// WCAG 2.2 relative luminance of an sRGB [color].
  double relativeLuminance(Color color) {
    double linearize(double channel) => channel <= 0.03928
        ? channel / 12.92
        : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();
    return 0.2126 * linearize(color.r) +
        0.7152 * linearize(color.g) +
        0.0722 * linearize(color.b);
  }

  /// WCAG 2.2 contrast ratio between two opaque sRGB colors.
  double contrastRatio(Color a, Color b) {
    final lighter = math.max(relativeLuminance(a), relativeLuminance(b));
    final darker = math.min(relativeLuminance(a), relativeLuminance(b));
    return (lighter + 0.05) / (darker + 0.05);
  }

  testWidgets('room theme text meets WCAG 2.2 AA contrast (light & dark)', (
    WidgetTester tester,
  ) async {
    final now = DateTime.now();
    var nextId = 1;
    final tasks = <Task>[];
    for (var i = 0; i < roomThemes.length; i++) {
      final rt = roomThemes[i];
      for (var j = 0; j <= i; j++) {
        tasks.add(
          Task(
            id: nextId++,
            title: '${rt.name.toUpperCase()} TASK ${j + 1}',
            interval: 'DAILY',
            lastCompleted: now,
            category: rt.categoryKey,
          ),
        );
      }
    }
    DatabaseService.mockTasks = tasks;

    for (final themeMode in [ThemeMode.light, ThemeMode.dark]) {
      await withSemantics(tester, () async {
        configureView(tester, size: const Size(390, 2400), textScale: 1.0);
        themeNotifier.value = themeMode;
        await tester.pumpWidget(const CleaningTrackerApp());
        await tester.pumpAndSettle();

        final isDark = themeMode == ThemeMode.dark;
        final modeLabel = isDark ? 'dark' : 'light';
        final cardBg = isDark ? const Color(0xFF1E211A) : Colors.white;

        // Rooms tab: room header titles and count pills for all 5 rooms.
        await tester.tap(find.byIcon(Icons.grid_view_outlined));
        await tester.pumpAndSettle();

        for (var i = 0; i < roomThemes.length; i++) {
          final rt = roomThemes[i];
          final headerBg = Color.alphaBlend(rt.tint(isDark), cardBg);

          final titleFinder = find.text(rt.name);
          expect(
            titleFinder,
            findsOneWidget,
            reason: '${rt.name} header should be visible on the Rooms tab.',
          );
          final titleColor = tester.widget<Text>(titleFinder).style!.color!;
          expect(titleColor, rt.textAccent(isDark));
          expect(
            contrastRatio(titleColor, headerBg),
            greaterThanOrEqualTo(4.5),
            reason:
                '${rt.name} ($modeLabel) header title must meet WCAG 2.2 AA '
                '4.5:1 contrast against its tinted header.',
          );

          final count = i + 1;
          final pillLabel = '$count task${count == 1 ? '' : 's'}';
          final pillFinder = find.text(pillLabel);
          expect(
            pillFinder,
            findsOneWidget,
            reason: '${rt.name} count pill should show "$pillLabel".',
          );
          final pillColor = tester.widget<Text>(pillFinder).style!.color!;
          final pillBg = Color.alphaBlend(
            rt.accent(isDark).withValues(alpha: 0.15),
            headerBg,
          );
          expect(pillColor, rt.textAccent(isDark));
          expect(
            contrastRatio(pillColor, pillBg),
            greaterThanOrEqualTo(4.5),
            reason:
                '${rt.name} ($modeLabel) count pill text must meet WCAG 2.2 AA '
                '4.5:1 contrast against its tinted pill background.',
          );
        }

        // Stats tab: room breakdown on-track label for all 5 rooms.
        await tester.tap(find.byIcon(Icons.bar_chart_outlined));
        await tester.pumpAndSettle();

        for (var i = 0; i < roomThemes.length; i++) {
          final rt = roomThemes[i];
          final count = i + 1;
          final statusLabel = '$count/$count on track (100%)';
          final statusFinder = find.text(statusLabel);
          expect(
            statusFinder,
            findsOneWidget,
            reason: '${rt.name} stats breakdown row should render.',
          );
          final statusColor = tester.widget<Text>(statusFinder).style!.color!;
          expect(statusColor, rt.textAccent(isDark));
          expect(
            contrastRatio(statusColor, cardBg),
            greaterThanOrEqualTo(4.5),
            reason:
                '${rt.name} ($modeLabel) stats breakdown text must meet '
                'WCAG 2.2 AA 4.5:1 contrast against the card.',
          );
        }
      });
    }
  });

  /// Asserts every visible [ChoiceChip] uses a white checkmark and that each
  /// selected chip's checkmark reaches >= 4.5:1 contrast against its selected
  /// fill, so the checkmark stays legible next to the white selected label in
  /// both light and dark themes.
  void expectChoiceChipCheckmarkContrast(
    WidgetTester tester, {
    required String screen,
    int minSelectedChips = 1,
  }) {
    final viewRect =
        Offset.zero & (tester.view.physicalSize / tester.view.devicePixelRatio);
    var visibleChips = 0;
    var selectedChips = 0;

    for (final element in find.byType(ChoiceChip).evaluate()) {
      final chip = element.widget as ChoiceChip;
      final renderBox = element.renderObject! as RenderBox;
      final chipRect = renderBox.localToGlobal(Offset.zero) & renderBox.size;
      if (!chipRect.overlaps(viewRect)) continue;

      visibleChips++;
      final label = chip.label is Text ? (chip.label as Text).data : null;
      final description = '$screen ChoiceChip "${label ?? '<custom label>'}"';

      expect(
        chip.checkmarkColor,
        Colors.white,
        reason:
            '$description must use a white checkmark to match its white '
            'selected label.',
      );

      if (!chip.selected) continue;
      selectedChips++;

      final selectedColor = chip.selectedColor;
      expect(
        selectedColor,
        isNotNull,
        reason: '$description must set a selectedColor.',
      );
      expect(
        contrastRatio(Colors.white, selectedColor!),
        greaterThanOrEqualTo(4.5),
        reason:
            '$description white checkmark contrast against $selectedColor '
            'must be >= 4.5:1 (WCAG 2.2 AA).',
      );
    }

    expect(
      visibleChips,
      greaterThan(0),
      reason: '$screen should render visible ChoiceChips.',
    );
    expect(
      selectedChips,
      greaterThanOrEqualTo(minSelectedChips),
      reason:
          '$screen should show at least $minSelectedChips selected '
          'ChoiceChip(s) so the checkmark is actually exercised.',
    );
  }

  /// Asserts that the ring gauge's inner labels stay inside the painted ring
  /// with at least 4px of radial clearance from the stroke's inner edge.
  void expectRingLabelsInsideInnerCircle(WidgetTester tester) {
    final ringFinder = find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter is RingGaugePainter,
    );
    expect(ringFinder, findsOneWidget);

    final painter =
        tester.widget<CustomPaint>(ringFinder).painter! as RingGaugePainter;
    final ringRect = tester.getRect(ringFinder);
    final center = ringRect.center;

    // The painter centers the stroke on (width - strokeWidth) / 2, so the
    // stroke's inner edge sits strokeWidth / 2 inside that radius.
    final strokeRadius = (ringRect.width - painter.strokeWidth) / 2;
    final innerRadius = strokeRadius - painter.strokeWidth / 2;
    const minClearance = 4.0;

    final labelFinders = <Finder>[
      find.descendant(of: ringFinder, matching: find.byType(FittedBox)),
      find.descendant(of: ringFinder, matching: find.textContaining('%')),
      find.descendant(of: ringFinder, matching: find.text('Cleanliness')),
    ];

    for (final finder in labelFinders) {
      expect(finder, findsWidgets);
      for (final element in finder.evaluate()) {
        final box = element.renderObject! as RenderBox;
        final rect = MatrixUtils.transformRect(
          box.getTransformTo(null),
          Offset.zero & box.size,
        );
        for (final corner in [
          rect.topLeft,
          rect.topRight,
          rect.bottomLeft,
          rect.bottomRight,
        ]) {
          final distance = (corner - center).distance;
          expect(
            distance,
            lessThanOrEqualTo(innerRadius - minClearance),
            reason:
                'Ring label corner $corner is ${distance.toStringAsFixed(1)}px '
                'from the ring centre; it must stay at least '
                '${minClearance}px inside the '
                '${innerRadius.toStringAsFixed(1)}px inner radius.',
          );
        }
      }
    }
  }

  Future<void> renderVariant(
    WidgetTester tester, {
    required String variantName,
    required Size size,
    required double textScale,
    required ThemeMode themeMode,
  }) async {
    configureView(tester, size: size, textScale: textScale);

    themeNotifier.value = themeMode;

    await tester.pumpWidget(const CleaningTrackerApp());
    await captureAndAudit(tester, name: variantName);
  }

  testWidgets('phone_light (390x844 @ 1.0x)', (WidgetTester tester) async {
    await withSemantics(tester, () async {
      await renderVariant(
        tester,
        variantName: 'phone_light',
        size: const Size(390, 844),
        textScale: 1.0,
        themeMode: ThemeMode.light,
      );
    });
  });

  testWidgets('phone_dark (390x844 @ 1.0x)', (WidgetTester tester) async {
    await withSemantics(tester, () async {
      await renderVariant(
        tester,
        variantName: 'phone_dark',
        size: const Size(390, 844),
        textScale: 1.0,
        themeMode: ThemeMode.dark,
      );
    });
  });

  testWidgets('small_large_font (320x568 @ 1.6x)', (WidgetTester tester) async {
    await withSemantics(tester, () async {
      await renderVariant(
        tester,
        variantName: 'small_large_font',
        size: const Size(320, 568),
        textScale: 1.6,
        themeMode: ThemeMode.light,
      );

      final viewport =
          Offset.zero &
          (tester.view.physicalSize / tester.view.devicePixelRatio);
      final cardFinder = find.ancestor(
        of: find.text('CLEAN SHOWER'),
        matching: find.byType(InkWell),
      );
      expect(cardFinder, findsWidgets);
      final cardRect = tester.getRect(cardFinder.first);

      for (final label in ['CLEAN SHOWER', 'Bathroom', '1d overdue']) {
        final finder = find.text(label);
        expect(
          finder,
          findsOneWidget,
          reason: '"$label" should be rendered on the Due tab.',
        );
        final text = tester.widget<Text>(finder);
        expect(
          text.maxLines,
          isNull,
          reason: '"$label" must not clamp its line count.',
        );
        expect(
          text.overflow,
          isNot(TextOverflow.ellipsis),
          reason: '"$label" must not truncate with an ellipsis.',
        );
        final renderParagraph = tester.renderObject<RenderParagraph>(finder);
        expect(
          renderParagraph.didExceedMaxLines,
          isFalse,
          reason: '"$label" should not exceed max lines.',
        );

        final rect = tester.getRect(finder);
        expect(
          rect.left,
          greaterThanOrEqualTo(cardRect.left),
          reason: '"$label" should stay inside the card on the left.',
        );
        expect(
          rect.right,
          lessThanOrEqualTo(cardRect.right),
          reason: '"$label" should stay inside the card on the right.',
        );
        expect(
          rect.left,
          greaterThanOrEqualTo(viewport.left),
          reason: '"$label" should stay inside the viewport on the left.',
        );
        expect(
          rect.right,
          lessThanOrEqualTo(viewport.right),
          reason: '"$label" should stay inside the viewport on the right.',
        );
      }

      expect(tester.takeException(), isNull);
    });
  });

  /// Asserts the three Appearance segmented buttons render their labels at the
  /// same visual scale (no per-button FittedBox shrinkage) and >= 48dp height.
  void expectAppearanceButtonsUniform(WidgetTester tester) {
    const labels = ['Light', 'Dark', 'System'];
    final fontSizes = <String, double?>{};
    final heights = <String, double>{};

    for (final label in labels) {
      final finder = find.text(label);
      expect(
        finder,
        findsOneWidget,
        reason: 'Appearance button "$label" should be rendered.',
      );
      final text = tester.widget<Text>(finder);
      expect(text.maxLines, 1, reason: '"$label" should stay on one line.');
      expect(
        text.softWrap,
        isFalse,
        reason: '"$label" should not wrap inside the segmented control.',
      );
      expect(
        find.ancestor(of: finder, matching: find.byType(FittedBox)),
        findsNothing,
        reason:
            '"$label" must not be individually scaled by its own FittedBox; '
            'all three labels must share one visual scale.',
      );
      fontSizes[label] = text.style?.fontSize;
      heights[label] = tester.getSize(finder).height;

      final buttonRect = tester.getRect(
        find.ancestor(of: finder, matching: find.byType(InkWell)).first,
      );
      expect(
        buttonRect.height,
        greaterThanOrEqualTo(48.0),
        reason: 'Appearance button "$label" must be at least 48dp tall.',
      );
    }

    final referenceFontSize = fontSizes['Light'];
    final referenceHeight = heights['Light']!;
    expect(referenceFontSize, isNotNull);
    for (final label in labels.skip(1)) {
      expect(
        fontSizes[label],
        referenceFontSize,
        reason: '"$label" must use the same font size as "Light".',
      );
      expect(
        heights[label],
        closeTo(referenceHeight, 0.01),
        reason: '"$label" must render at the same height as "Light".',
      );
    }
  }

  testWidgets('settings_small_large_font (320x568 @ 1.6x)', (
    WidgetTester tester,
  ) async {
    await withSemantics(tester, () async {
      configureView(tester, size: const Size(320, 568), textScale: 1.6);
      themeNotifier.value = ThemeMode.light;

      await tester.pumpWidget(const CleaningTrackerApp());
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pumpAndSettle();

      final settingsScrollable = find
          .descendant(
            of: find.byType(SettingsTab),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('Dark'),
        300,
        scrollable: settingsScrollable,
      );
      await captureAndAudit(tester, name: 'settings_small_large_font');
      expectAppearanceButtonsUniform(tester);
    });
  });

  testWidgets('e2e_settings_heads_up_small_large_font (320x568 @ 1.6x)', (
    WidgetTester tester,
  ) async {
    await withSemantics(tester, () async {
      configureView(tester, size: const Size(320, 568), textScale: 1.6);
      themeNotifier.value = ThemeMode.light;

      await tester.pumpWidget(const CleaningTrackerApp());
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pumpAndSettle();

      final settingsScrollable = find
          .descendant(
            of: find.byType(SettingsTab),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('Heads-up'),
        200,
        scrollable: settingsScrollable,
      );
      await tester.ensureVisible(find.text('Heads-up'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Heads-up'));
      await captureAndAudit(
        tester,
        name: 'e2e_settings_heads_up_small_large_font',
      );
      expect(find.byIcon(Icons.check), findsOneWidget);
    });
  });

  testWidgets('e2e_settings_heads_up_sheet dark-mode WCAG audit', (
    WidgetTester tester,
  ) async {
    await withSemantics(tester, () async {
      configureView(tester, size: const Size(390, 844), textScale: 1.0);
      themeNotifier.value = ThemeMode.dark;

      await tester.pumpWidget(const CleaningTrackerApp());
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Heads-up'));
      await captureAndAudit(tester, name: 'e2e_settings_heads_up_sheet_dark');
      expect(find.byIcon(Icons.check), findsOneWidget);
    });
  });

  testWidgets('stats_small_large_font (320x568 @ 1.6x)', (
    WidgetTester tester,
  ) async {
    await withSemantics(tester, () async {
      configureView(tester, size: const Size(320, 568), textScale: 1.6);
      themeNotifier.value = ThemeMode.light;

      await tester.pumpWidget(const CleaningTrackerApp());
      await tester.tap(find.byIcon(Icons.bar_chart_outlined));
      await captureAndAudit(tester, name: 'stats_small_large_font');
      expectRingLabelsInsideInnerCircle(tester);
    });
  });

  /// Scrolls the settings tab to [label] and opens that About row.
  Future<void> openAboutRow(WidgetTester tester, String label) async {
    final settingsScrollable = find
        .descendant(
          of: find.byType(SettingsTab),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text(label),
      300,
      scrollable: settingsScrollable,
    );
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  /// The back button must be a 48x48dp tap target that does not press flush
  /// against the AppBar's top edge or bottom divider.
  void expectBackButtonBreathingRoom(WidgetTester tester) {
    final backFinder = find.byTooltip('Back');
    expect(backFinder, findsOneWidget);

    final backRect = tester.getRect(backFinder);
    final appBarRect = tester.getRect(find.byType(AppBar));

    expect(backRect.width, closeTo(48.0, 0.01));
    expect(backRect.height, closeTo(48.0, 0.01));
    expect(
      backRect.top - appBarRect.top,
      greaterThanOrEqualTo(4.0),
      reason: 'Back button should have breathing room below the AppBar top.',
    );
    expect(
      appBarRect.bottom - backRect.bottom,
      greaterThanOrEqualTo(4.0),
      reason:
          'Back button should have breathing room above the AppBar divider.',
    );
  }

  /// Opens the two About screens in [themeMode] and runs the accessibility
  /// guidelines against their real (non-testing) text styles.
  Future<void> auditHistoryAndPrivacy(
    WidgetTester tester, {
    required String variant,
    required ThemeMode themeMode,
  }) async {
    configureView(tester, size: const Size(390, 844), textScale: 1.0);
    themeNotifier.value = themeMode;

    // Keep the production text styles so contrast checks exercise the actual
    // theme-aware colors instead of the testing-mode fallback.
    LogHistoryPage.testingMode = false;
    PrivacyPolicyPage.testingMode = false;
    addTearDown(() {
      LogHistoryPage.testingMode = true;
      PrivacyPolicyPage.testingMode = true;
    });

    final now = DateTime.now();
    DatabaseService.mockTasks = [
      Task(
        id: 1,
        title: 'WASH DISHES',
        interval: 'DAILY',
        lastCompleted: now,
        category: 'KITCHEN',
        completions: [now.subtract(const Duration(days: 1)), now],
      ),
    ];

    await tester.pumpWidget(const CleaningTrackerApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();

    await openAboutRow(tester, 'Cleaning history');
    await captureAndAudit(tester, name: '${variant}_log_history');
    expect(find.text('RESET'), findsWidgets);
    expectBackButtonBreathingRoom(tester);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();

    await openAboutRow(tester, 'Privacy policy');
    await captureAndAudit(tester, name: '${variant}_privacy_policy');
    expectBackButtonBreathingRoom(tester);
  }

  testWidgets('log history + privacy policy light-mode WCAG audit', (
    WidgetTester tester,
  ) async {
    await withSemantics(tester, () async {
      await auditHistoryAndPrivacy(
        tester,
        variant: 'a11y_light',
        themeMode: ThemeMode.light,
      );
    });
  });

  testWidgets('log history + privacy policy dark-mode WCAG audit', (
    WidgetTester tester,
  ) async {
    await withSemantics(tester, () async {
      await auditHistoryAndPrivacy(
        tester,
        variant: 'a11y_dark',
        themeMode: ThemeMode.dark,
      );
    });
  });

  testWidgets('log history empty state shows icon and subtitle (dark)', (
    WidgetTester tester,
  ) async {
    await withSemantics(tester, () async {
      configureView(tester, size: const Size(390, 844), textScale: 1.0);
      themeNotifier.value = ThemeMode.dark;
      LogHistoryPage.testingMode = false;
      addTearDown(() {
        LogHistoryPage.testingMode = true;
        DatabaseService.mockTasks = null;
      });

      DatabaseService.mockTasks = [];

      await tester.pumpWidget(const CleaningTrackerApp());
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pumpAndSettle();
      await openAboutRow(tester, 'Cleaning history');

      await captureAndAudit(tester, name: 'a11y_dark_log_history_empty');

      expect(find.text('NO HISTORY AVAILABLE'), findsOneWidget);
      expect(find.byIcon(Icons.history), findsOneWidget);

      final headingRect = tester.getRect(find.text('NO HISTORY AVAILABLE'));
      final subtitleRect = tester.getRect(
        find.text(
          'Completed cleanings will appear here once you check them off.',
        ),
      );
      expect(
        subtitleRect.top,
        greaterThan(headingRect.bottom),
        reason: 'The empty-state subtitle should sit below the heading.',
      );
      expectBackButtonBreathingRoom(tester);
    });
  });

  /// Opens the add-task sheet and the custom-task form in [themeMode] and
  /// audits the checkmark contrast of every visible ChoiceChip group.
  Future<void> auditChoiceChipCheckmarks(
    WidgetTester tester, {
    required String variant,
    required ThemeMode themeMode,
  }) async {
    configureView(tester, size: const Size(390, 844), textScale: 1.0);
    themeNotifier.value = themeMode;

    await tester.pumpWidget(const CleaningTrackerApp());
    await tester.pumpAndSettle();

    // Add-task sheet category chips.
    await tester.tap(find.byIcon(Icons.add));
    await captureAndAudit(tester, name: '${variant}_add_task_sheet');
    expectChoiceChipCheckmarkContrast(tester, screen: 'add-task sheet');

    final addSheetScrollable = find
        .descendant(
          of: find.byType(Positioned),
          matching: find.byType(Scrollable),
        )
        .last;
    await tester.scrollUntilVisible(
      find.text('Create Custom Task'),
      400,
      scrollable: addSheetScrollable,
    );
    await tester.tap(find.text('Create Custom Task'));
    await captureAndAudit(tester, name: '${variant}_custom_task_form');

    // The form scrolls, so bring each chip group into view before auditing.
    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Kitchen'));
    await tester.pumpAndSettle();
    expectChoiceChipCheckmarkContrast(tester, screen: 'custom-task room chips');

    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'WEEKLY'));
    await tester.pumpAndSettle();
    expectChoiceChipCheckmarkContrast(
      tester,
      screen: 'custom-task frequency chips',
    );
  }

  testWidgets('add task + custom task chip checkmarks (light)', (
    WidgetTester tester,
  ) async {
    await withSemantics(tester, () async {
      await auditChoiceChipCheckmarks(
        tester,
        variant: 'chip_checkmark_light',
        themeMode: ThemeMode.light,
      );
    });
  });

  testWidgets('add task + custom task chip checkmarks (dark)', (
    WidgetTester tester,
  ) async {
    await withSemantics(tester, () async {
      await auditChoiceChipCheckmarks(
        tester,
        variant: 'chip_checkmark_dark',
        themeMode: ThemeMode.dark,
      );
    });
  });

  testWidgets('detail_dark_with_history (390x844 @ 1.0x dark)', (
    WidgetTester tester,
  ) async {
    await withSemantics(tester, () async {
      configureView(tester, size: const Size(390, 844), textScale: 1.0);
      themeNotifier.value = ThemeMode.dark;

      final now = DateTime.now();
      DatabaseService.mockTasks = [
        Task(
          id: 1,
          title: 'WASH DISHES',
          interval: 'DAILY',
          lastCompleted: now.subtract(const Duration(hours: 4)),
          category: 'KITCHEN',
          completions: [
            now.subtract(const Duration(days: 2)),
            now.subtract(const Duration(days: 1)),
          ],
        ),
      ];

      await tester.pumpWidget(const CleaningTrackerApp());
      await tester.pumpAndSettle();
      await tester.tap(find.text('WASH DISHES'));
      await captureAndAudit(tester, name: 'detail_dark_with_history');

      // Completion-history remove button must be a 48dp tap target.
      final removeButton = find.byTooltip('Remove this entry').first;
      final removeRect = tester.getRect(removeButton);
      expect(removeRect.width, greaterThanOrEqualTo(48.0));
      expect(removeRect.height, greaterThanOrEqualTo(48.0));

      const detailBg = Color(0xFF12140F);
      for (final label in ['+1 day', '+3 days', '+1 week']) {
        final buttonFinder = find.widgetWithText(OutlinedButton, label);
        expect(buttonFinder, findsOneWidget);
        final button = tester.widget<OutlinedButton>(buttonFinder);
        final foreground = button.style!.foregroundColor!.resolve(
          <WidgetState>{},
        );
        final side = button.style!.side!.resolve(<WidgetState>{});
        expect(foreground, onTrackStatusColor(true));
        expect(side?.color, onTrackStatusColor(true));
        expect(
          contrastRatio(foreground!, detailBg),
          greaterThanOrEqualTo(4.5),
          reason: '$label snooze button must meet WCAG AA in dark mode.',
        );
      }
    });
  });

  testWidgets('detail_small_large_font (320x568 @ 1.6x)', (
    WidgetTester tester,
  ) async {
    await withSemantics(tester, () async {
      configureView(tester, size: const Size(320, 568), textScale: 1.6);
      themeNotifier.value = ThemeMode.light;

      await tester.pumpWidget(const CleaningTrackerApp());
      await tester.pumpAndSettle();
      // Wrapped task cards push the second card below the fold at 1.6x.
      await tester.scrollUntilVisible(
        find.text('WASH DISHES'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('WASH DISHES'));
      await captureAndAudit(tester, name: 'detail_small_large_font');

      final detailScrollable = find.ancestor(
        of: find.text('+1 week'),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.text('+1 week'),
        100,
        scrollable: detailScrollable,
      );
      await tester.pumpAndSettle();

      final viewRect =
          Offset.zero &
          (tester.view.physicalSize / tester.view.devicePixelRatio);
      for (final label in ['+1 day', '+3 days', '+1 week']) {
        final labelFinder = find.text(label);
        expect(labelFinder, findsOneWidget);
        final text = tester.widget<Text>(labelFinder);
        expect(text.maxLines, isNull);
        expect(text.overflow, isNot(TextOverflow.ellipsis));

        final paragraph = tester.renderObject<RenderParagraph>(labelFinder);
        expect(paragraph.didExceedMaxLines, isFalse);

        final labelRect = tester.getRect(labelFinder);
        expect(labelRect.overlaps(viewRect), isTrue);
        final buttonRect = tester.getRect(
          find.widgetWithText(OutlinedButton, label),
        );
        expect(
          labelRect.left,
          greaterThanOrEqualTo(buttonRect.left),
          reason: '$label must not overflow its button horizontally.',
        );
        expect(
          labelRect.right,
          lessThanOrEqualTo(buttonRect.right),
          reason: '$label must not overflow its button horizontally.',
        );
      }
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('interactive click-through E2E (390x844 @ 1.0x light)', (
    WidgetTester tester,
  ) async {
    await withSemantics(tester, () async {
      configureView(tester, size: const Size(390, 844), textScale: 1.0);
      themeNotifier.value = ThemeMode.light;

      await tester.pumpWidget(const CleaningTrackerApp());
      await captureAndAudit(tester, name: 'e2e_due_tab');

      // ---------------------------------------------------------------
      // Due tab -> task detail overlay
      // ---------------------------------------------------------------
      await tester.tap(find.text('CLEAN SHOWER'));
      await captureAndAudit(tester, name: 'e2e_task_detail');

      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();

      // ---------------------------------------------------------------
      // Due tab -> add task sheet -> custom task form
      // ---------------------------------------------------------------
      await tester.tap(find.byIcon(Icons.add));
      await captureAndAudit(tester, name: 'e2e_add_task_sheet');

      final addSheetScrollable = find
          .descendant(
            of: find.byType(Positioned),
            matching: find.byType(Scrollable),
          )
          .last;
      await tester.scrollUntilVisible(
        find.text('Create Custom Task'),
        400,
        scrollable: addSheetScrollable,
      );
      await tester.tap(find.text('Create Custom Task'));
      await captureAndAudit(tester, name: 'e2e_custom_task_form');

      await tester.enterText(find.byType(TextField).first, 'AUDIT TEST TASK');
      await tester.pumpAndSettle();

      // Back out of the custom form, then close the add task sheet.
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();

      // ---------------------------------------------------------------
      // Rooms tab
      // ---------------------------------------------------------------
      await tester.tap(find.byIcon(Icons.grid_view_outlined));
      await captureAndAudit(tester, name: 'e2e_rooms_tab');

      // ---------------------------------------------------------------
      // Stats tab
      // ---------------------------------------------------------------
      await tester.tap(find.byIcon(Icons.bar_chart_outlined));
      await captureAndAudit(tester, name: 'e2e_stats_tab');
      expectRingLabelsInsideInnerCircle(tester);

      // ---------------------------------------------------------------
      // Settings tab
      // ---------------------------------------------------------------
      await tester.tap(find.byIcon(Icons.settings_outlined));
      await captureAndAudit(tester, name: 'e2e_settings_tab');

      // Reminder time picker (modal bottom sheet).
      await tester.tap(find.text('Time'));
      await captureAndAudit(tester, name: 'e2e_settings_time_sheet');
      await tester.tap(find.text('7:00 PM'));
      await tester.pumpAndSettle();

      // Heads-up picker (modal bottom sheet).
      await tester.tap(find.text('Heads-up'));
      await captureAndAudit(tester, name: 'e2e_settings_heads_up_sheet');
      await tester.tap(find.text('1 week'));
      await tester.pumpAndSettle();

      // Appearance selector (below the fold on a 390x844 phone).
      final settingsScrollable = find
          .descendant(
            of: find.byType(SettingsTab),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('Dark'),
        300,
        scrollable: settingsScrollable,
      );
      await tester.ensureVisible(find.text('Dark'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dark'));
      expect(themeNotifier.value, ThemeMode.dark);
      await captureAndAudit(tester, name: 'e2e_settings_dark_theme');
      await tester.tap(find.text('Light'));
      await tester.pumpAndSettle();
      expect(themeNotifier.value, ThemeMode.light);

      // About rows live below the fold.
      await tester.scrollUntilVisible(
        find.text('Privacy policy'),
        300,
        scrollable: settingsScrollable,
      );
      await captureAndAudit(tester, name: 'e2e_settings_about_section');

      // Cleaning history secondary screen.
      await tester.tap(find.text('Cleaning history'));
      await captureAndAudit(tester, name: 'e2e_log_history_page');
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();

      // Privacy policy secondary screen.
      await tester.tap(find.text('Privacy policy'));
      await captureAndAudit(tester, name: 'e2e_privacy_policy_page');
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
    });
  });
}
