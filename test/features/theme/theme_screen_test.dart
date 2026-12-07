import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:resonate/core/providers/get_storage_provider.dart';
import 'package:resonate/features/theme/model/theme_list.dart';
import 'package:resonate/features/theme/view/pages/theme_screen.dart';
import 'package:resonate/features/theme/view/widgets/theme_tile_title.dart';
import 'package:resonate/features/theme/view/widgets/theme_tile_trailing.dart';
import 'package:resonate/features/theme/viewmodel/theme_notifier.dart';

import '../../helpers/pump_widget.dart';
import '../../helpers/test_root_container.dart';

void main() {
  late FakeGetStorage storage;

  setUp(() => storage = FakeGetStorage());

  Future<ProviderContainer> pumpThemes(WidgetTester tester) async {
    await storage.write('theme', 'classic');
    final container = ProviderContainer(
      overrides: [getStorageBoxProvider.overrideWithValue(storage)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: testApp(const ThemeScreen()),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  testAppWidget('the theme catalogue contains the single ALPHA theme', (tester) async {
    await pumpThemes(tester);
    expect(ThemeList.themesList, hasLength(1));
    expect(ThemeList.themesList.single.name, 'ALPHA');
    expect(find.byType(TileTitle), findsOneWidget);
    expect(find.byType(TileTrailing), findsOneWidget);
  });

  testAppWidget('the ALPHA tile displays its three brand colours', (tester) async {
    await pumpThemes(tester);
    final title = tester.widget<TileTitle>(find.byType(TileTitle));
    expect(title.theme.primaryColor, const Color(0xFF13A9E8));
    expect(title.theme.secondaryColor, const Color(0xFFEAF7FC));
    expect(title.theme.onPrimaryColor, Colors.white);
  });

  testAppWidget('the only available theme is marked selected', (tester) async {
    await pumpThemes(tester);
    final trailing = tester.widget<TileTrailing>(find.byType(TileTrailing));
    expect(trailing.isSelected, isTrue);
    expect(find.byIcon(Icons.check), findsOneWidget);
  });

  testAppWidget('selecting the ALPHA theme keeps it selected', (tester) async {
    final container = await pumpThemes(tester);
    await tester.tap(find.byType(ListTile));
    await tester.pumpAndSettle();
    expect(container.read(appThemeProvider).name, 'classic');
    expect(tester.widget<TileTrailing>(find.byType(TileTrailing)).isSelected, isTrue);
  });
}
